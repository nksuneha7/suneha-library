/* eslint-disable require-jsdoc, max-len */
"use strict";

// INACTIVE: no onCall export, SDK initialization, or index.js import.
// Admin transactions below bypass Rules. Every entry validates a factory-owned
// authentication handle, and every transaction rechecks authoritative owner data.
const {randomBytes} = require("node:crypto");
const {VERSION, ACTIONS, SCOPES, fail, exact, identifier, generation, millis,
  subscriptionState, deviceLimit} = require("./authorization_contract");
const {publicKey, payload, verifyProof} = require("./installation_proof");

function sessionProofRecord(session, projectId, action) {
  if (!["activate-session", "cancel-session"].includes(action)) fail("invalid-action");
  return {projectId, ownerUid: session.ownerUid, action, operationId: session.operationId,
    id: session.id, nonce: session.activationNonce, keyHash: session.keyHash,
    publicKey: session.publicKey, ownerGeneration: session.ownerGeneration,
    deviceGeneration: session.deviceGeneration, targetSessionId: session.id,
    issuedAtMs: millis(session.issuedAt), expiresAtMs: millis(session.pendingExpiresAt)};
}

function createOwnerAuthorization({db, auth, projectId, now = Date.now, tokenSigner}) {
  if (!db || typeof db.runTransaction !== "function" || !auth ||
      typeof auth.verifyIdToken !== "function" || typeof projectId !== "string" ||
      !/^[a-z][a-z0-9-]{4,62}$/.test(projectId)) throw new TypeError("Trusted server dependencies required.");
  if (db.projectId !== projectId || !auth.app || !auth.app.options ||
      auth.app.options.projectId !== projectId) throw new TypeError("Project-bound server dependencies required.");
  const admissions = new WeakMap();
  const CHALLENGE_MS = 60000;
  const LEASE_MS = 15 * 60000;
  const PENDING_MS = 2 * 60000;
  const path = (uid, suffix) => db.doc(`users/${uid}/${suffix}`);

  const mintToken = typeof tokenSigner === "function" ? tokenSigner :
    async (uid, claims) => {
      if (!auth || typeof auth.createCustomToken !== "function") {
        fail("token-signer-unavailable", "failed-precondition");
      }
      return auth.createCustomToken(uid, claims);
    };

  function identity(handle) {
    const decoded = handle && admissions.get(handle);
    if (!decoded || decoded.exp * 1000 <= now()) fail("authentication-required", "unauthenticated");
    return decoded;
  }

  async function authenticate(idToken) {
    if (typeof idToken !== "string" || idToken.length < 1 || idToken.length > 16384) fail("authentication-required", "unauthenticated");
    let decoded;
    try {
      decoded = await auth.verifyIdToken(idToken, true);
    } catch (_) {
      fail("authentication-required", "unauthenticated");
    }
    if (!decoded || typeof decoded.uid !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(decoded.uid) ||
        !Number.isSafeInteger(decoded.exp) || decoded.exp * 1000 <= now()) fail("authentication-required", "unauthenticated");
    const handle = Object.freeze({});
    admissions.set(handle, Object.freeze({uid: decoded.uid, exp: decoded.exp,
      sid: decoded.sunehaSessionId, version: decoded.sunehaAuthorizationVersion}));
    return handle;
  }

  async function authority(tx, uid) {
    const [ownerSnap, subscriptionSnap, stateSnap, adminSnap] = await Promise.all([
      tx.get(db.doc(`users/${uid}`)), tx.get(path(uid, "subscription/current")),
      tx.get(path(uid, "security_state/current")), tx.get(db.doc(`super_admins/${uid}`)),
    ]);
    const owner = ownerSnap.data();
    const status = owner && owner.status === undefined ? "" :
      owner && typeof owner.status === "string" ? owner.status.trim().toLowerCase() : null;
    if (!ownerSnap.exists || !owner || owner.isLibrarySetupComplete !== true ||
        !["", "active", "approved"].includes(status)) {
      fail("owner-not-eligible");
    }
    // Separate Super Admin flow is not replaced by an owner-device lease.
    if (adminSnap.exists) fail("separate-admin-authorization-required");
    const state = stateSnap.exists ? stateSnap.data() : {schemaVersion: VERSION, generation: 0};
    if (state.schemaVersion !== VERSION) fail("invalid-authorization-state");
    return {ownerGeneration: generation(state.generation),
      subscription: subscriptionSnap.exists ? subscriptionSnap.data() : {}};
  }

  function deviceGeneration(device) {
    if (!device) return 0;
    if (!device.security || device.security.schemaVersion !== VERSION) fail("legacy-device-proof-required");
    return generation(device.security.generation);
  }

  function boundDevice(device, uid, keyHash) {
    return device && device.ownerUid === uid && device.security &&
      device.security.schemaVersion === VERSION && device.security.keyHash === keyHash &&
      device.security.state === "active";
  }

  function describe(record) {
    return {challengeId: record.id, operationId: record.operationId,
      payload: payload(record).toString("base64url"), expiresAtMs: record.expiresAtMs};
  }

  function pendingValid(session, state, device, tombstone, at) {
    if (!session || session.schemaVersion !== VERSION || session.phase !== "two-phase" ||
        session.state !== "pending" || !SCOPES.includes(session.scope) ||
        !Number.isFinite(millis(session.pendingExpiresAt)) || millis(session.pendingExpiresAt) <= at ||
        millis(session.pendingExpiresAt) - millis(session.issuedAt) !== PENDING_MS ||
        millis(session.expiresAt) - millis(session.issuedAt) !== LEASE_MS || millis(session.issuedAt) > at) {
      fail("pending-session-expired", "failed-precondition");
    }
    if (session.ownerGeneration !== state.ownerGeneration || tombstone) fail("authorization-generation-changed");
    if (deviceGeneration(device) !== session.deviceGeneration) fail("authorization-generation-changed");
    if (session.scope !== "renewal-only" && (!device || device.ownerUid !== session.ownerUid ||
        device.security.keyHash !== session.keyHash || !["active", "pending"].includes(device.security.state))) fail("device-not-authorized");
    if (device && device.security.state === "pending" &&
        (device.security.pendingSessionId !== session.id || device.security.operationId !== session.operationId)) fail("reservation-not-owned");
  }

  function pendingDescription(session, enrolled = session.enrolled) {
    return {sessionId: session.id, scope: session.scope, expiresAtMs: millis(session.expiresAt),
      enrolled, state: session.state,
      activationPayload: payload(sessionProofRecord(session, projectId, "activate-session")).toString("base64url"),
      cancellationPayload: payload(sessionProofRecord(session, projectId, "cancel-session")).toString("base64url")};
  }

  async function begin(handle, input) {
    const user = identity(handle);
    exact(input, ["operationId", "publicKey", "action"], ["targetSessionId"]);
    identifier(input.operationId);
    if (!ACTIONS.includes(input.action)) fail("invalid-action", "invalid-argument");
    const target = input.action === "revoke-session" ? identifier(input.targetSessionId) : null;
    if (input.action !== "revoke-session" && input.targetSessionId !== undefined) fail("invalid-request", "invalid-argument");
    const key = publicKey(input.publicKey);
    const id = randomBytes(24).toString("hex");
    const nonce = randomBytes(32).toString("hex");
    return db.runTransaction(async (tx) => {
      identity(handle);
      const state = await authority(tx, user.uid);
      const operationRef = path(user.uid, `security_operations/${input.operationId}`);
      const [operationSnap, deviceSnap, tombstoneSnap] = await Promise.all([
        tx.get(operationRef), tx.get(path(user.uid, `devices/key_${key.hash}`)),
        tx.get(path(user.uid, `security_device_revocations/${key.hash}`)),
      ]);
      if (tombstoneSnap.exists) fail("installation-revoked");
      if (operationSnap.exists) {
        const operation = operationSnap.data();
        if (operation.schemaVersion !== VERSION || operation.keyHash !== key.hash ||
            operation.action !== input.action || operation.targetSessionId !== target) fail("operation-conflict");
        const existing = await tx.get(path(user.uid, `security_challenges/${operation.challengeId}`));
        if (!existing.exists) fail("invalid-operation");
        return describe(existing.data());
      }
      const created = now();
      const challenge = {schemaVersion: VERSION, projectId, ownerUid: user.uid,
        id, nonce, operationId: input.operationId, action: input.action,
        publicKey: key.encoded, keyHash: key.hash, targetSessionId: target,
        ownerGeneration: state.ownerGeneration,
        deviceGeneration: deviceGeneration(deviceSnap.exists ? deviceSnap.data() : null),
        issuedAtMs: created, expiresAtMs: created + CHALLENGE_MS, state: "pending"};
      tx.set(path(user.uid, `security_challenges/${id}`), challenge);
      tx.set(operationRef, {schemaVersion: VERSION, challengeId: id, keyHash: key.hash,
        action: input.action, targetSessionId: target, state: "pending"});
      return describe(challenge);
    });
  }

  function sessionValid(session, uid, state, device, tombstone, at) {
    if (!session || session.schemaVersion !== VERSION || session.ownerUid !== uid ||
        session.state !== "active" || !SCOPES.includes(session.scope) ||
        session.ownerGeneration !== state.ownerGeneration || millis(session.expiresAt) <= at ||
        !Number.isFinite(millis(session.expiresAt)) || tombstone) fail("session-not-authorized");
    if (!Number.isFinite(millis(session.issuedAt)) || millis(session.issuedAt) > at ||
        millis(session.expiresAt) - millis(session.issuedAt) !== LEASE_MS) fail("session-not-authorized");
    if (session.scope !== "renewal-only" && (!boundDevice(device, uid, session.keyHash) ||
        deviceGeneration(device) !== session.deviceGeneration)) fail("device-not-authorized");
    if (session.scope !== "renewal-only" && subscriptionState(state.subscription, at) === "inactive") {
      fail("subscription-not-authorized");
    }
  }

  async function complete(handle, input) {
    const user = identity(handle);
    exact(input, ["challengeId", "signature"]);
    identifier(input.challengeId);
    // Randomness generated once, outside the retriable Firestore callback.
    const sid = randomBytes(24).toString("hex");
    return db.runTransaction(async (tx) => {
      identity(handle);
      const state = await authority(tx, user.uid);
      const challengeRef = path(user.uid, `security_challenges/${input.challengeId}`);
      const challengeSnap = await tx.get(challengeRef);
      if (!challengeSnap.exists) fail("challenge-not-found");
      const challenge = challengeSnap.data();
      if (challenge.schemaVersion !== VERSION || challenge.projectId !== projectId ||
          challenge.ownerUid !== user.uid || challenge.id !== input.challengeId || !ACTIONS.includes(challenge.action)) fail("invalid-challenge");
      verifyProof(challenge, input.signature);
      const operationRef = path(user.uid, `security_operations/${challenge.operationId}`);
      const deviceRef = path(user.uid, `devices/key_${challenge.keyHash}`);
      const tombstoneRef = path(user.uid, `security_device_revocations/${challenge.keyHash}`);
      const [operationSnap, deviceSnap, tombstoneSnap] = await Promise.all([
        tx.get(operationRef), tx.get(deviceRef), tx.get(tombstoneRef),
      ]);
      const operation = operationSnap.data();
      const device = deviceSnap.exists ? deviceSnap.data() : null;
      if (!operation || operation.schemaVersion !== VERSION || operation.challengeId !== challenge.id ||
          operation.keyHash !== challenge.keyHash || operation.action !== challenge.action ||
          operation.targetSessionId !== challenge.targetSessionId) fail("invalid-operation");
      if (operation.state === "completed" && challenge.state === "consumed") {
        if (challenge.action !== "issue-session") return {revoked: true};
        const existing = await tx.get(path(user.uid, `security_sessions/${operation.sessionId}`));
        sessionValid(existing.data(), user.uid, state, device, tombstoneSnap.exists, now());
        return {sessionId: operation.sessionId, scope: existing.data().scope,
          expiresAtMs: millis(existing.data().expiresAt), enrolled: false};
      }
      const at = now();
      if (operation.state !== "pending" || challenge.state !== "pending" ||
          !Number.isSafeInteger(challenge.expiresAtMs) || challenge.expiresAtMs <= at ||
          challenge.issuedAtMs > at || challenge.expiresAtMs - challenge.issuedAtMs !== CHALLENGE_MS) fail("challenge-expired-or-consumed");
      if (challenge.ownerGeneration !== state.ownerGeneration || tombstoneSnap.exists ||
          challenge.deviceGeneration !== deviceGeneration(device)) fail("authorization-generation-changed");
      const owned = boundDevice(device, user.uid, challenge.keyHash);
      const lockRef = path(user.uid, "internal/device_registration_lock");
      let result;
      if (challenge.action === "issue-session") {
        const status = subscriptionState(state.subscription, at);
        const limit = status === "active" ? deviceLimit(state.subscription) : null;
        let scope = "renewal-only";
        let enrolled = false;
        if (status === "active" || (status === "expired" && owned)) {
          scope = status === "active" ? "protected-write" : "protected-read-only";
        }
        if (status === "active" && !owned) {
          // Never attach a key to a pre-existing unproven legacy slot.
          if (deviceSnap.exists) fail("legacy-device-proof-required");
          const [lockSnap, devices] = await Promise.all([
            tx.get(lockRef), tx.get(db.collection(`users/${user.uid}/devices`)),
          ]);
          if (devices.size >= limit) fail("device-limit", "resource-exhausted");
          const version = lockSnap.exists ? generation(lockSnap.data().version) : 0;
          tx.set(lockRef, {version: version + 1, ownerUid: user.uid, updatedAt: new Date(at)}, {merge: true});
          tx.set(deviceRef, {id: `key_${challenge.keyHash}`, ownerUid: user.uid,
            createdAt: new Date(at), lastSeenAt: new Date(at),
            security: {schemaVersion: VERSION, state: "active", generation: 0,
              keyHash: challenge.keyHash, publicKey: challenge.publicKey}});
          enrolled = true;
        }
        const session = {schemaVersion: VERSION, ownerUid: user.uid, id: sid,
          keyHash: challenge.keyHash, deviceId: `key_${challenge.keyHash}`,
          ownerGeneration: state.ownerGeneration, deviceGeneration: challenge.deviceGeneration,
          scope, state: "active", issuedAt: new Date(at), expiresAt: new Date(at + LEASE_MS)};
        tx.set(path(user.uid, `security_sessions/${sid}`), session);
        result = {sessionId: sid, scope, expiresAtMs: at + LEASE_MS, enrolled};
      } else if (challenge.action === "revoke-session") {
        const targetRef = path(user.uid, `security_sessions/${challenge.targetSessionId}`);
        const target = await tx.get(targetRef);
        if (!target.exists || target.data().ownerUid !== user.uid || target.data().keyHash !== challenge.keyHash) fail("session-not-owned");
        tx.set(targetRef, {state: "revoked", revokedAt: new Date(at)}, {merge: true});
        result = {revoked: true};
      } else {
        if (!owned) fail("device-not-authorized");
        if (challenge.action === "revoke-device") {
          const lock = await tx.get(lockRef);
          const version = lock.exists ? generation(lock.data().version) : 0;
          tx.set(lockRef, {version: version + 1, ownerUid: user.uid, updatedAt: new Date(at)}, {merge: true});
          tx.delete(deviceRef);
          tx.set(tombstoneRef, {schemaVersion: VERSION, generation: challenge.deviceGeneration + 1,
            ownerUid: user.uid, revokedAt: new Date(at)});
        } else {
          tx.set(path(user.uid, "security_state/current"), {schemaVersion: VERSION,
            generation: state.ownerGeneration + 1, updatedAt: new Date(at)});
        }
        result = {revoked: true};
      }
      tx.set(challengeRef, {state: "consumed", consumedAt: new Date(at)}, {merge: true});
      tx.set(operationRef, {state: "completed", ...(result.sessionId ? {sessionId: result.sessionId} : {})}, {merge: true});
      return result;
    });
  }

  async function issuePendingSession(handle, input) {
    const user = identity(handle);
    exact(input, ["challengeId", "signature"]);
    identifier(input.challengeId);
    const sid = randomBytes(24).toString("hex");
    const activationNonce = randomBytes(32).toString("hex");
    return db.runTransaction(async (tx) => {
      identity(handle);
      const state = await authority(tx, user.uid);
      const challengeRef = path(user.uid, `security_challenges/${input.challengeId}`);
      const challengeSnap = await tx.get(challengeRef);
      if (!challengeSnap.exists) fail("challenge-not-found");
      const challenge = challengeSnap.data();
      if (challenge.schemaVersion !== VERSION || challenge.projectId !== projectId ||
          challenge.ownerUid !== user.uid || challenge.id !== input.challengeId ||
          challenge.action !== "issue-session") fail("invalid-challenge");
      verifyProof(challenge, input.signature);
      const operationRef = path(user.uid, `security_operations/${challenge.operationId}`);
      const deviceRef = path(user.uid, `devices/key_${challenge.keyHash}`);
      const tombstoneRef = path(user.uid, `security_device_revocations/${challenge.keyHash}`);
      const [operationSnap, deviceSnap, tombstoneSnap] = await Promise.all([
        tx.get(operationRef), tx.get(deviceRef), tx.get(tombstoneRef),
      ]);
      const operation = operationSnap.data();
      const device = deviceSnap.exists ? deviceSnap.data() : null;
      if (!operation || operation.schemaVersion !== VERSION || operation.challengeId !== challenge.id ||
          operation.keyHash !== challenge.keyHash || operation.action !== challenge.action) fail("invalid-operation");

      const at = now();
      if (operation.state === "completed" && challenge.state === "consumed" && operation.sessionId) {
        const existing = await tx.get(path(user.uid, `security_sessions/${operation.sessionId}`));
        const existingData = existing.data();
        if (existingData && existingData.state === "active") {
          sessionValid(existingData, user.uid, state, device, tombstoneSnap.exists, at);
          return pendingDescription(existingData, false);
        }
      }
      if (operation.state === "pending" && challenge.state === "consumed" && operation.sessionId) {
        const existing = await tx.get(path(user.uid, `security_sessions/${operation.sessionId}`));
        const existingData = existing.data();
        if (existingData && existingData.state === "pending" && millis(existingData.pendingExpiresAt) > at) {
          pendingValid(existingData, state, device, tombstoneSnap.exists, at);
          return pendingDescription(existingData);
        }
      }

      if (operation.state !== "pending" || challenge.state !== "pending" ||
          !Number.isSafeInteger(challenge.expiresAtMs) || challenge.expiresAtMs <= at ||
          challenge.issuedAtMs > at || challenge.expiresAtMs - challenge.issuedAtMs !== CHALLENGE_MS) {
        fail("challenge-expired-or-consumed");
      }
      if (challenge.ownerGeneration !== state.ownerGeneration || tombstoneSnap.exists ||
          challenge.deviceGeneration !== deviceGeneration(device)) {
        fail("authorization-generation-changed");
      }
      const owned = boundDevice(device, user.uid, challenge.keyHash);
      const lockRef = path(user.uid, "internal/device_registration_lock");
      const status = subscriptionState(state.subscription, at);
      const limit = status === "active" ? deviceLimit(state.subscription) : null;
      let scope = "renewal-only";
      let enrolled = false;
      if (status === "active" || (status === "expired" && owned)) {
        scope = status === "active" ? "protected-write" : "protected-read-only";
      }
      if (status === "active" && !owned) {
        if (deviceSnap.exists) fail("legacy-device-proof-required");
        const [lockSnap, devices] = await Promise.all([
          tx.get(lockRef), tx.get(db.collection(`users/${user.uid}/devices`)),
        ]);
        if (devices.size >= limit) fail("device-limit", "resource-exhausted");
        const version = lockSnap.exists ? generation(lockSnap.data().version) : 0;
        tx.set(lockRef, {version: version + 1, ownerUid: user.uid, updatedAt: new Date(at)}, {merge: true});
        tx.set(deviceRef, {id: `key_${challenge.keyHash}`, ownerUid: user.uid,
          createdAt: new Date(at), lastSeenAt: new Date(at),
          security: {schemaVersion: VERSION, state: "pending", generation: 0,
            keyHash: challenge.keyHash, publicKey: challenge.publicKey,
            pendingSessionId: sid, operationId: challenge.operationId}});
        enrolled = true;
      }
      const session = {schemaVersion: VERSION, ownerUid: user.uid, id: sid,
        phase: "two-phase", publicKey: challenge.publicKey, activationNonce, enrolled, tokenReady: false,
        operationId: challenge.operationId,
        keyHash: challenge.keyHash, deviceId: `key_${challenge.keyHash}`,
        ownerGeneration: state.ownerGeneration, deviceGeneration: challenge.deviceGeneration,
        scope, state: "pending", issuedAt: new Date(at), expiresAt: new Date(at + LEASE_MS),
        pendingExpiresAt: new Date(at + PENDING_MS)};
      tx.set(path(user.uid, `security_sessions/${sid}`), session);
      tx.set(challengeRef, {state: "consumed", consumedAt: new Date(at)}, {merge: true});
      tx.set(operationRef, {state: "pending", sessionId: sid, enrolled, pendingExpiresAt: new Date(at + PENDING_MS)}, {merge: true});
      return pendingDescription(session);
    });
  }

  async function cancelPending(handle, input, mintAttempt) {
    const user = identity(handle);
    exact(input, ["sessionId"], mintAttempt ? ["reason"] : ["reason", "signature"]);
    identifier(input.sessionId);
    return db.runTransaction(async (tx) => {
      identity(handle);
      const sessionRef = path(user.uid, `security_sessions/${input.sessionId}`);
      const sessionSnap = await tx.get(sessionRef);
      if (!sessionSnap.exists) return {cancelled: true};
      const session = sessionSnap.data();
      if (session.ownerUid !== user.uid) fail("session-not-owned");
      if (!mintAttempt) verifyProof(sessionProofRecord(session, projectId, "cancel-session"), input.signature);
      if (session.state !== "pending") return {cancelled: false, state: session.state};
      if (mintAttempt && session.mintAttempt !== mintAttempt) return {cancelled: false};
      const deviceRef = path(user.uid, `devices/key_${session.keyHash}`);
      const operationRef = path(user.uid, `security_operations/${session.operationId}`);
      const lockRef = path(user.uid, "internal/device_registration_lock");
      const [deviceSnap, operationSnap, lockSnap] = await Promise.all([tx.get(deviceRef), tx.get(operationRef), tx.get(lockRef)]);
      const at = now();
      if (mintAttempt && session.tokenReady === true) {
        tx.set(sessionRef, {mintState: "ready", mintAttempt: null}, {merge: true});
        return {cancelled: false};
      }
      tx.set(sessionRef, {state: "revoked", cancelledAt: new Date(at),
        reason: mintAttempt ? "token-mint-failed" : "owner-cancelled"}, {merge: true});
      const device = deviceSnap.data();
      if (session.enrolled === true && device && device.ownerUid === user.uid && device.security &&
          device.security.state === "pending" && device.security.keyHash === session.keyHash &&
          device.security.generation === session.deviceGeneration &&
          device.security.pendingSessionId === session.id && device.security.operationId === session.operationId) {
        tx.delete(deviceRef);
        const version = lockSnap.exists ? generation(lockSnap.data().version) : 0;
        tx.set(lockRef, {ownerUid: user.uid, version: version + 1, updatedAt: new Date(at)}, {merge: true});
      }
      if (operationSnap.exists && operationSnap.data().sessionId === session.id && operationSnap.data().state === "pending") {
        tx.set(operationRef, {
          state: "failed", failureReason: mintAttempt ? "token-mint-failed" : "owner-cancelled",
        }, {merge: true});
      }
      return {cancelled: true};
    });
  }

  async function cancelPendingSession(handle, input) {
    return cancelPending(handle, input, null);
  }

  async function issueSession(handle, input) {
    const user = identity(handle);
    const prepared = await issuePendingSession(handle, input);
    const attempt = randomBytes(24).toString("hex");
    const sessionRef = path(user.uid, `security_sessions/${prepared.sessionId}`);
    await db.runTransaction(async (tx) => {
      identity(handle);
      const state = await authority(tx, user.uid);
      const snap = await tx.get(sessionRef); const session = snap.data();
      if (!session || session.ownerUid !== user.uid || session.phase !== "two-phase") fail("session-not-owned");
      const [device, tombstone] = await Promise.all([tx.get(path(user.uid, `devices/key_${session.keyHash}`)),
        tx.get(path(user.uid, `security_device_revocations/${session.keyHash}`))]);
      if (session.state === "active") {
        sessionValid(session, user.uid, state, device.data(), tombstone.exists, now()); return;
      }
      pendingValid(session, state, device.data(), tombstone.exists, now());
      if (session.mintState === "in-progress") fail("token-mint-in-progress");
      tx.set(sessionRef, {mintState: "in-progress", mintAttempt: attempt}, {merge: true});
    });
    let customToken;
    try {
      customToken = await mintToken(user.uid, {
        sunehaSessionId: prepared.sessionId,
        sunehaAuthorizationVersion: VERSION,
        sunehaScope: prepared.scope,
      });
      if (typeof customToken !== "string" || customToken.length === 0 || customToken.length > 16384) fail("invalid-minted-token");
      await db.runTransaction(async (tx) => {
        identity(handle);
        const state = await authority(tx, user.uid);
        const session = (await tx.get(sessionRef)).data();
        if (!session) fail("session-not-authorized");
        const [device, tombstone] = await Promise.all([tx.get(path(user.uid, `devices/key_${session.keyHash}`)),
          tx.get(path(user.uid, `security_device_revocations/${session.keyHash}`))]);
        if (session.state === "active") {
          sessionValid(session, user.uid, state, device.data(), tombstone.exists, now()); return;
        }
        pendingValid(session, state, device.data(), tombstone.exists, now());
        if (session.mintAttempt !== attempt) fail("mint-fence-changed");
        tx.set(sessionRef, {mintState: "ready", mintAttempt: null, tokenReady: true}, {merge: true});
      });
    } catch (err) {
      try {
        await cancelPending(handle, {sessionId: prepared.sessionId}, attempt);
      } catch (_) {
        // Compensation may be unavailable; the pending lease still denies access.
      }
      fail("token-mint-failed");
    }
    return {...prepared, customToken};
  }

  async function activateSession(handle, input) {
    const user = identity(handle);
    exact(input, ["sessionId", "signature"]);
    identifier(input.sessionId);
    if (user.version !== VERSION || user.sid !== input.sessionId) {
      fail("session-not-owned");
    }
    return db.runTransaction(async (tx) => {
      identity(handle);
      const state = await authority(tx, user.uid);
      const sessionRef = path(user.uid, `security_sessions/${input.sessionId}`);
      const sessionSnap = await tx.get(sessionRef);
      if (!sessionSnap.exists) fail("session-not-found");
      const session = sessionSnap.data();
      if (!session || session.schemaVersion !== VERSION || session.ownerUid !== user.uid) {
        fail("session-not-owned");
      }
      if (session.phase !== "two-phase" || session.id !== input.sessionId) fail("session-not-owned");
      verifyProof(sessionProofRecord(session, projectId, "activate-session"), input.signature);
      const at = now();
      if (session.state === "active") {
        const deviceSnap = await tx.get(path(user.uid, `devices/key_${session.keyHash}`));
        const tombstoneSnap = await tx.get(path(user.uid, `security_device_revocations/${session.keyHash}`));
        sessionValid(session, user.uid, state, deviceSnap.data(), tombstoneSnap.exists, at);
        return {sessionId: session.id, scope: session.scope,
          expiresAtMs: millis(session.expiresAt), state: "active"};
      }
      if (session.state !== "pending") fail("session-not-authorized");

      const [deviceSnap, tombstoneSnap] = await Promise.all([
        tx.get(path(user.uid, `devices/key_${session.keyHash}`)),
        tx.get(path(user.uid, `security_device_revocations/${session.keyHash}`)),
      ]);
      if (tombstoneSnap.exists) fail("installation-revoked");
      const device = deviceSnap.exists ? deviceSnap.data() : null;
      pendingValid(session, state, device, false, at);
      if (session.tokenReady !== true) fail("token-not-issued");
      const operationRef = path(user.uid, `security_operations/${session.operationId}`);
      const operation = (await tx.get(operationRef)).data();
      if (!operation || operation.state !== "pending" || operation.sessionId !== session.id ||
          operation.keyHash !== session.keyHash) fail("reservation-not-owned");
      const status = subscriptionState(state.subscription, at);
      if (session.scope !== "renewal-only") {
        if (status === "inactive" || (session.enrolled && status !== "active")) fail("subscription-not-authorized");
        const limit = status === "active" ? deviceLimit(state.subscription) : null;
        if (session.enrolled) {
          const devices = await tx.get(db.collection(`users/${user.uid}/devices`));
          if (devices.size > limit) fail("device-limit", "resource-exhausted");
        }
      }
      if (session.scope !== "renewal-only") {
        if (!device) fail("device-not-authorized");
        if (deviceGeneration(device) !== session.deviceGeneration) fail("authorization-generation-changed");

        if (device.security && device.security.state === "pending") {
          tx.set(path(user.uid, `devices/key_${session.keyHash}`), {
            lastSeenAt: new Date(at),
            security: {...device.security, state: "active"},
          }, {merge: true});
        } else if (!boundDevice(device, user.uid, session.keyHash)) {
          fail("device-not-authorized");
        }
      }

      const updated = {
        state: "active",
        activatedAt: new Date(at),
      };
      tx.set(sessionRef, updated, {merge: true});
      if (session.operationId) {
        tx.set(operationRef, {
          state: "completed",
        }, {merge: true});
      }
      return {
        sessionId: session.id,
        scope: session.scope,
        expiresAtMs: millis(session.expiresAt),
        state: "active",
      };
    });
  }

  async function checkAuthorization(tx, handle, capability) {
    const user = identity(handle);
    if (!["renewal", "read", "write"].includes(capability)) fail("invalid-capability", "invalid-argument");
    if (user.version !== VERSION) fail("session-claims-required");
    identifier(user.sid);
    const state = await authority(tx, user.uid);
    const sessionSnap = await tx.get(path(user.uid, `security_sessions/${user.sid}`));
    const session = sessionSnap.data();
    if (!session || session.id !== user.sid || !/^[a-f0-9]{64}$/.test(session.keyHash)) fail("session-not-authorized");
    const [deviceSnap, tombstone] = await Promise.all([
      tx.get(path(user.uid, `devices/key_${session.keyHash}`)),
      tx.get(path(user.uid, `security_device_revocations/${session.keyHash}`)),
    ]);
    const at = now();
    sessionValid(session, user.uid, state, deviceSnap.data(), tombstone.exists, at);
    if (session.scope !== "renewal-only" && subscriptionState(state.subscription, at) === "active") {
      deviceLimit(state.subscription);
    }
    if (capability !== "renewal" && session.scope === "renewal-only") fail("renewal-only");
    if (capability === "write" && (session.scope !== "protected-write" ||
          subscriptionState(state.subscription, at) !== "active")) fail("read-only");
    const effectiveScope = session.scope === "protected-write" &&
      subscriptionState(state.subscription, at) !== "active" ? "protected-read-only" : session.scope;
    return Object.freeze({ownerUid: user.uid, sessionId: user.sid, scope: effectiveScope,
      expiresAtMs: millis(session.expiresAt),
      ownerGeneration: state.ownerGeneration, deviceGeneration: session.deviceGeneration});
  }

  async function authorize(handle, capability) {
    return db.runTransaction((tx) => checkAuthorization(tx, handle, capability));
  }

  async function runAuthorized(handle, capability, serverOperation) {
    if (typeof serverOperation !== "function") throw new TypeError("Trusted server operation required.");
    return db.runTransaction(async (tx) => {
      const authorization = await checkAuthorization(tx, handle, capability);
      // Server-owned callback only: all reads before writes, no external I/O.
      return serverOperation(tx, authorization);
    });
  }

  return Object.freeze({
    authenticate, begin, complete,
    issuePendingSession, cancelPendingSession, issueSession, activateSession,
    authorize, runAuthorized,
  });
}

module.exports = {createOwnerAuthorization, sessionProofRecord};
