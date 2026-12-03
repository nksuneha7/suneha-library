/* eslint-disable max-len, require-jsdoc */

const assert = require("node:assert/strict");
const {before, test} = require("node:test");
const {initializeApp, getApps} = require("firebase-admin/app");
const {Timestamp} = require("firebase-admin/firestore");
const {assertOwnerNotBlocked} = require("../owner_account_guard");

let phoneAuth;

before(() => {
  if (getApps().length === 0) initializeApp({projectId: "phone-auth-test"});
  phoneAuth = require("../phone_auth_functions")._test;
});

class MemoryFirestore {
  constructor(seed = {}) {
    this.data = new Map(Object.entries(seed));
    this.queue = Promise.resolve();
    this.pathsRead = [];
    this.writeCount = 0;
  }

  collection(name) {
    return {
      doc: (id) => this.document(`${name}/${id}`),
    };
  }

  doc(path) {
    return this.document(path);
  }

  document(path) {
    return {
      path,
      get: async () => this.snapshot(path),
      collection: (name) => ({
        doc: (id) => this.document(`${path}/${name}/${id}`),
      }),
    };
  }

  snapshot(path) {
    this.pathsRead.push(path);
    const value = this.data.get(path);
    return {exists: value !== undefined, data: () => value};
  }

  runTransaction(operation) {
    const run = this.queue.then(async () => operation({
      get: async (ref) => this.snapshot(ref.path),
      set: (ref, value, options) => {
        this.writeCount++;
        const existing = this.data.get(ref.path) || {};
        this.data.set(ref.path, options && options.merge ?
          {...existing, ...value} : value);
      },
      create: (ref, value) => {
        if (this.data.has(ref.path)) throw new Error("already exists");
        this.writeCount++;
        this.data.set(ref.path, value);
      },
      delete: (ref) => {
        this.writeCount++;
        this.data.delete(ref.path);
      },
    }));
    this.queue = run.catch(() => {});
    return run;
  }
}

function phoneUpdateSeed({
  ownerUid = "owner-a",
  phone = "8888888888",
  subscriptionStatus = "active",
  subscriptionEndDate = Timestamp.fromMillis(Date.now() + 60 * 60 * 1000),
} = {}) {
  const canonicalPhone = phoneAuth.normalizePhone(phone);
  const hash = phoneAuth.phoneHash(canonicalPhone);
  const phoneData = {phone, phoneNormalized: canonicalPhone};
  return {
    [`users/${ownerUid}`]: {...phoneData, status: "active", ownerName: "Owner"},
    [`users/${ownerUid}/profile/main`]: {...phoneData, ownerName: "Owner"},
    [`users/${ownerUid}/libraries/default_library`]: {...phoneData},
    [`users/${ownerUid}/subscription/current`]: {
      status: subscriptionStatus,
      endDate: subscriptionEndDate,
    },
    [`auth_phone_index/${hash}`]: {ownerUid},
    [`auth_phone_assignments/${ownerUid}`]: {ownerUid, phoneHash: hash},
  };
}

function createPhoneUpdateHandler(firestore, onGuard = () => {}) {
  return phoneAuth.createUpdateOwnerLoginPhoneHandler({
    firestore,
    assertNotBlocked: async (_firestore, ownerUid) => {
      onGuard(ownerUid);
      const owner = firestore.data.get(`users/${ownerUid}`);
      if (owner && owner.status === "blocked") throw new Error("blocked owner");
    },
  });
}

function createPhoneReservationHandler(firestore) {
  return phoneAuth.createReserveOwnerPhoneLoginHandler({
    firestore,
    assertNotBlocked: assertOwnerNotBlocked,
  });
}

test("canonical Indian phone normalization and hashing are stable", () => {
  assert.equal(phoneAuth.normalizePhone("9999999999"), "+919999999999");
  assert.equal(phoneAuth.normalizePhone("+919999999999"), "+919999999999");
  assert.equal(phoneAuth.normalizePhone("91 99999 99999"), "+919999999999");
  assert.equal(phoneAuth.normalizePhone("123"), null);
  assert.equal(
      phoneAuth.phoneHash("+919999999999"),
      phoneAuth.phoneHash(phoneAuth.normalizePhone("9999999999")),
  );
  assert.equal(phoneAuth.phoneHash("+919999999999").length, 64);
});

