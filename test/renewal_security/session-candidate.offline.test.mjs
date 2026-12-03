import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {candidateFirestoreRules} from './session-candidate-rules.mjs';
import {SESSION_RULE_CASES} from './session-candidate.integration.mjs';

const read = (path) => readFileSync(new URL(path, import.meta.url), 'utf8');
test('candidate is generated from actual schema, not synthetic replacement', () => {
  const original = read('../../firestore.rules');
  const before = createHash('sha256').update(original).digest('hex');
  const candidate = candidateFirestoreRules();
  assert.match(candidate, /validStudentFeeProof/);
  assert.match(candidate, /validStudentTimedUpdate/);
  assert.match(candidate, /sessionAccess\(uid, true\)/);
  assert.equal(createHash('sha256').update(read('../../firestore.rules')).digest('hex'), before);
});
for (const expression of [/session.state == 'active'/, /session.tokenReady == true/,
  /state.generation == session.ownerGeneration/, /device.security.generation == session.deviceGeneration/,
  /session.expiresAt > request.time/, /session.scope != 'renewal-only'/,
  /security_device_revocations/, /request.method in \['get', 'list'\] \|\| sessionWrite/,
  /docId == 'current' && sessionAccess\(uid, false\)/]) {
  test(`candidate contains fail-closed boundary ${expression}`, () => assert.match(candidateFirestoreRules(), expression));
}
test('12 separate candidate IDs are unique and not historical replacements', () => {
  assert.equal(SESSION_RULE_CASES.length, 12);
  assert.equal(new Set(SESSION_RULE_CASES).size, 12);
  assert(SESSION_RULE_CASES.every((id) => id.startsWith('C4-')));
  assert.match(read('./session-candidate.integration.mjs'), /strictDenial\(operation, 'permission-denied'\)/);
});
test('candidate not referenced by runtime or deployment config', () => {
  for (const path of ['../../firebase.json', '../../firebase.renewal-emulator.json', '../../functions/index.js']) {
    assert(!read(path).includes('session-candidate'));
  }
});
test('new session endpoint is not exported to production', () => {
  assert(!read('../../functions/index.js').includes('session_runtime_adapter'));
});
test('native installation key has no software key fallback or Android-ID binding', () => {
  const native = read('../../android/app/src/main/kotlin/com/sunehalibrary/app/InstallationProofChannel.kt');
  assert.match(native, /AndroidKeyStore/);
  assert.match(native, /secp256r1/);
  assert.match(native, /SHA256withECDSA/);
  assert(!/ANDROID_ID|getEncoded\(\)|printStackTrace|Log\./.test(native));
});
