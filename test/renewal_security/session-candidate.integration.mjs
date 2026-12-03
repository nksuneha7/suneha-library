// PREPARED, NOT EXECUTED. Separate candidate, never historical Rules expectations.
import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {PROJECT, assertIsolation, strictDenial} from './isolation.mjs';
import {candidateFirestoreRules} from './session-candidate-rules.mjs';

export const SESSION_RULE_CASES = Object.freeze([
  'C4-plain-uid-denied', 'C4-pending-denied', 'C4-renewal-students-denied',
  'C4-renewal-plans-allowed', 'C4-renewal-subscription-allowed',
  'C4-active-read-allowed', 'C4-expired-read-only-allowed',
  'C4-cross-owner-denied', 'C4-revoked-device-denied', 'C4-expired-lease-denied',
  'C4-renewed-without-device-denied', 'C4-owner-generation-denied',
]);

export const PROTECTED_COLLECTIONS = Object.freeze([
  'students', 'seats', 'rooms', 'fee_transactions', 'expenses', 'student_search_index',
]);
const RESTRICTED = ['plain', 'renewal', 'revoked', 'revoked-session', 'pending', 'oldlease', 'cross-owner'];
const METHODS = ['get', 'list', 'create', 'update', 'delete'];
export const ADDITIONAL_SESSION_RULE_CASES = Object.freeze([
  'C4-revoked-session-denied', 'C4-device-generation-denied', 'C4-tombstone-denied', 'C4-blocked-owner-denied',
  ...RESTRICTED.flatMap((uid) => PROTECTED_COLLECTIONS.flatMap((collection) =>
    METHODS.map((method) => `C4-${uid}-${collection}-${method}-denied`))),
  ...['active', 'expired'].flatMap((uid) => PROTECTED_COLLECTIONS.flatMap((collection) =>
    ['get', 'list'].map((method) => `C4-${uid}-${collection}-${method}-allowed`))),
  ...['seats', 'rooms'].flatMap((collection) => [
    `C4-active-${collection}-update-allowed`, `C4-expired-${collection}-update-denied`,
  ]),
  ...PROTECTED_COLLECTIONS.map((collection) => `C4-anonymous-${collection}-denied`),
  'C4-active-global-payments-denied', 'C4-renewal-global-payments-denied',
]);
export const ALL_SESSION_RULE_CASES = Object.freeze([...SESSION_RULE_CASES, ...ADDITIONAL_SESSION_RULE_CASES]);

export function candidateFailure(error) {
  if (['UNEXPECTED_ALLOW', 'PERMISSION_DENIAL_NOT_PROVEN'].includes(error?.message)) return error.message;
  if (error?.code === 'permission-denied') return 'UNEXPECTED_PERMISSION_DENIED';
  if (['unavailable', 'cancelled', 'deadline-exceeded'].includes(error?.code)) return 'NETWORK_OR_CANCELLATION';
  if (error?.name === 'AssertionError') return 'ASSERTION_FAILED';
  return 'UNCLASSIFIED_SAFE_FAILURE';
}