test("password verification uses Firebase Identity Toolkit signInWithPassword", async () => {
  let request;
  const localId = await phoneAuth.verifyFirebasePassword({
    email: "private@example.com",
    password: "existing-password",
    apiKey: "configured-key",
    fetchImpl: async (url, options) => {
      request = {url, options};
      return {
        ok: true,
        json: async () => ({localId: "owner-a"}),
      };
    },
  });
  assert.equal(localId, "owner-a");
  assert.match(request.url, /accounts:signInWithPassword/);
  assert.deepEqual(JSON.parse(request.options.body), {
    email: "private@example.com",
    password: "existing-password",
    returnSecureToken: true,
  });
});

test("valid password returns only a custom token for the indexed UID", async () => {
  const hash = phoneAuth.phoneHash("+919999999999");
  const firestore = new MemoryFirestore({
    [`auth_phone_index/${hash}`]: {ownerUid: "owner-a"},
    "users/owner-a": {status: "active"},
  });
  const firebaseAuth = {
    getUser: async (uid) => ({uid, email: "private@example.com"}),
    createCustomToken: async (uid) => `token-for-${uid}`,
  };
  const handler = phoneAuth.createPhonePasswordLoginHandler({
    firestore,
    firebaseAuth,
    now: () => 1000,
    assertNotBlocked: assertOwnerNotBlocked,
    verifyPassword: async (email, password) => {
      assert.equal(email, "private@example.com");
      assert.equal(password, "correct-password");
      return "owner-a";
    },
  });
  assert.deepEqual(
      await handler({data: {phone: "9999999999", password: "correct-password"}}),
      {customToken: "token-for-owner-a"},
  );
});

test("blocked owner with valid credentials never receives a custom token", async () => {
  const hash = phoneAuth.phoneHash("+919999999999");
  const firestore = new MemoryFirestore({
    [`auth_phone_index/${hash}`]: {ownerUid: "owner-a"},
    "users/owner-a": {status: "blocked"},
  });
  let customTokenCreated = false;
  const handler = phoneAuth.createPhonePasswordLoginHandler({
    firestore,
    firebaseAuth: {
      getUser: async () => ({email: "private@example.com"}),
      createCustomToken: async () => {
        customTokenCreated = true;
        return "must-not-be-returned";
      },
    },
    now: () => 1000,
    assertNotBlocked: assertOwnerNotBlocked,
    verifyPassword: async () => "owner-a",
  });

  await assert.rejects(
      handler({data: {phone: "9999999999", password: "correct-password"}}),
      (error) => error.code === "permission-denied" &&
        error.details.reason === "account-blocked",
  );
  assert.equal(customTokenCreated, false);
});

test("wrong password and unknown phone fail with the same generic error", async () => {
  const hash = phoneAuth.phoneHash("+919999999999");
  const firebaseAuth = {
    getUser: async () => ({email: "private@example.com"}),
    createCustomToken: async () => "must-not-run",
  };
  const wrongPassword = phoneAuth.createPhonePasswordLoginHandler({
    firestore: new MemoryFirestore({
      [`auth_phone_index/${hash}`]: {ownerUid: "owner-a"},
      "users/owner-a": {status: "blocked"},
    }),
    firebaseAuth,
    now: () => 1000,
    assertNotBlocked: assertOwnerNotBlocked,
    verifyPassword: async () => {
      throw new Error("INVALID_PASSWORD");
    },
  });
  const unknownPhone = phoneAuth.createPhonePasswordLoginHandler({
    firestore: new MemoryFirestore(),
    firebaseAuth,
    now: () => 1000,
    assertNotBlocked: assertOwnerNotBlocked,
    verifyPassword: async () => "owner-a",
  });
  await assert.rejects(
      wrongPassword({data: {phone: "9999999999", password: "wrong"}}),
      /Invalid phone number or password/,
  );
  await assert.rejects(
      unknownPhone({data: {phone: "9999999999", password: "wrong"}}),
      /Invalid phone number or password/,
  );
});

test("Firebase password UID mismatch is rejected", async () => {
  const hash = phoneAuth.phoneHash("+919999999999");
  const handler = phoneAuth.createPhonePasswordLoginHandler({
    firestore: new MemoryFirestore({
      [`auth_phone_index/${hash}`]: {ownerUid: "owner-a"},
    }),
    firebaseAuth: {
      getUser: async () => ({email: "private@example.com"}),
      createCustomToken: async () => "must-not-run",
    },
    now: () => 1000,
    assertNotBlocked: assertOwnerNotBlocked,
    verifyPassword: async () => "owner-b",
  });
  await assert.rejects(
      handler({data: {phone: "9999999999", password: "correct"}}),
      /Invalid phone number or password/,
  );
});

