/* eslint-disable require-jsdoc, max-len */
"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const crypto = require("node:crypto");
const {readFileSync} = require("node:fs");
const {createOwnerAuthorization, sessionProofRecord} = require("../security/owner_authorization");
const {publicKey, verifyProof, payload} = require("../security/installation_proof");
const {deviceLimit, generation} = require("../security/authorization_contract");
const {MemoryStore} = require("./helpers/security_memory_store");

function keyPair(curve = "prime256v1") {
  const key = crypto.generateKeyPairSync("ec", {namedCurve: curve});
  return {...key, encoded: key.publicKey.export({format: "der", type: "spki"}).toString("base64url")};
}

function fixture({status = "active", limit = 2, uid = "synthetic-owner"} = {}) {
  const db = new MemoryStore();
  db.projectId = "demo-suneha-main-renewal";
  let at = 1800000000000;
  const tokens = new Map();
  const calls = [];
  const auth = {app: {options: {projectId: db.projectId}}, verifyIdToken: async (token, revoked) => {
    calls.push({revoked});
    if (!tokens.has(token)) throw new Error("Invalid synthetic token");
    return structuredClone(tokens.get(token));
  }, createCustomToken: async (targetUid, claims) => `custom-jwt-${targetUid}-${claims.sunehaSessionId}`};
  db.seed(`users/${uid}`, {status: "active", isLibrarySetupComplete: true});
  const sub = {status, endDate: new Date(at + (status === "expired" ? -1000 : 3600000)),
    entitlementSnapshot: {schemaVersion: 2, limits: {devices: {unlimited: false, value: limit}}}};
  db.seed(`users/${uid}/subscription/current`, sub);
  const service = createOwnerAuthorization({db, auth, projectId: "demo-suneha-main-renewal", now: () => at});
  const f = {db, auth, service, uid, calls, advance: (milliseconds) => {
    at += milliseconds;
  },
  now: () => at, key: keyPair(), counter: 0};
  f.admit = async (session, owner = uid, overrides = {}) => {
    const token = `synthetic-${tokens.size}`;
    tokens.set(token, {uid: owner, exp: Math.floor((at + 3600000) / 1000),
      ...(session ? {sunehaSessionId: session.sessionId, sunehaAuthorizationVersion: 1} : {}), ...overrides});
    return service.authenticate(token);
  };
  f.begin = async (handle, key = f.key, action = "issue-session", targetSessionId) => service.begin(handle, {
    operationId: `operation_${String(++f.counter).padStart(16, "0")}`,
    publicKey: key.encoded, action, ...(targetSessionId ? {targetSessionId} : {}),
  });
  f.proof = (challenge, key = f.key) => ({challengeId: challenge.challengeId,
    signature: crypto.sign("sha256", Buffer.from(challenge.payload, "base64url"), key.privateKey).toString("base64url")});
  f.issue = async (handle, key = f.key) => {
    const challenge = await f.begin(handle, key);
    return service.complete(handle, f.proof(challenge, key));
  };
  f.issueTwoPhase = async (handle, key = f.key) => {
    const challenge = await f.begin(handle, key);
    return service.issueSession(handle, f.proof(challenge, key));
  };
  f.sessionInput = (sessionId, action = "activate-session", pair = f.key) => ({sessionId,
    signature: crypto.sign("sha256", payload(sessionProofRecord(
        db.read(`users/${uid}/security_sessions/${sessionId}`), db.projectId, action)), pair.privateKey).toString("base64url")});
  f.activate = async (handle, sessionId) => service.activateSession(handle, f.sessionInput(sessionId));
  f.devicePath = (key = f.key) => `users/${uid}/devices/key_${publicKey(key.encoded).hash}`;
  return f;
}

function denied(reason) {
  return (error) => error.name === "AuthorizationError" && error.reason === reason &&
    ["permission-denied", "unauthenticated", "invalid-argument", "resource-exhausted", "failed-precondition"].includes(error.code);
}

