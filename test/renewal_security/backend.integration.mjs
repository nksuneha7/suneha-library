import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {generateKeyPairSync, sign, randomBytes} from 'node:crypto';
import {PROJECT, HOSTS} from './isolation.mjs';
import {ALL_BACKEND_CASES, backendEnvironment, expectAuthorizationFailure as deny, safeCategory} from './backend-support.mjs';

// No SDK initialization, credentials or emulator request occurs at import time.
export async function runBackendIntegration(report) {
  const clean = backendEnvironment(process.env);
  // SDKs must see ONLY the already checked demo/local environment.
  if (!clean.FIREBASE_CONFIG) delete process.env.FIREBASE_CONFIG;
  const tools = createRequire('/opt/backend-tools/package.json');
  const {initializeApp, deleteApp} = tools('firebase-admin/app');
  const {getAuth} = tools('firebase-admin/auth');
  const {getFirestore} = tools('firebase-admin/firestore');
  const require = createRequire(import.meta.url);
  // The ACTUAL main-app modules, not a copied/reimplemented test service.
  const {createOwnerAuthorization} = require('../../functions/security/owner_authorization.js');
  const {publicKey} = require('../../functions/security/installation_proof.js');
  const apps = [initializeApp({projectId: PROJECT}, 'm3-server-a'),
    initializeApp({projectId: PROJECT}, 'm3-server-b')];
  const clients = apps.map((app) => ({db: getFirestore(app), auth: getAuth(app)}));
  let fixtureIndex = 0;
  const key = () => {
    const pair = generateKeyPairSync('ec', {namedCurve: 'prime256v1'});
    return {...pair, encoded: pair.publicKey.export({format: 'der', type: 'spki'}).toString('base64url')};
  };
  async function authRest(operation, body) {
    backendEnvironment(process.env);
    const response = await fetch(`http://${HOSTS.FIREBASE_AUTH_EMULATOR_HOST}/identitytoolkit.googleapis.com/v1/accounts:${operation}?key=synthetic`, {
      method: 'POST', redirect: 'error', headers: {'Content-Type': 'application/json'},
      body: JSON.stringify(body), signal: AbortSignal.timeout(10000),
    });
    if (!response.ok) throw Error('AUTH_EMULATOR_REQUEST_FAILED');
    return response.json(); // Kept private; never print responses/tokens.
  }
  async function fixture({status = 'active', limit = 2} = {}) {
    const uid = `m3_owner_${++fixtureIndex}_${randomBytes(5).toString('hex')}`;
    const email = `${uid}@example.test`;
    const password = 'Synthetic-test-only-123!';
    const {db, auth} = clients[0];
    let clock = Date.now();
    // Fixture-only Admin setup. Operation assertions use the real guarded module.
    await auth.createUser({uid, email, password});
    await db.doc(`users/${uid}`).set({status: 'active', isLibrarySetupComplete: true});
    await db.doc(`users/${uid}/subscription/current`).set({status,
      endDate: new Date(clock + (status === 'expired' ? -1000 : 3600000)),
      entitlementSnapshot: {limits: {devices: {unlimited: false, value: limit}}}});
    const login = await authRest('signInWithPassword', {email, password, returnSecureToken: true});
    assert.equal(login.localId, uid);
    let mintHook;
    const services = clients.map((client) => createOwnerAuthorization({...client, projectId: PROJECT, now: () => clock,
      tokenSigner: async (ownerUid, claims) => {
        backendEnvironment(process.env);
        const mint = () => client.auth.createCustomToken(ownerUid, claims);
        return mintHook ? mintHook(mint) : mint();
      }}));
    const handles = await Promise.all(services.map((service) => service.authenticate(login.idToken)));
    const f = {uid, db, auth, services, handles, key: key(), token: login.idToken,
      advance: (delta) => { clock += delta; }, now: () => clock};
    f.setMintHook = (hook) => { mintHook = hook; };
    f.devicePath = (pair = f.key) => `users/${uid}/devices/key_${publicKey(pair.encoded).hash}`;
    f.begin = (pair = f.key, action = 'issue-session', target, server = 0, operationId = randomBytes(16).toString('hex')) =>
      services[server].begin(handles[server], {operationId, publicKey: pair.encoded, action,
        ...(target ? {targetSessionId: target} : {})});
    f.proof = (challenge, pair = f.key) => ({challengeId: challenge.challengeId,
      signature: sign('sha256', Buffer.from(challenge.payload, 'base64url'), pair.privateKey).toString('base64url')});
    f.complete = (challenge, pair = f.key, server = 0) => services[server].complete(handles[server], f.proof(challenge, pair));
    f.issue = async (pair = f.key) => f.complete(await f.begin(pair), pair);
    f.claimToken = async (session) => {
      backendEnvironment(process.env);
      const decoded = await auth.verifyIdToken(f.token, true);
      assert.equal(decoded.uid, uid);
      const seconds = Math.floor(Date.now() / 1000);
      const encode = (value) => Buffer.from(JSON.stringify(value)).toString('base64url');
      const issuer = `synthetic@${PROJECT}.iam.gserviceaccount.com`;
      // EMULATOR-ONLY UNSIGNED custom token. No production signing claim.
      const custom = `${encode({alg: 'none', typ: 'JWT'})}.${encode({iss: issuer, sub: issuer,
        aud: 'https://identitytoolkit.googleapis.com/google.identity.identitytoolkit.v1.IdentityToolkit',
        iat: seconds, exp: seconds + 3600, uid: decoded.uid,
        claims: {sunehaSessionId: session.sessionId, sunehaAuthorizationVersion: 1}})}.`;
      const result = await authRest('signInWithCustomToken', {token: custom, returnSecureToken: true});
      const checked = await auth.verifyIdToken(result.idToken, true);
      assert.equal(checked.uid, uid);
      assert.equal(checked.sunehaSessionId, session.sessionId);
      return result;
    };
    f.admit = async (session) => services[0].authenticate((await f.claimToken(session)).idToken);
    f.pending = async (pair = f.key) => services[0].issueSession(handles[0], f.proof(await f.begin(pair), pair));
    f.exchange = async (issued, server = 0) => {
      const response = await authRest('signInWithCustomToken', {token: issued.customToken, returnSecureToken: true});
      const checked = await auth.verifyIdToken(response.idToken, true);
      assert.equal(checked.uid, uid); assert.equal(checked.sunehaSessionId, issued.sessionId);
      return {handle: await services[server].authenticate(response.idToken), response};
    };
    f.sessionInput = (issued, action = 'activationPayload', pair = f.key) => ({sessionId: issued.sessionId,
      signature: sign('sha256', Buffer.from(issued[action], 'base64url'), pair.privateKey).toString('base64url')});
    f.activate = async (issued, pair = f.key, server = 0) => services[server].activateSession(
      (await f.exchange(issued, server)).handle, f.sessionInput(issued, 'activationPayload', pair));
    f.cancel = (issued) => services[0].cancelPendingSession(handles[0], f.sessionInput(issued, 'cancellationPayload'));
    f.renew = () => db.doc(`users/${uid}/subscription/current`).set({status: 'active',
      endDate: new Date(clock + 3600000), entitlementSnapshot: {maxDevices: limit}});
    return f;
  }
  const cases = new Map();
  const add = (id, operation) => { assert(!cases.has(id)); cases.set(id, operation); };
  add('M3-password-identity', async () => {
    const f = await fixture(); assert.equal((await f.auth.verifyIdToken(f.token, true)).uid, f.uid);
  });
  add('M3-invalid-auth', async () => {
    const f = await fixture(); await deny(() => f.services[0].authenticate('not-a-token'), 'authentication-required', 'unauthenticated');
  });
  add('M3-forged-handle', async () => {
    const f = await fixture(); await deny(() => f.services[0].begin({uid: f.uid}, {}), 'authentication-required', 'unauthenticated');
  });
  for (const [id, status] of [['M3-active-enrollment', 'active'], ['M3-trial-enrollment', 'trial']]) {
    add(id, async () => {
      const f = await fixture({status}); const session = await f.issue();
      assert.equal(session.scope, 'protected-write'); assert.equal(session.enrolled, true);
      assert.equal((await f.db.doc(f.devicePath()).get()).data().security.state, 'active');
    });
  }
  add('M3-begin-idempotency', async () => {
    const f = await fixture(); const op = randomBytes(16).toString('hex');
    assert.deepEqual(await f.begin(f.key, 'issue-session', null, 0, op), await f.begin(f.key, 'issue-session', null, 1, op));
  });
  add('M3-concurrent-nonce', async () => {
    const f = await fixture(); const c = await f.begin();
    const [a, b] = await Promise.all([f.complete(c), f.complete(c, f.key, 1)]);
    assert.equal(a.sessionId, b.sessionId);
    assert.equal((await f.db.collection(`users/${f.uid}/security_sessions`).get()).size, 1);
    assert.equal((await f.db.doc(`users/${f.uid}/security_challenges/${c.challengeId}`).get()).data().state, 'consumed');
  });
  add('M3-lost-response-retry', async () => {
    const f = await fixture(); const c = await f.begin(); const first = await f.complete(c);
    const before = (await f.db.doc(f.devicePath()).get()).data(); f.advance(61000);
    const retry = await f.complete(c, f.key, 1);
    assert.equal(retry.sessionId, first.sessionId); assert.equal(retry.expiresAtMs, first.expiresAtMs);
    assert.equal(retry.enrolled, false); assert.deepEqual((await f.db.doc(f.devicePath()).get()).data(), before);
  });
  add('M3-concurrent-last-slot', async () => {
    const f = await fixture({limit: 1}); const second = key();
    const [a, b] = await Promise.all([f.begin(), f.begin(second, 'issue-session', null, 1)]);
    const results = await Promise.allSettled([f.complete(a), f.complete(b, second, 1)]);
    assert.equal(results.filter((r) => r.status === 'fulfilled').length, 1);
    const error = results.find((r) => r.status === 'rejected').reason;
    await deny(() => Promise.reject(error), 'device-limit', 'resource-exhausted');
    assert.equal((await f.db.collection(`users/${f.uid}/devices`).get()).size, 1);
  });
  add('M3-legacy-full', async () => {
    const f = await fixture({limit: 1}); const legacy = f.db.doc(`users/${f.uid}/devices/legacy`);
    await legacy.set({ownerUid: f.uid, synthetic: true}); const c = await f.begin();
    await deny(() => f.complete(c), 'device-limit', 'resource-exhausted');
    assert.deepEqual((await legacy.get()).data(), {ownerUid: f.uid, synthetic: true});
    assert.equal((await f.db.doc(f.devicePath()).get()).exists, false);
  });
  add('M3-legacy-preserved', async () => {
    const f = await fixture(); const ref = f.db.doc(`users/${f.uid}/devices/legacy`);
    await ref.set({ownerUid: f.uid, synthetic: true}); await f.issue();
    assert.deepEqual((await ref.get()).data(), {ownerUid: f.uid, synthetic: true});
    assert.equal((await f.db.collection(`users/${f.uid}/devices`).get()).size, 2);
  });
  add('M3-wrong-key', async () => {
    const f = await fixture(); const c = await f.begin();
    await deny(() => f.complete(c, key()), 'invalid-installation-proof');
    assert.equal((await f.db.doc(f.devicePath()).get()).exists, false);
  });
  add('M3-cross-owner', async () => {
    const a = await fixture(); const b = await fixture(); const c = await a.begin();
    await deny(() => b.services[0].complete(b.handles[0], a.proof(c)), 'challenge-not-found');
    const session = await a.issue();
    const token = await b.claimToken(session); // Same SID under a DIFFERENT actual emulator UID.
    const otherHandle = await b.services[0].authenticate(token.idToken);
    await deny(() => b.services[0].authorize(otherHandle, 'read'), 'session-not-authorized');
  });
  add('M3-challenge-expiry', async () => {
    const f = await fixture(); const c = await f.begin(); f.advance(60000);
    await deny(() => f.complete(c), 'challenge-expired-or-consumed');
    assert.equal((await f.db.doc(f.devicePath()).get()).exists, false);
  });
  add('M3-abandoned-proof', async () => {
    const f = await fixture({limit: 1}); const abandoned = await f.begin(); const second = key(); await f.issue(second);
    const before = (await f.db.doc(f.devicePath(second)).get()).data(); f.advance(60000);
    await deny(() => f.complete(abandoned), 'challenge-expired-or-consumed');
    assert.deepEqual((await f.db.doc(f.devicePath(second)).get()).data(), before);
    assert.equal((await f.db.doc(`users/${f.uid}/security_challenges/${abandoned.challengeId}`).get()).exists, true);
    // Retention is observed, not reported as implemented durable cleanup.
  });
  add('M3-owner-generation', async () => {
    const f = await fixture(); const session = await f.issue(); const h = await f.admit(session); const stale = await f.begin();
    await f.complete(await f.begin(f.key, 'revoke-owner-sessions'));
    await deny(() => f.services[0].authorize(h, 'read'), 'session-not-authorized');
    await deny(() => f.complete(stale), 'authorization-generation-changed');
  });
  add('M3-device-generation', async () => {
    const f = await fixture(); const session = await f.issue(); const h = await f.admit(session);
    // Fixture mutation simulates a trusted device generation change, not a client grant.
    await f.db.doc(f.devicePath()).update({'security.generation': 1});
    await deny(() => f.services[0].authorize(h, 'read'), 'device-not-authorized');
  });
  add('M3-session-revocation', async () => {
    const f = await fixture(); const session = await f.issue(); const h = await f.admit(session);
    const c = await f.begin(f.key, 'revoke-session', session.sessionId); await f.complete(c); await f.complete(c);
    await deny(() => f.services[0].authorize(h, 'read'), 'session-not-authorized');
  });
  add('M3-device-revocation', async () => {
    const f = await fixture(); const session = await f.issue(); const h = await f.admit(session);
    await f.complete(await f.begin(f.key, 'revoke-device'));
    assert.equal((await f.db.doc(f.devicePath()).get()).exists, false);
    await deny(() => f.services[0].authorize(h, 'read'), 'session-not-authorized');
    await deny(() => f.begin(), 'installation-revoked');
  });
  add('M3-session-expiry', async () => {
    const f = await fixture(); const h = await f.admit(await f.issue()); f.advance(900000);
    await deny(() => f.services[0].authorize(h, 'read'), 'session-not-authorized');
  });
  add('M3-expired-known-device', async () => {
    const f = await fixture(); await f.issue();
    await f.db.doc(`users/${f.uid}/subscription/current`).update({status: 'expired', endDate: new Date(f.now() - 1)});
    const session = await f.issue(); assert.equal(session.scope, 'protected-read-only'); const h = await f.admit(session);
    await f.services[0].authorize(h, 'read'); await deny(() => f.services[0].authorize(h, 'write'), 'read-only');
  });
  add('M3-renewal-only', async () => {
    const f = await fixture({status: 'expired'}); const session = await f.issue(); const h = await f.admit(session);
    assert.equal(session.scope, 'renewal-only'); assert.equal((await f.db.doc(f.devicePath()).get()).exists, false);
    await f.services[0].authorize(h, 'renewal'); await deny(() => f.services[0].authorize(h, 'read'), 'renewal-only');
  });
  add('M3-trusted-renewal', async () => {
    const f = await fixture({status: 'expired'}); const old = await f.admit(await f.issue()); await f.renew();
    await deny(() => f.services[0].authorize(old, 'read'), 'renewal-only');
    const session = await f.issue(); assert.equal(session.enrolled, true);
    await f.services[0].authorize(await f.admit(session), 'write');
  });
  add('M3-billing-not-renewed', async () => {
    const f = await fixture({status: 'expired'}); await f.issue(); const second = await f.issue();
    assert.equal(second.scope, 'renewal-only'); await deny(async () => f.services[0].authorize(await f.admit(second), 'write'), 'renewal-only');
  });
  add('M3-renewal-device-limit', async () => {
    const f = await fixture({status: 'expired', limit: 1}); await f.issue();
    await f.db.doc(`users/${f.uid}/devices/legacy`).set({ownerUid: f.uid}); await f.renew();
    await deny(() => f.issue(), 'device-limit', 'resource-exhausted');
  });
  add('M3-protected-operation', async () => {
    const f = await fixture(); const h = await f.admit(await f.issue()); const target = f.db.doc(`users/${f.uid}/libraries/default_library/alerts/synthetic`);
    await f.services[0].runAuthorized(h, 'write', async (tx, authority) => tx.set(target, {ownerUid: authority.ownerUid}));
    assert.equal((await target.get()).data().ownerUid, f.uid);
  });
  add('M3-revocation-write-race', async () => {
    const f = await fixture(); const h = await f.admit(await f.issue()); const target = f.db.doc(`users/${f.uid}/libraries/default_library/alerts/race`);
    const c = await f.begin(f.key, 'revoke-owner-sessions', null, 1);
    const [write, revoke] = await Promise.allSettled([
      f.services[0].runAuthorized(h, 'write', async (tx) => tx.set(target, {synthetic: true})), f.complete(c, f.key, 1),
    ]);
    assert.equal(revoke.status, 'fulfilled');
    if (write.status === 'rejected') await deny(() => Promise.reject(write.reason), 'session-not-authorized');
    assert.equal((await target.get()).exists, write.status === 'fulfilled');
    await deny(() => f.services[0].authorize(h, 'read'), 'session-not-authorized');
  });
  add('M3-recovery-write-denied', async () => {
    const f = await fixture({status: 'expired'}); const h = await f.admit(await f.issue()); let calls = 0;
    await deny(() => f.services[0].runAuthorized(h, 'write', async () => { calls++; }), 'renewal-only'); assert.equal(calls, 0);
  });
  add('M3-custom-exchange-uid', async () => {
    const f = await fixture(); const session = await f.issue(); const first = await f.claimToken(session);
    const second = await f.claimToken(session); const profile = await f.auth.getUser(f.uid);
    assert.equal((await f.auth.verifyIdToken(first.idToken, true)).uid, f.uid);
    const decoded = await f.auth.verifyIdToken(second.idToken, true);
    assert.equal(decoded.uid, f.uid); assert.equal(decoded.firebase.sign_in_provider, 'custom');
    assert.equal(profile.email, `${f.uid}@example.test`);
    assert(profile.providerData.some((provider) => provider.providerId === 'password'));
    await f.services[0].authorize(await f.services[0].authenticate(second.idToken), 'read');
  });
  add('M3-refresh-revoked', async () => {
    const f = await fixture(); const session = await f.issue(); const token = await f.claimToken(session);
    await f.complete(await f.begin(f.key, 'revoke-session', session.sessionId));
    const response = await fetch(`http://${HOSTS.FIREBASE_AUTH_EMULATOR_HOST}/securetoken.googleapis.com/v1/token?key=synthetic`, {
      method: 'POST', redirect: 'error', headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: new URLSearchParams({grant_type: 'refresh_token', refresh_token: token.refreshToken}), signal: AbortSignal.timeout(10000),
    });
    assert(response.ok); const refreshed = await response.json();
    const h = await f.services[0].authenticate(refreshed.id_token);
    await deny(() => f.services[0].authorize(h, 'read'), 'session-not-authorized');
  });
  add('M3-super-admin-separate', async () => {
    const f = await fixture(); await f.db.doc(`super_admins/${f.uid}`).set({role: 'super_admin', isActive: true});
    await deny(() => f.begin(), 'separate-admin-authorization-required');
  });
  add('M3-blocked-owner', async () => {
    const f = await fixture(); const h = await f.admit(await f.issue()); await f.db.doc(`users/${f.uid}`).update({status: 'blocked'});
    await deny(() => f.services[0].authorize(h, 'read'), 'owner-not-eligible');
  });
  add('M4-pending-issuance', async () => {
    const f = await fixture(); const c = await f.begin();
    const issued = await f.services[0].issuePendingSession(f.handles[0], f.proof(c));
    const stored = (await f.db.doc(`users/${f.uid}/security_sessions/${issued.sessionId}`).get()).data();
    assert.equal(stored.state, 'pending'); assert.equal(stored.tokenReady, false);
    assert.equal((await f.db.doc(f.devicePath()).get()).data().security.pendingSessionId, issued.sessionId);
  });
  add('M4-custom-token-exchange', async () => {
    const f = await fixture(); const issued = await f.pending(); const exchanged = await f.exchange(issued);
    const decoded = await f.auth.verifyIdToken(exchanged.response.idToken, true);
    assert.equal(decoded.uid, f.uid); assert.equal(decoded.sunehaSessionId, issued.sessionId);
    const docs = await f.db.collection(`users/${f.uid}/security_sessions`).get();
    assert.equal(JSON.stringify(docs.docs.map((d) => d.data())).includes(issued.customToken), false);
  });
  add('M4-pending-denied', async () => {
    const f = await fixture(); const h = (await f.exchange(await f.pending())).handle;
    await deny(() => f.services[0].authorize(h, 'read'), 'session-not-authorized');
    await deny(() => f.services[0].authorize(h, 'write'), 'session-not-authorized');
  });
  add('M4-activation', async () => {
    const f = await fixture(); const issued = await f.pending(); await f.activate(issued);
    const h = (await f.exchange(issued)).handle;
    await f.services[0].authorize(h, 'write'); assert.equal((await f.db.doc(f.devicePath()).get()).data().security.state, 'active');
  });
  add('M4-duplicate-activation', async () => {
    const f = await fixture(); const issued = await f.pending(); const first = await f.activate(issued);
    f.advance(1000); assert.deepEqual(await f.activate(issued), first); assert.equal(first.expiresAtMs, issued.expiresAtMs);
  });
  add('M4-concurrent-activation', async () => {
    const f = await fixture(); const issued = await f.pending();
    const results = await Promise.all([f.activate(issued), f.activate(issued, f.key, 1)]);
    assert.deepEqual(results[0], results[1]); assert.equal((await f.db.collection(`users/${f.uid}/devices`).get()).size, 1);
  });
  add('M4-mint-failure', async () => {
    const f = await fixture(); f.setMintHook(async () => { throw Error('synthetic-mint-failure'); });
    await deny(() => f.pending(), 'token-mint-failed');
    assert.equal((await f.db.doc(f.devicePath()).get()).exists, false);
    const sessions = await f.db.collection(`users/${f.uid}/security_sessions`).get();
    assert.equal(sessions.size, 1); assert.equal(sessions.docs[0].data().state, 'revoked');
  });
  add('M4-lost-response', async () => {
    const f = await fixture(); const c = await f.begin(); const proof = f.proof(c);
    const first = await f.services[0].issueSession(f.handles[0], proof);
    const second = await f.services[1].issueSession(f.handles[1], proof);
    assert.equal(first.sessionId, second.sessionId); assert.equal(first.expiresAtMs, second.expiresAtMs);
    await f.activate(second); assert.equal((await f.db.collection(`users/${f.uid}/devices`).get()).size, 1);
  });
  add('M4-pending-expiry', async () => {
    const f = await fixture(); const issued = await f.pending(); f.advance(120000);
    await deny(() => f.activate(issued), 'pending-session-expired', 'failed-precondition');
  });
  add('M4-owner-generation', async () => {
    const f = await fixture(); const issued = await f.pending();
    await f.db.doc(`users/${f.uid}/security_state/current`).set({schemaVersion: 1, generation: 1});
    await deny(() => f.activate(issued), 'authorization-generation-changed');
    await f.db.doc(`users/${f.uid}`).update({status: 'blocked'});
    await deny(() => f.activate(issued), 'owner-not-eligible');
  });
  add('M4-device-generation', async () => {
    const f = await fixture(); const issued = await f.pending();
    await f.db.doc(f.devicePath()).update({'security.generation': 1});
    await deny(() => f.activate(issued), 'authorization-generation-changed');
  });
  add('M4-cross-owner', async () => {
    const a = await fixture(); const b = await fixture(); const issued = await a.pending();
    const wrongOwner = await b.admit(issued);
    await deny(() => b.services[0].activateSession(wrongOwner, a.sessionInput(issued)), 'session-not-found');
  });
  add('M4-cross-device', async () => {
    const f = await fixture(); const issued = await f.pending();
    await deny(() => f.activate(issued, key()), 'invalid-installation-proof');
    await f.activate(issued);
    await deny(() => f.activate(issued, key()), 'invalid-installation-proof');
  });
  add('M4-revoked-refresh', async () => {
    const f = await fixture(); const issued = await f.pending(); const exchanged = await f.exchange(issued); await f.activate(issued);
    await f.complete(await f.begin(f.key, 'revoke-session', issued.sessionId));
    const response = await fetch(`http://${HOSTS.FIREBASE_AUTH_EMULATOR_HOST}/securetoken.googleapis.com/v1/token?key=synthetic`, {
      method: 'POST', redirect: 'error', headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: new URLSearchParams({grant_type: 'refresh_token', refresh_token: exchanged.response.refreshToken}), signal: AbortSignal.timeout(10000),
    });
    assert(response.ok); const refreshed = await response.json();
    await deny(async () => f.services[0].authorize(await f.services[0].authenticate(refreshed.id_token), 'read'), 'session-not-authorized');
  });
  add('M4-cancel-activation-race', async () => {
    const f = await fixture(); const issued = await f.pending();
    const [activation, cancellation] = await Promise.allSettled([f.activate(issued), f.cancel(issued)]);
    assert.equal(cancellation.status, 'fulfilled');
    if (activation.status === 'rejected') await deny(() => Promise.reject(activation.reason), 'session-not-authorized');
    const session = (await f.db.doc(`users/${f.uid}/security_sessions/${issued.sessionId}`).get()).data();
    assert.equal((await f.db.doc(f.devicePath()).get()).exists, session.state === 'active');
  });
  add('M4-pending-last-slot', async () => {
    const f = await fixture({limit: 1}); const secondKey = key(); const [a, b] = await Promise.all([f.begin(), f.begin(secondKey, 'issue-session', null, 1)]);
    const results = await Promise.allSettled([f.services[0].issueSession(f.handles[0], f.proof(a)),
      f.services[1].issueSession(f.handles[1], f.proof(b, secondKey))]);
    assert.equal(results.filter((r) => r.status === 'fulfilled').length, 1);
    await deny(() => Promise.reject(results.find((r) => r.status === 'rejected').reason), 'device-limit', 'resource-exhausted');
    assert.equal((await f.db.collection(`users/${f.uid}/devices`).get()).size, 1);
  });
  add('M4-active-mint-failure', async () => {
    const f = await fixture(); const c = await f.begin(); const proof = f.proof(c);
    const issued = await f.services[0].issueSession(f.handles[0], proof); await f.activate(issued);
    f.setMintHook(async () => { throw Error('synthetic'); });
    await deny(() => f.services[0].issueSession(f.handles[0], proof), 'token-mint-failed');
    assert.equal((await f.db.doc(f.devicePath()).get()).data().security.state, 'active');
  });
  add('M4-remint-failure', async () => {
    const f = await fixture(); const c = await f.begin(); const proof = f.proof(c);
    const issued = await f.services[0].issueSession(f.handles[0], proof);
    f.setMintHook(async () => { throw Error('synthetic'); });
    await deny(() => f.services[0].issueSession(f.handles[0], proof), 'token-mint-failed');
    await f.activate(issued); assert.equal((await f.db.doc(f.devicePath()).get()).data().security.state, 'active');
  });
  add('M4-unbound-activation', async () => {
    const f = await fixture(); const issued = await f.pending();
    await deny(() => f.services[0].activateSession(f.handles[0], f.sessionInput(issued)), 'session-not-owned');
  });
  add('M4-cancel-reservation', async () => {
    const f = await fixture(); const issued = await f.pending();
    await f.db.doc(f.devicePath()).update({'security.pendingSessionId': 'different_session', 'security.operationId': 'different_operation'});
    await f.cancel(issued); assert.equal((await f.db.doc(f.devicePath()).get()).data().security.pendingSessionId, 'different_session');
  });
  add('M4-concurrent-mint', async () => {
    const f = await fixture(); const c = await f.begin(); const proof = f.proof(c);
    let entered; const started = new Promise((resolve) => { entered = resolve; });
    let release; const blocked = new Promise((resolve) => { release = resolve; });
    f.setMintHook(async (mint) => { entered(); await blocked; return mint(); });
    const first = f.services[0].issueSession(f.handles[0], proof);
    try {
      await started;
      await deny(() => f.services[1].issueSession(f.handles[1], proof), 'token-mint-in-progress');
    } finally { release(); }
    const issued = await first; await f.activate(issued);
  });
  try {
    assert.deepEqual([...cases.keys()].sort(), [...ALL_BACKEND_CASES].sort());
    for (const id of ALL_BACKEND_CASES) {
      try { await cases.get(id)(); report({id, result: 'PASS'}); }
      catch (error) { report({id, result: 'FAIL', category: safeCategory(error)}); }
    }
  } finally {
    await Promise.all(clients.map(({db}) => db.terminate()));
    await Promise.all(apps.map(deleteApp));
  }
}
