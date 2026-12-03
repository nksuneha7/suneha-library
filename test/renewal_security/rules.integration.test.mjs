// Current real-app Rules only. Target denials MUST FAIL until authorization exists.
// These are mocked-auth CLIENT Rules tests, not real Auth-to-Rules/native tests.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {PROJECT, assertIsolation, strictDenial} from './isolation.mjs';

export const CASE_IDS = Object.freeze([
  'R-CONTROL-renewal-plans', 'R-CONTROL-own-subscription',
  'R-CONTROL-active-device-read', 'R-CONTROL-expired-device-read',
  'R-CONTROL-cross-owner-denied', 'R-CONTROL-anonymous-denied',
  'R-TARGET-no-device-student-denied', 'R-TARGET-no-device-room-denied',
  'R-TARGET-no-device-search-denied', 'R-TARGET-no-device-photo-denied',
  'R-CONTROL-cross-owner-photo-denied', 'R-TARGET-renewed-no-device-denied',
]);

export async function runIntegration() {
  assertIsolation(process.env);
  // Prepared dependencies exist ONLY in the isolated image, not the app workspace.
  const require = createRequire('/opt/test-tools/package.json');
  const {initializeTestEnvironment} = require('@firebase/rules-unit-testing');
  const {doc, setDoc, getDoc, Timestamp} = require('firebase/firestore');
  const {ref, uploadBytes, getBytes} = require('firebase/storage');
  const env = await initializeTestEnvironment({
    projectId: PROJECT,
    firestore: {host: '127.0.0.1', port: 8188,
      rules: readFileSync(new URL('../../firestore.rules', import.meta.url), 'utf8')},
    storage: {host: '127.0.0.1', port: 9298,
      rules: readFileSync(new URL('../../storage.rules', import.meta.url), 'utf8')},
  });
  let passed = 0;
  let failed = 0;
  const report = (id, result, category) => console.log(JSON.stringify({
    id, result, ...(category ? {category} : {}), securityRemediationVerified: false,
  }));
  try {
    // Admin/rules-disabled context is for synthetic fixture writes ONLY.
    await env.withSecurityRulesDisabled(async (context) => {
      const db = context.firestore();
      await setDoc(doc(db, 'plans/synthetic-plan'), {isActive: true});
      for (const [uid, status, registered] of [
        ['owner-active', 'active', true], ['owner-expired', 'expired', true],
        ['owner-recovery', 'expired', false], ['owner-renewed', 'active', false],
      ]) {
        await setDoc(doc(db, `users/${uid}`), {uid, status: 'active', isLibrarySetupComplete: true});
        await setDoc(doc(db, `users/${uid}/subscription/current`), {
          status, endDate: Timestamp.fromMillis(Date.now() + (status === 'expired' ? -86400000 : 86400000)),
        });
        if (registered) await setDoc(doc(db, `users/${uid}/devices/synthetic-device`), {platform: 'test'});
        for (const path of ['students/student', 'rooms/room', 'student_search_index/student']) {
          await setDoc(doc(db, `users/${uid}/libraries/default_library/${path}`), {synthetic: true});
        }
      }
      await uploadBytes(ref(context.storage(),
        'users/owner-recovery/libraries/default_library/student_photos/student/profile_1.jpg'),
      new Uint8Array([1, 2, 3]), {contentType: 'image/jpeg'});
    });
    const db = (uid) => env.authenticatedContext(uid).firestore();
    const studentPath = (uid) => `users/${uid}/libraries/default_library/students/student`;
    const read = (uid, path) => () => getDoc(doc(db(uid), path));
    const exists = (operation) => async () => assert.equal((await operation()).exists(), true);
    const denied = (operation) => () => strictDenial(operation, 'permission-denied');
    const photo = 'users/owner-recovery/libraries/default_library/student_photos/student/profile_1.jpg';
    const cases = [
      exists(read('owner-recovery', 'plans/synthetic-plan')),
      exists(read('owner-recovery', 'users/owner-recovery/subscription/current')),
      exists(read('owner-active', studentPath('owner-active'))),
      exists(read('owner-expired', studentPath('owner-expired'))),
      denied(read('owner-active', studentPath('owner-recovery'))),
      denied(() => getDoc(doc(env.unauthenticatedContext().firestore(), studentPath('owner-recovery')))),
      denied(read('owner-recovery', studentPath('owner-recovery'))),
      denied(read('owner-recovery', 'users/owner-recovery/libraries/default_library/rooms/room')),
      denied(read('owner-recovery', 'users/owner-recovery/libraries/default_library/student_search_index/student')),
      () => strictDenial(() => getBytes(ref(env.authenticatedContext('owner-recovery').storage(), photo)),
        'storage/unauthorized'),
      () => strictDenial(() => getBytes(ref(env.authenticatedContext('owner-active').storage(), photo)),
        'storage/unauthorized'),
      denied(read('owner-renewed', studentPath('owner-renewed'))),
    ];
    assert.equal(cases.length, CASE_IDS.length);
    for (let index = 0; index < cases.length; index++) {
      try {
        await cases[index](); // Settle the assertion BEFORE SDK cleanup.
        passed++;
        report(CASE_IDS[index], 'PASS');
      } catch (error) {
        failed++;
        const category = ['UNEXPECTED_ALLOW', 'PERMISSION_DENIAL_NOT_PROVEN'].includes(error?.message)
          ? error.message : 'UNEXPECTED_OPERATION_FAILURE';
        report(CASE_IDS[index], 'FAIL', category);
      }
    }
  } finally {
    await env.cleanup();
  }
  console.log(JSON.stringify({suite: 'main-renewal-current-rules', passed, failed,
    total: CASE_IDS.length, securityRemediationVerified: false}));
  if (failed) throw new Error('TARGET_AUTHORIZATION_NOT_IMPLEMENTED');
}