test("Super Admin phone login is not silently enabled", async () => {
  const hash = phoneAuth.phoneHash("+919999999999");
  const handler = phoneAuth.createPhonePasswordLoginHandler({
    firestore: new MemoryFirestore({
      [`auth_phone_index/${hash}`]: {ownerUid: "admin-a"},
      "super_admins/admin-a": {isActive: true},
    }),
    firebaseAuth: {
      getUser: async () => ({email: "admin@example.com"}),
      createCustomToken: async () => "must-not-run",
    },
    now: () => 1000,
    assertNotBlocked: assertOwnerNotBlocked,
    verifyPassword: async () => "admin-a",
  });
  await assert.rejects(
      handler({data: {phone: "9999999999", password: "correct"}}),
      /Invalid phone number or password/,
  );
});

test("known-phone password attempts are bounded per time window", async () => {
  const hash = phoneAuth.phoneHash("+919999999999");
  const handler = phoneAuth.createPhonePasswordLoginHandler({
    firestore: new MemoryFirestore({
      [`auth_phone_index/${hash}`]: {ownerUid: "owner-a"},
    }),
    firebaseAuth: {
      getUser: async () => ({email: "private@example.com"}),
      createCustomToken: async () => "token",
    },
    now: () => 1000,
    assertNotBlocked: assertOwnerNotBlocked,
    verifyPassword: async () => "owner-a",
  });
  for (let attempt = 0; attempt < 8; attempt++) {
    await handler({data: {phone: "9999999999", password: "correct"}});
  }
  await assert.rejects(
      handler({data: {phone: "9999999999", password: "correct"}}),
      /Too many login attempts/,
  );
});

test("phone reservation is idempotent and cannot overwrite another owner", async () => {
  const firestore = new MemoryFirestore();
  await phoneAuth.reservePhoneAlias(firestore, "owner-a", "9999999999");
  await phoneAuth.reservePhoneAlias(firestore, "owner-a", "+919999999999");
  await assert.rejects(
      phoneAuth.reservePhoneAlias(firestore, "owner-b", "91 99999 99999"),
      /already linked to another account/,
  );
});

test("concurrent phone reservations produce one deterministic owner", async () => {
  const firestore = new MemoryFirestore();
  const results = await Promise.allSettled([
    phoneAuth.reservePhoneAlias(firestore, "owner-a", "9999999999"),
    phoneAuth.reservePhoneAlias(firestore, "owner-b", "+919999999999"),
  ]);
  assert.equal(results.filter((result) => result.status === "fulfilled").length, 1);
  assert.equal(results.filter((result) => result.status === "rejected").length, 1);
});

test("first authenticated signup phone reservation succeeds without subscription", async () => {
  const hash = phoneAuth.phoneHash("+919999999999");
  const firestore = new MemoryFirestore({
    "users/owner-a": {isLibrarySetupComplete: false},
  });
  const handler = createPhoneReservationHandler(firestore);

  await handler({auth: {uid: "owner-a"}, data: {phone: "9999999999"}});

  assert.equal(firestore.data.get(`auth_phone_index/${hash}`).ownerUid, "owner-a");
  assert.equal(
      firestore.data.get("auth_phone_assignments/owner-a").phoneHash,
      hash,
  );
  assert.equal(
      firestore.pathsRead.includes("users/owner-a/subscription/current"),
      false,
  );
});

test("same signup phone retry remains idempotent", async () => {
  const firestore = new MemoryFirestore({
    "users/owner-a": {isLibrarySetupComplete: false},
  });
  const handler = createPhoneReservationHandler(firestore);

  await handler({auth: {uid: "owner-a"}, data: {phone: "9999999999"}});
  await handler({
    auth: {uid: "owner-a"},
    data: {phone: "+91 99999 99999"},
  });

  const hash = phoneAuth.phoneHash("+919999999999");
  assert.equal(firestore.data.get(`auth_phone_index/${hash}`).ownerUid, "owner-a");
  assert.equal(
      firestore.data.get("auth_phone_assignments/owner-a").phoneHash,
      hash,
  );
});

test("incomplete signup can replace phone and removes its old owned alias", async () => {
  const oldHash = phoneAuth.phoneHash("+918888888888");
  const newHash = phoneAuth.phoneHash("+919999999999");
  const firestore = new MemoryFirestore({
    "users/owner-a": {isLibrarySetupComplete: false},
    [`auth_phone_index/${oldHash}`]: {ownerUid: "owner-a"},
    "auth_phone_assignments/owner-a": {ownerUid: "owner-a", phoneHash: oldHash},
  });
  const handler = createPhoneReservationHandler(firestore);

  await handler({auth: {uid: "owner-a"}, data: {phone: "9999999999"}});

  assert.equal(firestore.data.has(`auth_phone_index/${oldHash}`), false);
  assert.equal(firestore.data.get(`auth_phone_index/${newHash}`).ownerUid, "owner-a");
  assert.equal(
      firestore.data.get("auth_phone_assignments/owner-a").phoneHash,
      newHash,
  );
});

