/* eslint-disable require-jsdoc, max-len */

const crypto = require("crypto");
const {getAuth} = require("firebase-admin/auth");
const {FieldValue, Timestamp, getFirestore} = require("firebase-admin/firestore");
const {defineBoolean, defineString} = require("firebase-functions/params");
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {assertOwnerNotBlocked} = require("./owner_account_guard");
const {
  assertNotStudentAccountClaims,
  assertNotStudentProfileDocument,
} = require("./student_account_guard");

const db = getFirestore();
const auth = getAuth();
const firebaseApiKey = defineString("PHONE_LOGIN_FIREBASE_API_KEY");
const enforcePhoneLoginAppCheck = defineBoolean(
    "PHONE_LOGIN_ENFORCE_APP_CHECK",
    {default: false},
);

const INDEX_COLLECTION = "auth_phone_index";
const ASSIGNMENT_COLLECTION = "auth_phone_assignments";
const RATE_COLLECTION = "auth_phone_login_rate_limits";
const RATE_WINDOW_MS = 15 * 60 * 1000;
const RATE_MAX_ATTEMPTS = 8;

function normalizePhone(value) {
  const raw = typeof value === "string" ? value.trim() : "";
  const digits = raw.replace(/[^0-9]/g, "");
  if (digits.length === 10) return `+91${digits}`;
  if (digits.length === 12 && digits.startsWith("91")) return `+${digits}`;
  return null;
}

function phoneHash(canonicalPhone) {
  return crypto.createHash("sha256").update(canonicalPhone).digest("hex");
}

function invalidCredentials() {
  return new HttpsError(
      "unauthenticated",
      "Invalid phone number or password.",
  );
}

async function consumeRateLimit(firestore, hash, nowMillis) {
  const ref = firestore.collection(RATE_COLLECTION).doc(hash);
  await firestore.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(ref);
    const data = snapshot.data() || {};
    const startedAt = data.windowStartedAt instanceof Timestamp ?
      data.windowStartedAt.toMillis() : 0;
    const withinWindow = nowMillis - startedAt < RATE_WINDOW_MS;
    const attempts = withinWindow && Number.isInteger(data.attempts) ?
      data.attempts : 0;
    if (attempts >= RATE_MAX_ATTEMPTS) {
      throw new HttpsError(
          "resource-exhausted",
          "Too many login attempts. Please try again later.",
      );
    }
    transaction.set(ref, {
      attempts: attempts + 1,
      windowStartedAt: Timestamp.fromMillis(
          withinWindow ? startedAt : nowMillis,
      ),
      expiresAt: Timestamp.fromMillis(nowMillis + RATE_WINDOW_MS),
      updatedAt: FieldValue.serverTimestamp(),
    });
  });
}

async function verifyFirebasePassword({email, password, apiKey, fetchImpl}) {
  if (!apiKey) {
    throw new HttpsError(
        "failed-precondition",
        "Phone login is not configured.",
    );
  }
  const response = await fetchImpl(
      `https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=${encodeURIComponent(apiKey)}`,
      {
        method: "POST",
        headers: {"content-type": "application/json"},
        body: JSON.stringify({email, password, returnSecureToken: true}),
      },
  );
  const payload = await response.json();
  if (!response.ok || typeof payload.localId !== "string") {
    throw invalidCredentials();
  }
  return payload.localId;
}

function createPhonePasswordLoginHandler(dependencies) {
  const firestore = dependencies.firestore;
  const firebaseAuth = dependencies.firebaseAuth;
  const verifyPassword = dependencies.verifyPassword;
  const assertNotBlocked = dependencies.assertNotBlocked;
  const now = dependencies.now || Date.now;
  return async (request) => {
    const canonicalPhone = normalizePhone(request.data && request.data.phone);
    const password = request.data && request.data.password;
    if (!canonicalPhone || typeof password !== "string" || !password) {
      throw invalidCredentials();
    }
    const hash = phoneHash(canonicalPhone);
    const indexSnapshot = await firestore
        .collection(INDEX_COLLECTION)
        .doc(hash)
        .get();
    if (!indexSnapshot.exists) throw invalidCredentials();
    await consumeRateLimit(firestore, hash, now());
    const ownerUid = String(indexSnapshot.data().ownerUid || "").trim();
    if (!ownerUid) throw invalidCredentials();
    const superAdminSnapshot = await firestore
        .collection("super_admins")
        .doc(ownerUid)
        .get();
    if (superAdminSnapshot.exists) throw invalidCredentials();

    let owner;
    try {
      owner = await firebaseAuth.getUser(ownerUid);
    } catch (_) {
      throw invalidCredentials();
    }
    const email = typeof owner.email === "string" ? owner.email.trim() : "";
    if (!email) throw invalidCredentials();

    let verifiedUid;
    try {
      verifiedUid = await verifyPassword(email, password);
    } catch (error) {
      if (error instanceof HttpsError && error.code === "failed-precondition") {
        throw error;
      }
      throw invalidCredentials();
    }
    if (verifiedUid !== ownerUid) throw invalidCredentials();
    await assertNotBlocked(firestore, ownerUid);
    const customToken = await firebaseAuth.createCustomToken(ownerUid);
    return {customToken};
  };
}