export async function runSessionCandidate(report = () => {}) {
  assertIsolation(process.env);
  const require = createRequire('/opt/test-tools/package.json');
  const {initializeTestEnvironment} = require('@firebase/rules-unit-testing');
  const {doc, collection, setDoc, updateDoc, deleteDoc, getDoc, getDocs, Timestamp} = require('firebase/firestore');
  const env = await initializeTestEnvironment({projectId: PROJECT,
    firestore: {host: '127.0.0.1', port: 8188, rules: candidateFirestoreRules()}});
  const at = Date.now();
  const fixtures = [
    ['pending', 'pending', 'protected-write', true, false, 0],
    ['renewal', 'active', 'renewal-only', false, false, 0],
    ['active', 'active', 'protected-write', true, false, 0],
    ['expired', 'active', 'protected-read-only', true, false, 0],
    ['revoked', 'active', 'protected-write', false, false, 0],
    ['oldlease', 'active', 'protected-write', true, true, 0],
    ['renewed', 'active', 'renewal-only', false, false, 0],
    ['generation', 'active', 'protected-write', true, false, 1],
    ['revoked-session', 'revoked', 'protected-write', true, false, 0],
    ['device-generation', 'active', 'protected-write', true, false, 0],
    ['tombstone', 'active', 'protected-write', true, false, 0],
    ['blocked-owner', 'active', 'protected-write', true, false, 0],
  ];
  try {
    await env.withSecurityRulesDisabled(async (context) => {
      const db = context.firestore();
      await setDoc(doc(db, 'plans/synthetic-plan'), {isActive: true});
      for (const [uid, state, scope, device, expired, generation] of fixtures) {
        const root = `users/${uid}`;
        const expiredSubscription = ['expired', 'renewal'].includes(uid);
        await setDoc(doc(db, root), {status: uid === 'blocked-owner' ? 'blocked' : 'active', isLibrarySetupComplete: true});
        await setDoc(doc(db, `${root}/security_state/current`), {schemaVersion: 1, generation});
        await setDoc(doc(db, `${root}/subscription/current`), {
          status: expiredSubscription ? 'expired' : 'active',
          endDate: Timestamp.fromMillis(at + (expiredSubscription ? -60000 : 3600000)),
        });
        const keyHash = 'a'.repeat(64);
        await setDoc(doc(db, `${root}/security_sessions/synthetic-session`), {
          schemaVersion: 1, phase: 'two-phase', ownerUid: uid, id: 'synthetic-session', state, scope,
          tokenReady: true, keyHash, deviceId: `key_${keyHash}`, ownerGeneration: 0, deviceGeneration: 0,
          issuedAt: Timestamp.fromMillis(at - (expired ? 1800000 : 60000)),
          expiresAt: Timestamp.fromMillis(at + (expired ? -900000 : 840000)),
        });
        if (device) await setDoc(doc(db, `${root}/devices/key_${keyHash}`), {ownerUid: uid,
          security: {schemaVersion: 1, generation: uid === 'device-generation' ? 1 : 0, state: 'active', keyHash}});
        if (uid === 'tombstone') await setDoc(doc(db, `${root}/security_device_revocations/${keyHash}`), {generation: 1});
        for (const path of PROTECTED_COLLECTIONS) {
          await setDoc(doc(db, `${root}/libraries/default_library/${path}/synthetic`), {
            ownerUid: uid, libraryId: 'default_library', synthetic: true,
          });
        }
      }
      await setDoc(doc(db, 'payments/synthetic'), {ownerUid: 'active', synthetic: true});
    });
    const read = (uid, path, claims = true) => () => getDoc(doc(env.authenticatedContext(uid,
      claims ? {sunehaSessionId: 'synthetic-session', sunehaAuthorizationVersion: 1} : {}).firestore(), path));
    const student = (uid) => `users/${uid}/libraries/default_library/students/synthetic`;
    const operations = [
      [false, read('active', student('active'), false)],
      [false, read('pending', student('pending'))],
      [false, read('renewal', student('renewal'))],
      [true, read('renewal', 'plans/synthetic-plan')],
      [true, read('renewal', 'users/renewal/subscription/current')],
      [true, read('active', student('active'))],
      [true, read('expired', student('expired'))],
      [false, read('active', student('expired'))],
      [false, read('revoked', student('revoked'))],
      [false, read('oldlease', student('oldlease'))],
      [false, read('renewed', student('renewed'))],
      [false, read('generation', student('generation'))],
    ];
    for (const uid of ['revoked-session', 'device-generation', 'tombstone', 'blocked-owner']) {
      operations.push([false, read(uid, student(uid))]);
    }
    const client = (uid) => uid === 'anonymous' ? env.unauthenticatedContext().firestore() :
      env.authenticatedContext(uid === 'plain' || uid === 'cross-owner' ? 'active' : uid,
        uid === 'plain' ? {} : {sunehaSessionId: 'synthetic-session', sunehaAuthorizationVersion: 1}).firestore();
    const operation = (uid, path, method) => async () => {
      const db = client(uid);
      const ref = doc(db, `${path}/synthetic`);
      if (method === 'get') return getDoc(ref);
      if (method === 'list') return getDocs(collection(db, path));
      if (method === 'create') return setDoc(doc(db, `${path}/synthetic-new`), {synthetic: true});
      if (method === 'update') return updateDoc(ref, {synthetic: false});
      return deleteDoc(ref);
    };
    for (const uid of RESTRICTED) {
      for (const path of PROTECTED_COLLECTIONS) {
        for (const method of METHODS) {
          const owner = uid === 'plain' ? 'active' : uid === 'cross-owner' ? 'expired' : uid;
          operations.push([false, operation(uid, `users/${owner}/libraries/default_library/${path}`, method)]);
        }
      }
    }
    for (const uid of ['active', 'expired']) for (const path of PROTECTED_COLLECTIONS) {
      for (const method of ['get', 'list']) {
        operations.push([true, operation(uid, `users/${uid}/libraries/default_library/${path}`, method)]);
      }
    }
    for (const path of ['seats', 'rooms']) {
      operations.push([true, operation('active', `users/active/libraries/default_library/${path}`, 'update')]);
      operations.push([false, operation('expired', `users/expired/libraries/default_library/${path}`, 'update')]);
    }
    for (const path of PROTECTED_COLLECTIONS) {
      operations.push([false, operation('anonymous', `users/active/libraries/default_library/${path}`, 'get')]);
    }
    operations.push([false, read('active', 'payments/synthetic')], [false, read('renewal', 'payments/synthetic')]);
    assert.equal(operations.length, ALL_SESSION_RULE_CASES.length);
    const results = [];
    for (const [index, [allowed, operation]] of operations.entries()) {
      try {
        if (allowed) {
          const result = await operation();
          if (result?.exists) assert.equal(result.exists(), true);
          if (result?.docs) assert.equal(result.empty, false);
        }
        else await strictDenial(operation, 'permission-denied');
        results.push({id: ALL_SESSION_RULE_CASES[index], result: 'PASS'});
      } catch (error) {
        results.push({id: ALL_SESSION_RULE_CASES[index], result: 'FAIL', category: candidateFailure(error)});
      }
      report(results.at(-1));
    }
    return results;
  } finally {
    await env.cleanup();
  }
}