test("incomplete signup cannot reserve another owner's requested phone", async () => {
  const oldHash = phoneAuth.phoneHash("+918888888888");
  const requestedHash = phoneAuth.phoneHash("+919999999999");
  const firestore = new MemoryFirestore({
    "users/owner-a": {isLibrarySetupComplete: false},
    [`auth_phone_index/${oldHash}`]: {ownerUid: "owner-a"},
    [`auth_phone_index/${requestedHash}`]: {ownerUid: "owner-b"},
    "auth_phone_assignments/owner-a": {ownerUid: "owner-a", phoneHash: oldHash},
  });
  const handler = createPhoneReservationHandler(firestore);

  await assert.rejects(
      handler({auth: {uid: "owner-a"}, data: {phone: "9999999999"}}),
      /already linked to another account/,
  );
  assert.equal(firestore.writeCount, 0);
  assert.equal(firestore.data.get(`auth_phone_index/${requestedHash}`).ownerUid, "owner-b");
});

test("incomplete replacement never deletes another owner's old alias", async () => {
  const oldHash = phoneAuth.phoneHash("+918888888888");
  const newHash = phoneAuth.phoneHash("+919999999999");
  const firestore = new MemoryFirestore({
    "users/owner-a": {isLibrarySetupComplete: false},
    [`auth_phone_index/${oldHash}`]: {ownerUid: "owner-b"},
    "auth_phone_assignments/owner-a": {ownerUid: "owner-a", phoneHash: oldHash},
  });
  const handler = createPhoneReservationHandler(firestore);

  await handler({auth: {uid: "owner-a"}, data: {phone: "9999999999"}});

  assert.equal(firestore.data.get(`auth_phone_index/${oldHash}`).ownerUid, "owner-b");
  assert.equal(firestore.data.get(`auth_phone_index/${newHash}`).ownerUid, "owner-a");
});

test("completed owner must use profile update flow to change phone", async () => {
  const oldHash = phoneAuth.phoneHash("+918888888888");
  const firestore = new MemoryFirestore({
    "users/owner-a": {isLibrarySetupComplete: true},
    [`auth_phone_index/${oldHash}`]: {ownerUid: "owner-a"},
    "auth_phone_assignments/owner-a": {ownerUid: "owner-a", phoneHash: oldHash},
  });
  const handler = createPhoneReservationHandler(firestore);

  await assert.rejects(
      handler({auth: {uid: "owner-a"}, data: {phone: "9999999999"}}),
      /Use the profile phone update flow/,
  );
  assert.equal(firestore.writeCount, 0);
});

test("blocked owner remains rejected from signup phone reservation", async () => {
  const firestore = new MemoryFirestore({
    "users/owner-a": {status: "blocked", isLibrarySetupComplete: false},
  });
  const handler = createPhoneReservationHandler(firestore);

  await assert.rejects(
      handler({auth: {uid: "owner-a"}, data: {phone: "9999999999"}}),
      (error) => error.code === "permission-denied" &&
        error.details.reason === "account-blocked",
  );
  assert.equal(firestore.writeCount, 0);
});

test("authenticated active owner can update phone and old alias is cleaned up", async () => {
  const oldHash = phoneAuth.phoneHash("+918888888888");
  const newHash = phoneAuth.phoneHash("+919999999999");
  const firestore = new MemoryFirestore(phoneUpdateSeed());
  const handler = createPhoneUpdateHandler(firestore);

  await handler({auth: {uid: "owner-a"}, data: {phone: "9999999999"}});

  assert.equal(firestore.data.has(`auth_phone_index/${oldHash}`), false);
  assert.equal(firestore.data.get(`auth_phone_index/${newHash}`).ownerUid, "owner-a");
  assert.equal(firestore.data.get("users/owner-a").phoneNormalized, "+919999999999");
  assert.equal(
      firestore.data.get("users/owner-a/profile/main").phoneNormalized,
      "+919999999999",
  );
});

test("authenticated trial owner can update phone", async () => {
  const firestore = new MemoryFirestore(phoneUpdateSeed({
    subscriptionStatus: "trial",
  }));
  const handler = createPhoneUpdateHandler(firestore);

  await handler({auth: {uid: "owner-a"}, data: {phone: "9999999999"}});

  assert.equal(firestore.data.get("users/owner-a").phoneNormalized, "+919999999999");
});