async function reservePhoneAlias(firestore, ownerUid, phone) {
  const canonicalPhone = normalizePhone(phone);
  if (!canonicalPhone) {
    throw new HttpsError("invalid-argument", "Enter a valid Indian phone number.");
  }
  const hash = phoneHash(canonicalPhone);
  await firestore.runTransaction(async (transaction) => {
    await assertNotStudentProfileDocument(firestore, ownerUid, transaction);
    const ref = firestore.collection(INDEX_COLLECTION).doc(hash);
    const assignmentRef = firestore.collection(ASSIGNMENT_COLLECTION).doc(ownerUid);
    const ownerRef = firestore.collection("users").doc(ownerUid);
    const snapshot = await transaction.get(ref);
    const assignmentSnapshot = await transaction.get(assignmentRef);
    const ownerSnapshot = await transaction.get(ownerRef);
    const existingUid = snapshot.exists ?
      String(snapshot.data().ownerUid || "").trim() : "";
    if (existingUid && existingUid !== ownerUid) {
      throw new HttpsError(
          "already-exists",
          "This phone number is already linked to another account.",
      );
    }
    const assignedHash = assignmentSnapshot.exists ?
      String(assignmentSnapshot.data().phoneHash || "").trim() : "";
    if (assignedHash && assignedHash !== hash) {
      const setupComplete = ownerSnapshot.exists &&
        ownerSnapshot.data().isLibrarySetupComplete === true;
      if (setupComplete) {
        throw new HttpsError(
            "failed-precondition",
            "Use the profile phone update flow to change this phone number.",
        );
      }
    }
    const oldIndexRef = assignedHash && assignedHash !== hash ?
      firestore.collection(INDEX_COLLECTION).doc(assignedHash) : null;
    const oldIndexSnapshot = oldIndexRef ?
      await transaction.get(oldIndexRef) : null;
    transaction.set(ref, {
      ownerUid,
      version: 1,
      createdAt: snapshot.exists && snapshot.data().createdAt ?
        snapshot.data().createdAt : FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    transaction.set(assignmentRef, {
      ownerUid,
      phoneHash: hash,
      updatedAt: FieldValue.serverTimestamp(),
    });
    if (oldIndexRef && oldIndexSnapshot.exists &&
      oldIndexSnapshot.data().ownerUid === ownerUid) {
      transaction.delete(oldIndexRef);
    }
  });
  return {canonicalPhone, hash};
}

exports.loginOwnerWithPhonePassword = onCall(
    {enforceAppCheck: enforcePhoneLoginAppCheck},
    createPhonePasswordLoginHandler({
      firestore: db,
      firebaseAuth: auth,
      now: Date.now,
      verifyPassword: (email, password) => verifyFirebasePassword({
        email,
        password,
        apiKey: firebaseApiKey.value(),
        fetchImpl: fetch,
      }),
      assertNotBlocked: assertOwnerNotBlocked,
    }),
);

function createReserveOwnerPhoneLoginHandler(dependencies) {
  const firestore = dependencies.firestore;
  const firebaseAuth = dependencies.firebaseAuth;
  const assertNotBlocked = dependencies.assertNotBlocked;
  return async (request) => {
    const ownerUid = request.auth && request.auth.uid;
    if (!ownerUid) {
      throw new HttpsError("unauthenticated", "Please log in to continue.");
    }
    await assertNotStudentAccountClaims({firebaseAuth, request, uid: ownerUid});
    await assertNotStudentProfileDocument(firestore, ownerUid);
    await assertNotBlocked(firestore, ownerUid);
    return reservePhoneAlias(
        firestore,
        ownerUid,
        request.data && request.data.phone,
    );
  };
}

exports.reserveOwnerPhoneLogin = onCall(createReserveOwnerPhoneLoginHandler({
  firestore: db,
  firebaseAuth: auth,
  assertNotBlocked: assertOwnerNotBlocked,
}));

function createUpdateOwnerLoginPhoneHandler(dependencies) {
  const firestore = dependencies.firestore;
  const firebaseAuth = dependencies.firebaseAuth;
  const assertNotBlocked = dependencies.assertNotBlocked;
  return async (request) => {
    const ownerUid = request.auth && request.auth.uid;
    if (!ownerUid) throw new HttpsError("unauthenticated", "Please log in to continue.");
    await assertNotStudentAccountClaims({firebaseAuth, request, uid: ownerUid});
    await assertNotStudentProfileDocument(firestore, ownerUid);
    await assertNotBlocked(firestore, ownerUid);
    const canonicalPhone = normalizePhone(request.data && request.data.phone);
    const displayPhone = typeof (request.data && request.data.phone) === "string" ?
    request.data.phone.trim() : "";
    if (!canonicalPhone) {
      throw new HttpsError("invalid-argument", "Enter a valid Indian phone number.");
    }
    const newHash = phoneHash(canonicalPhone);
    const newIndexRef = firestore.collection(INDEX_COLLECTION).doc(newHash);
    const assignmentRef = firestore.collection(ASSIGNMENT_COLLECTION).doc(ownerUid);
    const ownerRef = firestore.collection("users").doc(ownerUid);
    const profileRef = ownerRef.collection("profile").doc("main");
    const libraryRef = ownerRef.collection("libraries").doc("default_library");
    const subscriptionRef = ownerRef.collection("subscription").doc("current");
    await firestore.runTransaction(async (transaction) => {
      await assertNotStudentProfileDocument(firestore, ownerUid, transaction);
      const ownerSnapshot = await transaction.get(ownerRef);
      const profileSnapshot = await transaction.get(profileRef);
      const librarySnapshot = await transaction.get(libraryRef);
      const subscriptionSnapshot = await transaction.get(subscriptionRef);
      const newIndexSnapshot = await transaction.get(newIndexRef);
      const assignmentSnapshot = await transaction.get(assignmentRef);
      if (ownerSnapshot.exists && ownerSnapshot.data().status === "blocked") {
        throw new HttpsError(
            "permission-denied",
            "Your account is blocked. Please contact support.",
        );
      }
      const subscription = subscriptionSnapshot.data() || {};
      const endDate = subscription.endDate;
      const active = subscription.status === "active" ||
        subscription.status === "trial";
      if (!active || !(endDate instanceof Timestamp) ||
        endDate.toMillis() <= Date.now()) {
        throw new HttpsError(
            "permission-denied",
            "An active subscription is required.",
        );
      }
      const oldCanonical = normalizePhone(ownerSnapshot.data() && ownerSnapshot.data().phoneNormalized);
      const assignedHash = assignmentSnapshot.exists ?
      String(assignmentSnapshot.data().phoneHash || "").trim() : "";
      const fallbackOldHash = oldCanonical ? phoneHash(oldCanonical) : "";
      const oldHash = assignedHash || fallbackOldHash;
      const existingUid = newIndexSnapshot.exists ?
      String(newIndexSnapshot.data().ownerUid || "").trim() : "";
      if (existingUid && existingUid !== ownerUid) {
        throw new HttpsError(
            "already-exists",
            "This phone number is already linked to another account.",
        );
      }
      const phoneDataMatches = (snapshot) => snapshot.exists &&
      snapshot.data().phone === displayPhone &&
      snapshot.data().phoneNormalized === canonicalPhone;
      const samePhoneAlreadySynchronized = oldCanonical === canonicalPhone &&
      assignedHash === newHash && existingUid === ownerUid &&
      phoneDataMatches(ownerSnapshot) && phoneDataMatches(profileSnapshot) &&
      phoneDataMatches(librarySnapshot);
      if (samePhoneAlreadySynchronized) return;

      const oldIndexRef = oldHash && oldHash !== newHash ?
      firestore.collection(INDEX_COLLECTION).doc(oldHash) : null;
      const oldIndexSnapshot = oldIndexRef ? await transaction.get(oldIndexRef) : null;
      const data = {
        phone: displayPhone,
        phoneNormalized: canonicalPhone,
        updatedAt: FieldValue.serverTimestamp(),
      };
      transaction.set(newIndexRef, {
        ownerUid,
        version: 1,
        createdAt: newIndexSnapshot.exists && newIndexSnapshot.data().createdAt ?
        newIndexSnapshot.data().createdAt : FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      transaction.set(assignmentRef, {
        ownerUid,
        phoneHash: newHash,
        updatedAt: FieldValue.serverTimestamp(),
      });
      transaction.set(ownerRef, data, {merge: true});
      transaction.set(profileRef, data, {merge: true});
      transaction.set(libraryRef, data, {merge: true});
      if (oldIndexRef && oldIndexSnapshot.exists &&
        oldIndexSnapshot.data().ownerUid === ownerUid) {
        transaction.delete(oldIndexRef);
      }
    });
    return {updated: true};
  };
}

exports.updateOwnerLoginPhone = onCall(createUpdateOwnerLoginPhoneHandler({
  firestore: db,
  assertNotBlocked: assertOwnerNotBlocked,
}));

exports._test = {
  INDEX_COLLECTION,
  ASSIGNMENT_COLLECTION,
  RATE_COLLECTION,
  normalizePhone,
  phoneHash,
  reservePhoneAlias,
  createReserveOwnerPhoneLoginHandler,
  verifyFirebasePassword,
  createPhonePasswordLoginHandler,
  createUpdateOwnerLoginPhoneHandler,
};
