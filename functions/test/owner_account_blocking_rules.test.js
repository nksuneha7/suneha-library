/* eslint-disable require-jsdoc, max-len */
const {test} = require("node:test");
const assert = require("node:assert/strict");

test("P1-01: direct SDK/API blocking, signup, status protection and Super Admin", {
  skip: !process.env.FIRESTORE_EMULATOR_HOST || !process.env.FIREBASE_AUTH_EMULATOR_HOST,
}, async () => {
  const project = "demo-suneha-p101";
  const base = `http://${process.env.FIRESTORE_EMULATOR_HOST}/v1/projects/${project}/databases/(default)/documents`;
  const authBase = `http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=fake-key`;
  async function account(label) {
    const result = await fetch(authBase, {method: "POST", headers: {"Content-Type": "application/json"},
      body: JSON.stringify({email: `${label}-${Date.now()}@example.test`, password: "Test-password-123!", returnSecureToken: true})});
    assert.equal(result.status, 200, await result.clone().text());
    const data = await result.json();
    return {uid: data.localId, token: data.idToken};
  }
  function value(data) {
    if (data === null) return {nullValue: null};
    if (typeof data === "string") return {stringValue: data};
    if (typeof data === "boolean") return {booleanValue: data};
    if (Number.isInteger(data)) return {integerValue: String(data)};
    if (data instanceof Date) return {timestampValue: data.toISOString()};
    return {mapValue: {fields: Object.fromEntries(Object.entries(data).map(([key, v]) => [key, value(v)]))}};
  }
  async function request(path, token, method = "GET", data) {
    const result = await fetch(`${base}/${path}`, {method,
      headers: {"Content-Type": "application/json", ...(token ? {Authorization: `Bearer ${token}`} : {})},
      body: data === undefined ? undefined : JSON.stringify(data)});
    const body = await result.text();
    return {status: result.status, body};
  }
  async function write(path, token, data, mask) {
    return request(path + (mask ? "?" + mask.map((key) => `updateMask.fieldPaths=${key}`).join("&") : ""),
        token, "PATCH", {fields: value(data).mapValue.fields});
  }
  async function expectStatus(result, expected, label) {
    assert.equal(result.status, expected, `${label}: ${result.body}`);
  }
  const owner = await account("owner");
  const admin = await account("admin");
  const other = await account("other");
  const signup = await account("signup");
  const setupTransition = await account("setup-transition");
  const root = `users/${owner.uid}`;
  const library = `${root}/libraries/default_library`;
  const future = new Date(Date.now() + 86400000);
  await expectStatus(await write(`super_admins/${admin.uid}`, "owner", {role: "super_admin", isActive: true}), 200, "seed admin");
  await write(root, "owner", {uid: owner.uid, status: "active", updatedAt: new Date()});
  await write(`${root}/subscription/current`, "owner", {status: "active", endDate: future});
  await expectStatus(await write(`${root}/subscription/current`, owner.token, {status: "trial"}), 403, "P0-01 subscription forgery denied");
  await expectStatus(await request(`${root}/internal/first_free_trial`, owner.token), 403, "P0-01 marker unreadable");
  await expectStatus(await write(`${root}/internal/first_free_trial`, owner.token, {planId: "forged"}), 403, "P0-01 marker unwritable");
  const globals = [
    ["plans/p101-plan", {isActive: true}],
    ["coupons/p101-coupon", {isActive: true, isGlobal: true}],
    ["subscription_requests/p101-request", {ownerUid: owner.uid, status: "pending"}],
  ];
  for (const [path, data] of globals) {
    await write(path, "owner", data);
    await expectStatus(await request(path, owner.token), 200, `active global read ${path}`);
  }
  await write(library, "owner", {ownerUid: owner.uid, libraryId: "default_library"});
  const paths = ["subscription/current", "profile/current", "devices/device-one", "internal/trusted_time",
    "libraries/default_library", ...["students", "rooms", "seats", "expenses", "fee_transactions", "shifts",
      "student_search_index", "seat_assignments", "seat_schedules", "deleted_records", "counters", "dashboard_stats"]
        .map((collection) => `libraries/default_library/${collection}/sample`)];
  for (const path of paths) {
    if (path === "subscription/current" || path === "libraries/default_library") continue;
    await write(`${root}/${path}`, "owner", {ownerUid: owner.uid, libraryId: "default_library", sample: true});
  }
  for (const path of paths) await expectStatus(await request(`${root}/${path}`, owner.token), 200, `active read ${path}`);
  await write("auth_phone_index/p101-phone", "owner", {ownerUid: owner.uid});

  await expectStatus(
      await request("auth_phone_assignments/p101-owner", owner.token),
      403,
      "owner phone assignment read denied",
  );

  await expectStatus(
      await write("auth_phone_assignments/p101-owner", owner.token, {phoneHash: "test"}),
      403,
      "owner phone assignment write denied",
  );

  await expectStatus(
      await request("auth_phone_login_rate_limits/p101-phone", owner.token),
      403,
      "owner phone rate limit read denied",
  );

  await expectStatus(
      await write("auth_phone_login_rate_limits/p101-phone", owner.token, {attempts: 0}),
      403,
      "owner phone rate limit write denied",
  );

  await expectStatus(await request("auth_phone_index/p101-phone", null), 403, "anonymous phone index read denied");
  await expectStatus(await request("auth_phone_index/p101-phone", owner.token), 403, "owner phone index read denied");
  await expectStatus(await write("auth_phone_index/p101-phone", owner.token, {ownerUid: owner.uid}), 403, "owner phone index write denied");
  await expectStatus(await write("auth_phone_index/p101-phone", other.token, {ownerUid: other.uid}), 403, "other owner alias overwrite denied");
  await expectStatus(await write("login_index/p101-login", owner.token, {ownerUid: owner.uid}), 403, "legacy login index owner write denied");
  await expectStatus(await write(root, owner.token, {phone: "+919999999999"}, ["phone"]), 403, "owner root phone update is server-only");
  await expectStatus(await write(`${root}/profile/current`, owner.token, {phone: "+919999999999"}, ["phone"]), 403, "owner profile phone update is server-only");
  await expectStatus(await write(library, owner.token, {phone: "+919999999999"}, ["phone"]), 403, "owner library phone update is server-only");
  await expectStatus(await write(`${library}/alerts/new`, owner.token, {ownerUid: owner.uid, libraryId: "default_library"}), 200, "active create");
  await expectStatus(await write(root, owner.token, {status: "blocked"}, ["status"]), 403, "owner cannot change status");
  await expectStatus(await write(root, owner.token, {}, ["status"]), 403, "owner cannot remove status");
  await expectStatus(await write(root, admin.token, {status: "blocked"}, ["status"]), 200, "admin blocks");
  await expectStatus(await write(`${root}/account_status/current`, admin.token, {isBlocked: true}), 200, "admin mirror write");
  // The token is deliberately reused after blocking, without refresh or sign-out.
  await expectStatus(await request(root, owner.token), 200, "blocked screen root read");
  await expectStatus(await request(`${root}/account_status/current`, owner.token), 200, "blocked mirror read");
  // Privacy/account-management access remains available with the blocked token.
  const deletionPath = `account_deletion_requests/${owner.uid}`;
  const otherDeletionPath = `account_deletion_requests/${other.uid}`;
  async function createDeletion(path, token, ownerUid, status = "pending") {
    const result = await fetch(`${base}:commit`, {method: "POST",
      headers: {"Content-Type": "application/json", "Authorization": `Bearer ${token}`},
      body: JSON.stringify({writes: [{
        update: {name: `projects/${project}/databases/(default)/documents/${path}`,
          fields: value({ownerUid, status}).mapValue.fields},
        updateTransforms: [{fieldPath: "requestedAt", setToServerValue: "REQUEST_TIME"}],
        currentDocument: {exists: false},
      }]}),
    });
    return {status: result.status, body: await result.text()};
  }
  await expectStatus(await createDeletion(deletionPath, owner.token, other.uid), 403, "deletion ownerUid validation");
  await expectStatus(await createDeletion(deletionPath, owner.token, owner.uid, "approved"), 403, "deletion pending validation");
  await expectStatus(await write(deletionPath, owner.token, {
    ownerUid: owner.uid, status: "pending", requestedAt: new Date(0),
  }), 403, "deletion requestedAt validation");
  await expectStatus(await createDeletion(otherDeletionPath, owner.token, other.uid), 403, "blocked cross-owner deletion create denied");
  await expectStatus(await createDeletion(otherDeletionPath, admin.token, other.uid), 403, "admin cannot create for another owner");
  await expectStatus(await createDeletion(deletionPath, owner.token, owner.uid), 200, "blocked owner valid deletion create");
  await expectStatus(await request(deletionPath, owner.token), 200, "blocked owner deletion read");
  await expectStatus(await createDeletion(otherDeletionPath, other.token, other.uid), 200, "other owner deletion create");
  await expectStatus(await request(otherDeletionPath, owner.token), 403, "blocked cross-owner deletion read denied");
  await expectStatus(await write(deletionPath, owner.token, {status: "approved"}, ["status"]), 403, "owner deletion update denied");
  await expectStatus(await request(deletionPath, owner.token, "DELETE"), 403, "owner deletion delete denied");
  await expectStatus(await request(deletionPath, admin.token), 200, "admin deletion read");
  await expectStatus(await request("account_deletion_requests", admin.token), 200, "admin deletion list");
  await expectStatus(await write(deletionPath, admin.token, {status: "approved"}, ["status"]), 200, "admin deletion update");
  await expectStatus(await request(deletionPath, admin.token, "DELETE"), 200, "admin deletion delete");
  for (const [path] of globals) await expectStatus(await request(path, owner.token), 403, `blocked global read ${path}`);
  await expectStatus(await write("login_index/p101-blocked", owner.token, {ownerUid: owner.uid}), 403, "blocked login index write");
  await expectStatus(await write("subscription_requests/p101-blocked", owner.token, {ownerUid: owner.uid}), 403, "blocked subscription request");
  for (const path of paths) await expectStatus(await request(`${root}/${path}`, owner.token), 403, `blocked read ${path}`);
  await expectStatus(await request(`${library}/students`, owner.token), 403, "blocked collection list");
  await expectStatus(await write(`${library}/alerts/blocked`, owner.token, {ownerUid: owner.uid, libraryId: "default_library"}), 403, "blocked create");
  await expectStatus(await write(`${library}/rooms/sample`, owner.token, {sample: false}, ["sample"]), 403, "blocked update");
  await expectStatus(await request(`${library}/rooms/sample`, owner.token, "DELETE"), 403, "blocked delete");
  await expectStatus(await write(root, owner.token, {status: "active"}, ["status"]), 403, "self unblock denied");
  await expectStatus(await write(root, owner.token, {emailVerified: true}, ["emailVerified"]), 403, "blocked metadata update denied");
  await expectStatus(await write(`${root}/account_status/current`, owner.token, {isBlocked: false}), 403, "owner mirror write denied");
  await expectStatus(await request(root, other.token), 403, "cross owner denied");
  await expectStatus(await request(root, null), 403, "anonymous denied");
  for (const path of paths.filter((path) => path !== "internal/trusted_time")) {
    await expectStatus(await request(`${root}/${path}`, admin.token), 200, `admin read blocked ${path}`);
  }
  await expectStatus(await request("users", admin.token), 200, "admin list");
  await expectStatus(await write(root, admin.token, {status: "active"}, ["status"]), 200, "admin unblocks");
  for (const path of paths) await expectStatus(await request(`${root}/${path}`, owner.token), 200, `unblocked read ${path}`);
  await expectStatus(await write(`${library}/rooms/sample`, owner.token, {sample: false}, ["sample"]), 200, "unblocked update");
  await expectStatus(await write(root, owner.token, {emailVerified: true}, ["emailVerified"]), 200, "active metadata update");
  const setupTransitionRoot = `users/${setupTransition.uid}`;

  await expectStatus(
      await write(setupTransitionRoot, setupTransition.token, {
        uid: setupTransition.uid,
        isLibrarySetupComplete: false,
      }),
      200,
      "setup transition owner creation",
  );

  await expectStatus(
      await write(
          setupTransitionRoot,
          setupTransition.token,
          {isLibrarySetupComplete: true},
          ["isLibrarySetupComplete"],
      ),
      200,
      "setup false to true allowed",
  );

  await expectStatus(
      await write(
          setupTransitionRoot,
          setupTransition.token,
          {isLibrarySetupComplete: false},
          ["isLibrarySetupComplete"],
      ),
      403,
      "setup true to false denied",
  );
  const signupRoot = `users/${signup.uid}`;
  await expectStatus(await request(signupRoot, signup.token), 404, "missing owner readable");
  await expectStatus(await write(`${signupRoot}/profile/current`, signup.token, {name: "Signup"}), 200, "early signup profile");
  await expectStatus(await write(signupRoot, signup.token, {uid: signup.uid, status: "active"}), 200, "initial owner creation");
  await expectStatus(await write(`${signupRoot}/libraries/default_library`, signup.token, {ownerUid: signup.uid}), 200, "initial library creation");
  await expectStatus(await write(signupRoot, signup.token, {usernameLower: "sunlegacy"}, ["usernameLower"]), 200, "legacy signup username assignment");
  await expectStatus(await write("login_index/sunlegacy", signup.token, {
    uid: signup.uid, ownerUid: signup.uid, username: "SUNLEGACY",
  }), 200, "legacy signup own username alias remains compatible");
  await write(`users/${other.uid}`, "owner", {
    uid: other.uid, usernameLower: "sunlegacy",
  });
  await expectStatus(await write("login_index/sunlegacy", other.token, {
    uid: other.uid, ownerUid: other.uid, username: "SUNLEGACY",
  }), 403, "another owner cannot reassign legacy alias");
  await expectStatus(await write(`users/${other.uid}/profile/current`, other.token, {name: "Legacy"}), 200, "missing status allowed");
});