test("expired owner is rejected before any phone or index write", async () => {
  const seed = phoneUpdateSeed({
    subscriptionEndDate: Timestamp.fromMillis(Date.now() - 60 * 1000),
  });
  const oldIndex = new Map(Object.entries(seed));
  const firestore = new MemoryFirestore(seed);
  const handler = createPhoneUpdateHandler(firestore);

  await assert.rejects(
      handler({auth: {uid: "owner-a"}, data: {phone: "9999999999"}}),
      /active subscription is required/,
  );
  assert.equal(firestore.writeCount, 0);
  assert.deepEqual(firestore.data, oldIndex);
});

test("blocked owner is still rejected by the owner account guard", async () => {
  const seed = phoneUpdateSeed();
  seed["users/owner-a"].status = "blocked";
  const firestore = new MemoryFirestore(seed);
  let guardedUid = "";
  const handler = createPhoneUpdateHandler(firestore, (uid) => {
    guardedUid = uid;
  });

  await assert.rejects(
      handler({auth: {uid: "owner-a"}, data: {phone: "9999999999"}}),
      /blocked owner/,
  );
  assert.equal(guardedUid, "owner-a");
  assert.equal(firestore.writeCount, 0);
});

test("duplicate phone remains rejected", async () => {
  const newHash = phoneAuth.phoneHash("+919999999999");
  const seed = phoneUpdateSeed();
  seed[`auth_phone_index/${newHash}`] = {ownerUid: "owner-b"};
  const firestore = new MemoryFirestore(seed);
  const handler = createPhoneUpdateHandler(firestore);

  await assert.rejects(
      handler({auth: {uid: "owner-a"}, data: {phone: "9999999999"}}),
      /already linked to another account/,
  );
  assert.equal(firestore.writeCount, 0);
});

test("same phone update is idempotent and avoids transaction writes", async () => {
  const firestore = new MemoryFirestore(phoneUpdateSeed());
  const handler = createPhoneUpdateHandler(firestore);

  await handler({auth: {uid: "owner-a"}, data: {phone: "8888888888"}});

  assert.equal(firestore.writeCount, 0);
  assert.equal(firestore.data.get("users/owner-a").phoneNormalized, "+918888888888");
});

test("inactive or missing subscription is rejected without writes", async (t) => {
  await t.test("inactive subscription", async () => {
    const firestore = new MemoryFirestore(phoneUpdateSeed({
      subscriptionStatus: "inactive",
    }));
    const handler = createPhoneUpdateHandler(firestore);

    await assert.rejects(
        handler({auth: {uid: "owner-a"}, data: {phone: "9999999999"}}),
        /active subscription is required/,
    );
    assert.equal(firestore.writeCount, 0);
  });

  await t.test("missing subscription", async () => {
    const seed = phoneUpdateSeed();
    delete seed["users/owner-a/subscription/current"];
    const firestore = new MemoryFirestore(seed);
    const handler = createPhoneUpdateHandler(firestore);

    await assert.rejects(
        handler({auth: {uid: "owner-a"}, data: {phone: "9999999999"}}),
        /active subscription is required/,
    );
    assert.equal(firestore.writeCount, 0);
  });
});

test("old alias cleanup never deletes an alias owned by another owner", async () => {
  const oldHash = phoneAuth.phoneHash("+918888888888");
  const seed = phoneUpdateSeed();
  seed[`auth_phone_index/${oldHash}`] = {ownerUid: "owner-b"};
  const firestore = new MemoryFirestore(seed);
  const handler = createPhoneUpdateHandler(firestore);

  await handler({auth: {uid: "owner-a"}, data: {phone: "9999999999"}});

  assert.equal(firestore.data.get(`auth_phone_index/${oldHash}`).ownerUid, "owner-b");
});

test("another owner's destination alias cannot be overwritten", async () => {
  const newHash = phoneAuth.phoneHash("+919999999999");
  const seed = phoneUpdateSeed();
  seed[`auth_phone_index/${newHash}`] = {ownerUid: "owner-b"};
  const firestore = new MemoryFirestore(seed);
  const handler = createPhoneUpdateHandler(firestore);

  await assert.rejects(
      handler({auth: {uid: "owner-a"}, data: {phone: "9999999999"}}),
  );
  assert.equal(firestore.data.get(`auth_phone_index/${newHash}`).ownerUid, "owner-b");
});