test("module remains inactive, does not initialize Firebase or import in index.js", () => {
  const source = readFileSync(require.resolve("../security/owner_authorization"), "utf8");
  assert.equal(/require\(["']firebase-admin|initializeApp\(/.test(source), false);
  assert.equal(/require\(["'].\/security\/owner_authorization/.test(readFileSync(require.resolve("../index"), "utf8")), false);
});

test("active owner enrolls atomically using purchased snapshot and receives write lease", async () => {
  const f = fixture(); const handle = await f.admit();
  const result = await f.issue(handle);
  assert.equal(result.scope, "protected-write"); assert.equal(result.enrolled, true);
  assert.equal(f.db.read(f.devicePath()).security.keyHash, publicKey(f.key.encoded).hash);
  assert.equal(f.db.read(`users/${f.uid}/internal/device_registration_lock`).version, 1);
  assert.equal((await f.service.authorize(await f.admit(result), "write")).ownerUid, f.uid);
  assert.ok(f.calls.every((call) => call.revoked === true));
});

test("trial owner follows the same purchased device-limit contract", async () => {
  const f = fixture({status: "trial"}); const handle = await f.admit();
  assert.equal((await f.issue(handle)).scope, "protected-write");
});

test("reopen proof issues a fresh lease without registering or updating the device again", async () => {
  const f = fixture(); const handle = await f.admit(); const first = await f.issue(handle);
  const before = f.db.read(f.devicePath()); const lock = f.db.read(`users/${f.uid}/internal/device_registration_lock`);
  f.advance(1000); const second = await f.issue(handle);
  assert.notEqual(first.sessionId, second.sessionId); assert.equal(second.enrolled, false);
  assert.deepEqual(f.db.read(f.devicePath()), before);
  assert.deepEqual(f.db.read(`users/${f.uid}/internal/device_registration_lock`), lock);
});

test("pending begin retry returns exactly the original challenge", async () => {
  const f = fixture(); const handle = await f.admit();
  const request = {operationId: "idempotent_operation", publicKey: f.key.encoded, action: "issue-session"};
  const first = await f.service.begin(handle, request); const before = f.db.writes;
  assert.deepEqual(await f.service.begin(handle, request), first); assert.equal(f.db.writes, before);
});

test("completed duplicate proof returns same lease without extending its lifetime", async () => {
  const f = fixture(); const handle = await f.admit(); const challenge = await f.begin(handle);
  const proof = f.proof(challenge); const first = await f.service.complete(handle, proof); const before = f.db.writes;
  f.advance(61000); const retry = await f.service.complete(handle, proof);
  assert.equal(retry.sessionId, first.sessionId); assert.equal(retry.expiresAtMs, first.expiresAtMs);
  assert.equal(retry.enrolled, false); assert.equal(f.db.writes, before);
});

test("concurrent completions consume a nonce once and create only one device/session", async () => {
  const f = fixture(); const handle = await f.admit(); const c = await f.begin(handle); const p = f.proof(c);
  const results = await Promise.all([f.service.complete(handle, p), f.service.complete(handle, p)]);
  assert.equal(results[0].sessionId, results[1].sessionId);
  assert.equal([...f.db.records.keys()].filter((key) => key.includes("/security_sessions/")).length, 1);
  assert.ok(f.db.conflicts > 0);
});

test("independent concurrent last-slot proofs have exactly one winner", async () => {
  const f = fixture({limit: 1}); const handle = await f.admit(); const secondKey = keyPair();
  const secondService = createOwnerAuthorization({db: f.db, auth: f.auth,
    projectId: f.db.projectId, now: f.now});
  const secondHandle = await secondService.authenticate("synthetic-0");
  const [a, b] = await Promise.all([f.begin(handle), secondService.begin(secondHandle, {
    operationId: "independent_operation", publicKey: secondKey.encoded, action: "issue-session",
  })]);
  const results = await Promise.allSettled([f.service.complete(handle, f.proof(a)),
    secondService.complete(secondHandle, f.proof(b, secondKey))]);
  assert.equal(results.filter((r) => r.status === "fulfilled").length, 1);
  const failure = results.find((r) => r.status === "rejected").reason;
  assert.equal(failure.code, "resource-exhausted"); assert.equal(failure.reason, "device-limit");
  assert.equal([...f.db.records.keys()].filter((key) => key.includes("/devices/")).length, 1);
  assert.ok(f.db.conflicts > 0);
});

test("legacy device at limit is preserved, not adopted, deleted or double-counted", async () => {
  const f = fixture({limit: 1}); const legacyPath = `users/${f.uid}/devices/android_legacy`;
  f.db.seed(legacyPath, {id: "android_legacy", ownerUid: f.uid, deviceName: "synthetic"});
  const handle = await f.admit(); const c = await f.begin(handle); const before = f.db.snapshot();
  await assert.rejects(f.service.complete(handle, f.proof(c)), denied("device-limit"));
  assert.deepEqual(f.db.snapshot(), before);
});

test("an unbound record at a derived key ID cannot be silently adopted", async () => {
  const f = fixture(); f.db.seed(f.devicePath(), {ownerUid: f.uid});
  await assert.rejects(f.begin(await f.admit()), denied("legacy-device-proof-required"));
});

for (const field of ["ownerUid", "deviceId", "role", "limit", "generation", "scope"]) {
  test(`client-controlled ${field} is rejected rather than trusted`, async () => {
    const f = fixture(); const handle = await f.admit();
    await assert.rejects(f.service.begin(handle, {operationId: "operation_123456789", publicKey: f.key.encoded,
      action: "issue-session", [field]: "forged"}), denied("invalid-request"));
  });
}

test("caller cannot fabricate an authenticated handle", async () => {
  const f = fixture(); await assert.rejects(f.service.begin({uid: f.uid}, {}), denied("authentication-required"));
  await assert.rejects(f.service.authenticate("unknown"), denied("authentication-required"));
});

test("authentication handles cannot cross service instances", async () => {
  const f = fixture(); const other = fixture();
  await assert.rejects(other.service.begin(await f.admit(), {}), denied("authentication-required"));
});

test("unknown/wrong-owner challenge cannot consume another owner's nonce", async () => {
  const f = fixture(); const handle = await f.admit(); const challenge = await f.begin(handle);
  f.db.seed("users/other-owner", {isLibrarySetupComplete: true}); const other = await f.admit(null, "other-owner");
  await assert.rejects(f.service.complete(other, f.proof(challenge)), denied("challenge-not-found"));
});

for (const mutate of ["wrong-key", "malformed", "altered-payload"]) {
  test(`installation proof ${mutate} is rejected without mutation`, async () => {
    const f = fixture(); const handle = await f.admit(); const challenge = await f.begin(handle);
    let proof = f.proof(challenge);
    if (mutate === "wrong-key") proof = f.proof(challenge, keyPair());
    if (mutate === "malformed") proof.signature = "not-a-signature";
    if (mutate === "altered-payload") proof = f.proof({...challenge, payload: Buffer.from("different action").toString("base64url")});
    const before = f.db.snapshot();
    await assert.rejects(f.service.complete(handle, proof), denied("invalid-installation-proof"));
    assert.deepEqual(f.db.snapshot(), before);
  });
}

test("P-384 and noncanonical public keys are rejected", () => {
  assert.throws(() => publicKey(keyPair("secp384r1").encoded), denied("invalid-installation-key"));
  assert.throws(() => publicKey(keyPair().encoded + "="), denied("invalid-installation-key"));
});

test("signatures are action/project/UID/target bound", async () => {
  const f = fixture(); const c = await f.begin(await f.admit());
  const record = f.db.read(`users/${f.uid}/security_challenges/${c.challengeId}`);
  for (const [field, value] of [["action", "revoke-device"], ["projectId", "demo-other-project"],
    ["ownerUid", "other"], ["targetSessionId", "synthetic-target-id"]]) {
    assert.throws(() => verifyProof({...record, [field]: value}, f.proof(c).signature), denied("invalid-installation-proof"));
  }
});

test("expired pending challenge cannot enroll or issue a lease", async () => {
  const f = fixture(); const handle = await f.admit(); const c = await f.begin(handle); f.advance(60000);
  const before = f.db.snapshot();
  await assert.rejects(f.service.complete(handle, f.proof(c)), denied("challenge-expired-or-consumed"));
  assert.deepEqual(f.db.snapshot(), before);
});

test("operation ID cannot be rebound to a different key or action", async () => {
  const f = fixture(); const handle = await f.admit(); const c = await f.begin(handle);
  await assert.rejects(f.service.begin(handle, {operationId: c.operationId, publicKey: keyPair().encoded,
    action: "issue-session"}), denied("operation-conflict"));
  await assert.rejects(f.service.begin(handle, {operationId: c.operationId, publicKey: f.key.encoded,
    action: "revoke-device"}), denied("operation-conflict"));
});

test("expired unknown installation receives only renewal scope and consumes no device slot", async () => {
  const f = fixture({status: "expired"}); const handle = await f.admit(); const session = await f.issue(handle);
  assert.equal(session.scope, "renewal-only"); assert.equal(session.enrolled, false);
  assert.equal(f.db.read(f.devicePath()), undefined);
  const admitted = await f.admit(session);
  await f.service.authorize(admitted, "renewal");
  await assert.rejects(f.service.authorize(admitted, "read"), denied("renewal-only"));
  await assert.rejects(f.service.authorize(admitted, "write"), denied("renewal-only"));
});

test("expired genuinely key-bound installation retains read-only but not write authorization", async () => {
  const f = fixture(); const handle = await f.admit(); await f.issue(handle);
  f.db.seed(`users/${f.uid}/subscription/current`, {status: "expired", endDate: new Date(f.now() - 1)});
  const session = await f.issue(handle); assert.equal(session.scope, "protected-read-only");
  const admitted = await f.admit(session); await f.service.authorize(admitted, "read");
  await assert.rejects(f.service.authorize(admitted, "write"), denied("read-only"));
});

test("a protected-write lease downgrades writes on live subscription expiry", async () => {
  const f = fixture(); const handle = await f.admit(); const session = await f.issue(handle);
  f.db.seed(`users/${f.uid}/subscription/current`, {status: "active", endDate: new Date(f.now() - 1)});
  const admitted = await f.admit(session);
  assert.equal((await f.service.authorize(admitted, "read")).scope, "protected-read-only");
  await assert.rejects(f.service.authorize(admitted, "write"), denied("read-only"));
});

test("payment failure/no authoritative renewal never promotes recovery", async () => {
  const f = fixture({status: "expired"}); const handle = await f.admit(); const first = await f.issue(handle);
  const second = await f.issue(handle); assert.equal(first.scope, "renewal-only"); assert.equal(second.scope, "renewal-only");
  await assert.rejects(f.service.authorize(await f.admit(second), "read"), denied("renewal-only"));
});

test("trusted renewal requires new proof/enrollment; old recovery token remains restricted", async () => {
  const f = fixture({status: "expired"}); const handle = await f.admit(); const recovery = await f.issue(handle);
  f.db.seed(`users/${f.uid}/subscription/current`, {status: "active", endDate: new Date(f.now() + 3600000),
    entitlementSnapshot: {limits: {devices: {unlimited: false, value: 1}}}});
  await assert.rejects(f.service.authorize(await f.admit(recovery), "read"), denied("renewal-only"));
  const protectedSession = await f.issue(handle); assert.equal(protectedSession.enrolled, true);
  await f.service.authorize(await f.admit(protectedSession), "write");
});

test("trusted renewal with occupied legacy slots still fails the existing device limit", async () => {
  const f = fixture({status: "expired"}); const handle = await f.admit(); await f.issue(handle);
  f.db.seed(`users/${f.uid}/devices/legacy`, {ownerUid: f.uid});
  f.db.seed(`users/${f.uid}/subscription/current`, {status: "active", endDate: new Date(f.now() + 3600000),
    entitlementSnapshot: {maxDevices: 1}});
  await assert.rejects(f.issue(handle), denied("device-limit"));
});

test("expired session is denied even with a valid refreshed Firebase identity", async () => {
  const f = fixture(); const session = await f.issue(await f.admit()); f.advance(900000);
  await assert.rejects(f.service.authorize(await f.admit(session), "read"), denied("session-not-authorized"));
});

test("claims without a live session and plain owner tokens are insufficient", async () => {
  const f = fixture();
  await assert.rejects(f.service.authorize(await f.admit(), "read"), denied("session-claims-required"));
  await assert.rejects(f.service.authorize(await f.admit({sessionId: "nonexistent_session"}), "read"), denied("session-not-authorized"));
});

test("expired authentication handle cannot keep operating", async () => {
  const f = fixture(); const handle = await f.admit(); f.advance(3600000);
  await assert.rejects(f.begin(handle), denied("authentication-required"));
});

for (const status of ["blocked", "disabled", "rejected", "suspended", "unknown"]) {
  test(`${status} owner cannot issue or use a session`, async () => {
    const f = fixture(); const handle = await f.admit(); const session = await f.issue(handle);
    f.db.seed(`users/${f.uid}`, {status, isLibrarySetupComplete: true});
    await assert.rejects(f.begin(handle), denied("owner-not-eligible"));
    await assert.rejects(f.service.authorize(await f.admit(session), "read"), denied("owner-not-eligible"));
  });
}

test("missing/incomplete owner and separate Super Admin cannot enter owner issuance", async () => {
  const f = fixture(); const handle = await f.admit();
  f.db.seed(`users/${f.uid}`, {isLibrarySetupComplete: false});
  await assert.rejects(f.begin(handle), denied("owner-not-eligible"));
  f.db.seed(`users/${f.uid}`, {isLibrarySetupComplete: true});
  f.db.seed(`super_admins/${f.uid}`, {role: "super_admin", isActive: true});
  await assert.rejects(f.begin(handle), denied("separate-admin-authorization-required"));
});

test("signed session revocation is idempotent and rejects the original session afterward", async () => {
  const f = fixture(); const handle = await f.admit(); const session = await f.issue(handle);
  const c = await f.begin(handle, f.key, "revoke-session", session.sessionId); const p = f.proof(c);
  await f.service.complete(handle, p); const writes = f.db.writes;
  assert.deepEqual(await f.service.complete(handle, p), {revoked: true}); assert.equal(f.db.writes, writes);
  await assert.rejects(f.service.authorize(await f.admit(session), "read"), denied("session-not-authorized"));
});

test("another installation key cannot revoke a session it does not own", async () => {
  const f = fixture(); const handle = await f.admit(); const session = await f.issue(handle); const other = keyPair();
  const c = await f.begin(handle, other, "revoke-session", session.sessionId); const before = f.db.snapshot();
  await assert.rejects(f.service.complete(handle, f.proof(c, other)), denied("session-not-owned"));
  assert.deepEqual(f.db.snapshot(), before);
});

test("device revocation frees only its slot, leaves legacy devices and prevents key reenrollment", async () => {
  const f = fixture(); const handle = await f.admit(); const session = await f.issue(handle);
  f.db.seed(`users/${f.uid}/devices/legacy`, {ownerUid: f.uid});
  const c = await f.begin(handle, f.key, "revoke-device"); await f.service.complete(handle, f.proof(c));
  assert.equal(f.db.read(f.devicePath()), undefined); assert.ok(f.db.read(`users/${f.uid}/devices/legacy`));
  await assert.rejects(f.service.authorize(await f.admit(session), "read"), denied("session-not-authorized"));
  await assert.rejects(f.begin(handle), denied("installation-revoked"));
});

test("owner generation revokes all leases and fences already-issued challenges", async () => {
  const f = fixture(); const handle = await f.admit(); const session = await f.issue(handle);
  const stale = await f.begin(handle); const revoke = await f.begin(handle, f.key, "revoke-owner-sessions");
  await f.service.complete(handle, f.proof(revoke));
  await assert.rejects(f.service.complete(handle, f.proof(stale)), denied("authorization-generation-changed"));
  await assert.rejects(f.service.authorize(await f.admit(session), "read"), denied("session-not-authorized"));
});

test("missing device or changed device generation rejects an otherwise valid lease", async () => {
  const f = fixture(); const session = await f.issue(await f.admit()); const device = f.db.read(f.devicePath());
  f.db.seed(f.devicePath(), {...device, security: {...device.security, generation: 1}});
  await assert.rejects(f.service.authorize(await f.admit(session), "read"), denied("device-not-authorized"));
  f.db.records.delete(f.devicePath()); f.db.touch(f.devicePath());
  await assert.rejects(f.service.authorize(await f.admit(session), "read"), denied("device-not-authorized"));
});

test("unknown state schema, malformed generation and missing purchased limits fail closed", async () => {
  const f = fixture(); f.db.seed(`users/${f.uid}/security_state/current`, {schemaVersion: 99, generation: 0});
  await assert.rejects(f.begin(await f.admit()), denied("invalid-authorization-state"));
  assert.throws(() => generation(-1), denied("invalid-generation"));
  assert.throws(() => deviceLimit({}), denied("missing-device-entitlement"));
  assert.throws(() => deviceLimit({entitlementSnapshot: {limits: {devices: null}, maxDevices: 0}}), denied("invalid-device-entitlement"));
});

for (const [snapshot, expected] of [[{maxDevices: 3}, 3], [{deviceLimit: 2}, 2], [{maxDevices: 0}, Infinity],
  [{deviceLimit: -1}, Infinity], [{limits: {devices: {unlimited: false, value: 3}}}, 3],
  [{limits: {devices: {unlimited: true, value: 0}}}, Infinity]]) {
  test(`grandfathered device snapshot ${JSON.stringify(snapshot)} preserves its limit`, () => {
    assert.equal(deviceLimit({entitlementSnapshot: snapshot}), expected);
  });
}

test("transaction/network failure is not an authorization denial or successful enrollment", async () => {
  const f = fixture(); const handle = await f.admit(); const before = f.db.snapshot();
  f.db.runTransaction = async () => {
    throw new Error("synthetic-offline-network-error");
  };
  await assert.rejects(f.begin(handle), /synthetic-offline-network-error/);
  assert.deepEqual(f.db.snapshot(), before);
});

test("protected backend operation checks authorization inside its own transaction", async () => {
  const f = fixture(); const session = await f.issue(await f.admit()); const handle = await f.admit(session);
  const record = `users/${f.uid}/libraries/default_library/alerts/synthetic`;
  await f.service.runAuthorized(handle, "write", async (tx, authorization) => {
    assert.ok(Object.isFrozen(authorization));
    assert.equal(authorization.ownerUid, f.uid);
    tx.set(f.db.doc(record), {synthetic: true, ownerUid: authorization.ownerUid});
  });
  assert.equal(f.db.read(record).ownerUid, f.uid);
});

test("revocation racing a protected write forces retry and denies the write", async () => {
  const f = fixture(); const session = await f.issue(await f.admit()); const handle = await f.admit(session);
  const record = `users/${f.uid}/libraries/default_library/alerts/synthetic`;
  let callbacks = 0;
  await assert.rejects(f.service.runAuthorized(handle, "write", async (tx) => {
    callbacks++;
    // Independent synthetic server mutation after guard reads, before commit.
    f.db.seed(`users/${f.uid}/security_state/current`, {schemaVersion: 1, generation: 1});
    tx.set(f.db.doc(record), {synthetic: true});
  }), denied("session-not-authorized"));
  assert.equal(callbacks, 1); assert.ok(f.db.conflicts > 0);
  assert.equal(f.db.read(record), undefined);
});

test("recovery cannot enter a protected backend callback", async () => {
  const f = fixture({status: "expired"}); const session = await f.issue(await f.admit()); let callbacks = 0;
  await assert.rejects(f.service.runAuthorized(await f.admit(session), "write", async () => {
    callbacks++;
  }), denied("renewal-only"));
  assert.equal(callbacks, 0);
});

test("same-owner stale claims cannot substitute a different stored session ID", async () => {
  const f = fixture(); const session = await f.issue(await f.admit());
  const path = `users/${f.uid}/security_sessions/${session.sessionId}`;
  f.db.seed(path, {...f.db.read(path), id: "different_session_id"});
  await assert.rejects(f.service.authorize(await f.admit(session), "read"), denied("session-not-authorized"));
});

test("active existing device does not bypass malformed purchased entitlements", async () => {
  const f = fixture(); const handle = await f.admit(); const session = await f.issue(handle);
  f.db.seed(`users/${f.uid}/subscription/current`, {status: "active", endDate: new Date(f.now() + 3600000)});
  await assert.rejects(f.issue(handle), denied("missing-device-entitlement"));
  await assert.rejects(f.service.authorize(await f.admit(session), "write"), denied("missing-device-entitlement"));
});

test("missing owner is not treated as a valid established owner", async () => {
  const f = fixture(); f.db.records.delete(`users/${f.uid}`); f.db.touch(`users/${f.uid}`);
  await assert.rejects(f.begin(await f.admit()), denied("owner-not-eligible"));
});

test("retries after session revocation cannot resurrect or extend the lease", async () => {
  const f = fixture(); const handle = await f.admit(); const issue = await f.begin(handle);
  const result = await f.service.complete(handle, f.proof(issue));
  const revoke = await f.begin(handle, f.key, "revoke-session", result.sessionId);
  await f.service.complete(handle, f.proof(revoke)); const before = f.db.snapshot();
  await assert.rejects(f.service.complete(handle, f.proof(issue)), denied("session-not-authorized"));
  assert.deepEqual(f.db.snapshot(), before);
});

test("cross-project Auth and Firestore dependencies are rejected before operations", () => {
  assert.throws(() => createOwnerAuthorization({db: {projectId: "demo-other", runTransaction() {}},
    auth: {verifyIdToken() {}, app: {options: {projectId: "demo-suneha-main-renewal"}}},
    projectId: "demo-suneha-main-renewal"}), /Project-bound/);
  assert.throws(() => createOwnerAuthorization({db: {projectId: "demo-suneha-main-renewal", runTransaction() {}},
    auth: {verifyIdToken() {}, app: {options: {projectId: "demo-other"}}},
    projectId: "demo-suneha-main-renewal"}), /Project-bound/);
});

test("failed atomic session write leaves no enrollment, consumed nonce or lock change", async () => {
  const f = fixture(); const handle = await f.admit(); const c = await f.begin(handle);
  const before = f.db.snapshot(); const run = f.db.runTransaction.bind(f.db);
  f.db.runTransaction = (callback) => run((tx) => callback({...tx, set: (reference, data, options) => {
    if (reference.path.includes("/security_sessions/")) throw new Error("synthetic-write-failure");
    tx.set(reference, data, options);
  }}));
  await assert.rejects(f.service.complete(handle, f.proof(c)), /synthetic-write-failure/);
  assert.deepEqual(f.db.snapshot(), before);
  f.db.runTransaction = run;
  assert.equal((await f.service.complete(handle, f.proof(c))).enrolled, true);
});

test("abandoned pending proof reserves no slot and cannot release another operation", async () => {
  const f = fixture({limit: 1}); const handle = await f.admit(); const other = keyPair();
  const abandoned = await f.begin(handle); await f.issue(handle, other);
  f.advance(60000);
  await assert.rejects(f.service.complete(handle, f.proof(abandoned)), denied("challenge-expired-or-consumed"));
  assert.ok(f.db.read(f.devicePath(other))); assert.equal(f.db.read(f.devicePath()), undefined);
});

test("revoking one device does not invalidate another owner's valid device slot or another installation", async () => {
  const f = fixture({limit: 2}); const handle = await f.admit(); const otherKey = keyPair();
  f.db.seed("users/different-owner/devices/legacy", {ownerUid: "different-owner"});
  await f.issue(handle); const other = await f.issue(handle, otherKey);
  const c = await f.begin(handle, f.key, "revoke-device"); await f.service.complete(handle, f.proof(c));
  await f.service.authorize(await f.admit(other), "write");
  assert.ok(f.db.read("users/different-owner/devices/legacy"));
});

test("valid identity for another owner cannot use this owner's session", async () => {
  const f = fixture(); const session = await f.issue(await f.admit());
  f.db.seed("users/different-owner", {isLibrarySetupComplete: true});
  await assert.rejects(f.service.authorize(await f.admit(session, "different-owner"), "read"), denied("session-not-authorized"));
});

for (const mutation of [{schemaVersion: 9}, {scope: "unknown"}, {state: "pending"},
  {expiresAt: "not-a-date"}, {ownerGeneration: 99}, {issuedAt: new Date(1900000000000)},
  {expiresAt: new Date(1900000000000)}]) {
  test(`malformed or stale session ${JSON.stringify(mutation)} fails closed`, async () => {
    const f = fixture(); const session = await f.issue(await f.admit());
    const path = `users/${f.uid}/security_sessions/${session.sessionId}`;
    f.db.seed(path, {...f.db.read(path), ...mutation});
    await assert.rejects(f.service.authorize(await f.admit(session), "read"), denied("session-not-authorized"));
  });
}

test("two-phase session issuance: issueSession mints token and creates pending session, cannot authorize before activation", async () => {
  const f = fixture(); const handle = await f.admit();
  const issued = await f.issueTwoPhase(handle);
  assert.equal(issued.state, "pending");
  assert.equal(issued.scope, "protected-write");
  assert.equal(issued.enrolled, true);
  assert.equal(issued.customToken, `custom-jwt-${f.uid}-${issued.sessionId}`);
  assert.equal(f.db.read(f.devicePath()).security.state, "pending");
  // Pending session cannot authorize protected operations
  await assert.rejects(f.service.authorize(await f.admit(issued), "read"), denied("session-not-authorized"));
  await assert.rejects(f.service.authorize(await f.admit(issued), "write"), denied("session-not-authorized"));
});

test("two-phase activation: activateSession transitions pending session and device to active, enabling operations", async () => {
  const f = fixture(); const handle = await f.admit();
  const issued = await f.issueTwoPhase(handle);
  const activated = await f.activate(await f.admit(issued), issued.sessionId);
  assert.equal(activated.state, "active");
  assert.equal(activated.sessionId, issued.sessionId);
  assert.equal(f.db.read(f.devicePath()).security.state, "active");
  const authRecord = await f.service.authorize(await f.admit(activated), "write");
  assert.equal(authRecord.ownerUid, f.uid);
  assert.equal(authRecord.scope, "protected-write");
});

test("4B plain owner identity cannot activate by session ID alone", async () => {
  const f = fixture(); const handle = await f.admit(); const issued = await f.issueTwoPhase(handle);
  await assert.rejects(f.service.activateSession(handle, {sessionId: issued.sessionId}),
      (error) => error.name === "AuthorizationError");
});

test("4B exchanged session identity still requires installation signature", async () => {
  const f = fixture(); const issued = await f.issueTwoPhase(await f.admit());
  await assert.rejects(f.service.activateSession(await f.admit(issued), {sessionId: issued.sessionId}),
      (error) => error.name === "AuthorizationError");
});

test("4B wrong installation signature cannot activate a session with matching claims", async () => {
  const f = fixture(); const issued = await f.issueTwoPhase(await f.admit());
  await assert.rejects(f.service.activateSession(await f.admit(issued),
      f.sessionInput(issued.sessionId, "activate-session", keyPair())), denied("invalid-installation-proof"));
});

test("4B activation proof cannot be reused as cancellation proof", async () => {
  const f = fixture(); const h = await f.admit(); const issued = await f.issueTwoPhase(h);
  await assert.rejects(f.service.cancelPendingSession(h, f.sessionInput(issued.sessionId)), denied("invalid-installation-proof"));
});

test("4B pending cancellation cannot delete a different operation reservation", async () => {
  const f = fixture(); const h = await f.admit(); const issued = await f.issueTwoPhase(h);
  const device = f.db.read(f.devicePath());
  f.db.seed(f.devicePath(), {...device, security: {...device.security, pendingSessionId: "different_session", operationId: "other_operation"}});
  await f.service.cancelPendingSession(h, f.sessionInput(issued.sessionId, "cancel-session"));
  assert.equal(f.db.read(f.devicePath()).security.pendingSessionId, "different_session");
});

test("4B concurrent activation consumes one reservation and does not extend deadline", async () => {
  const f = fixture(); const issued = await f.issueTwoPhase(await f.admit()); const h = await f.admit(issued);
  const results = await Promise.all([f.activate(h, issued.sessionId), f.activate(h, issued.sessionId)]);
  assert.equal(results[0].expiresAtMs, issued.expiresAtMs);
  assert.deepEqual(results[0], results[1]);
});

test("4B mint is outside transaction and tokens never persist in records", async () => {
  const f = fixture(); const run = f.db.runTransaction.bind(f.db); let depth = 0;
  f.db.runTransaction = async (callback) => {
    depth++; try {
      return await run(callback);
    } finally {
      depth--;
    }
  };
  f.auth.createCustomToken = async () => {
    assert.equal(depth, 0); return "synthetic-private-token";
  };
  await f.issueTwoPhase(await f.admit());
  assert.equal(JSON.stringify(f.db.snapshot()).includes("synthetic-private-token"), false);
});

test("4B pending device cannot activate after subscription expires", async () => {
  const f = fixture(); const issued = await f.issueTwoPhase(await f.admit());
  f.db.seed(`users/${f.uid}/subscription/current`, {status: "expired", endDate: new Date(f.now() - 1)});
  await assert.rejects(f.activate(await f.admit(issued), issued.sessionId), denied("subscription-not-authorized"));
  assert.equal(f.db.read(f.devicePath()).security.state, "pending");
});

test("4B pending capacity must still satisfy a reduced purchased device limit", async () => {
  const f = fixture({limit: 2}); const issued = await f.issueTwoPhase(await f.admit());
  f.db.seed(`users/${f.uid}/devices/legacy`, {ownerUid: f.uid});
  f.db.seed(`users/${f.uid}/subscription/current`, {status: "active", endDate: new Date(f.now() + 3600000),
    entitlementSnapshot: {maxDevices: 1}});
  await assert.rejects(f.activate(await f.admit(issued), issued.sessionId), denied("device-limit"));
});

test("4B a lost-response remint failure cannot cancel prior issued credentials", async () => {
  const f = fixture(); const h = await f.admit(); const c = await f.begin(h);
  const issued = await f.service.issueSession(h, f.proof(c));
  f.auth.createCustomToken = async () => {
    throw new Error("synthetic");
  };
  await assert.rejects(f.service.issueSession(h, f.proof(c)), denied("token-mint-failed"));
  assert.equal(f.db.read(f.devicePath()).security.state, "pending");
  await f.activate(await f.admit(issued), issued.sessionId);
});

test("4B remint failure cannot remove an already activated device", async () => {
  const f = fixture(); const h = await f.admit(); const c = await f.begin(h);
  const issued = await f.service.issueSession(h, f.proof(c));
  await f.activate(await f.admit(issued), issued.sessionId);
  f.auth.createCustomToken = async () => {
    throw new Error("synthetic");
  };
  await assert.rejects(f.service.issueSession(h, f.proof(c)), denied("token-mint-failed"));
  assert.equal(f.db.read(f.devicePath()).security.state, "active");
});

test("4B activation during an in-flight failed remint survives late compensation", async () => {
  const f = fixture(); const h = await f.admit(); const c = await f.begin(h);
  const issued = await f.service.issueSession(h, f.proof(c));
  let entered; const started = new Promise((resolve) => {
    entered = resolve;
  });
  let rejectMint; const pendingMint = new Promise((resolve, reject) => {
    rejectMint = reject;
  });
  f.auth.createCustomToken = async () => {
    entered(); return pendingMint;
  };
  const retry = f.service.issueSession(h, f.proof(c)).catch((error) => error);
  await started;
  try {
    await f.activate(await f.admit(issued), issued.sessionId);
  } finally {
    rejectMint(new Error("synthetic-mint-failure"));
  }
  assert.equal((await retry).reason, "token-mint-failed");
  assert.equal(f.db.read(f.devicePath()).security.state, "active");
  await f.service.authorize(await f.admit(issued), "write");
});

test("expired pending session cannot be activated", async () => {
  const f = fixture(); const handle = await f.admit();
  const issued = await f.issueTwoPhase(handle);
  f.advance(2 * 60000 + 1000);
  await assert.rejects(f.activate(await f.admit(issued), issued.sessionId), denied("pending-session-expired"));
});

test("token mint failure triggers automatic rollback: cancels session and deletes pending device", async () => {
  const f = fixture();
  f.auth.createCustomToken = async () => {
    throw new Error("MINT_NETWORK_FAILURE");
  };
  const handle = await f.admit();
  await assert.rejects(f.issueTwoPhase(handle), denied("token-mint-failed"));
  assert.equal(f.db.read(f.devicePath()), undefined);
  // Re-attempting after mint recovery can succeed
  f.auth.createCustomToken = async (targetUid, claims) => `recovered-token-${claims.sunehaSessionId}`;
  const recovered = await f.issueTwoPhase(handle);
  assert.equal(recovered.state, "pending");
  assert.equal(f.db.read(f.devicePath()).security.state, "pending");
});

test("duplicate activateSession is idempotent and does not extend lease", async () => {
  const f = fixture(); const handle = await f.admit();
  const issued = await f.issueTwoPhase(handle);
  const first = await f.activate(await f.admit(issued), issued.sessionId);
  f.advance(1000);
  const second = await f.activate(await f.admit(issued), issued.sessionId);
  assert.equal(first.sessionId, second.sessionId);
  assert.equal(first.expiresAtMs, second.expiresAtMs);
});

test("lost response recovery: retry issueSession for pending session re-returns same session and token", async () => {
  const f = fixture(); const handle = await f.admit();
  const challenge = await f.begin(handle);
  const first = await f.service.issueSession(handle, f.proof(challenge));
  const second = await f.service.issueSession(handle, f.proof(challenge));
  assert.equal(first.sessionId, second.sessionId);
  assert.equal(first.customToken, second.customToken);
  assert.equal(first.expiresAtMs, second.expiresAtMs);
});

test("owner generation change rejects pending session activation", async () => {
  const f = fixture(); const handle = await f.admit();
  const issued = await f.issueTwoPhase(handle);
  f.db.seed(`users/${f.uid}/security_state/current`, {schemaVersion: 1, generation: 1});
  await assert.rejects(f.activate(await f.admit(issued), issued.sessionId), denied("authorization-generation-changed"));
});

test("device tombstone rejects pending session activation", async () => {
  const f = fixture(); const handle = await f.admit();
  const issued = await f.issueTwoPhase(handle);
  const keyHash = publicKey(f.key.encoded).hash;
  f.db.seed(`users/${f.uid}/security_device_revocations/${keyHash}`, {schemaVersion: 1, ownerUid: f.uid, revokedAt: new Date(f.now())});
  await assert.rejects(f.activate(await f.admit(issued), issued.sessionId), denied("installation-revoked"));
});

test("expired owner issuing session receives protected-read-only if owned, renewal-only if unowned", async () => {
  // Unowned expired owner receives renewal-only
  const f1 = fixture({status: "expired"}); const h1 = await f1.admit();
  const issued1 = await f1.issueTwoPhase(h1);
  assert.equal(issued1.scope, "renewal-only");
  assert.equal(issued1.enrolled, false);
  const act1 = await f1.activate(await f1.admit(issued1), issued1.sessionId);
  assert.equal(act1.scope, "renewal-only");

  // Owned expired owner receives protected-read-only
  const f2 = fixture({status: "active"}); const h2 = await f2.admit();
  await f2.issue(h2); // enroll device while active
  f2.advance(1000);
  f2.db.seed(`users/${f2.uid}/subscription/current`, {status: "expired", endDate: new Date(f2.now() - 1000),
    entitlementSnapshot: {schemaVersion: 2, limits: {devices: {unlimited: false, value: 2}}}});
  const issued2 = await f2.issueTwoPhase(h2);
  assert.equal(issued2.scope, "protected-read-only");
  const act2 = await f2.activate(await f2.admit(issued2), issued2.sessionId);
  assert.equal(act2.scope, "protected-read-only");
});

test("billing success without authoritative subscription does not authorize protected access", async () => {
  const f = fixture({status: "inactive"});
  f.db.seed(`users/${f.uid}/billing_events/order_123`, {amount: 999, status: "successful"});
  const handle = await f.admit();
  const issued = await f.issueTwoPhase(handle);
  assert.equal(issued.scope, "renewal-only");
  const activated = await f.activate(await f.admit(issued), issued.sessionId);
  assert.equal(activated.scope, "renewal-only");
  await assert.rejects(f.service.authorize(await f.admit(activated), "read"), denied("renewal-only"));
  await assert.rejects(f.service.authorize(await f.admit(activated), "write"), denied("renewal-only"));
});

