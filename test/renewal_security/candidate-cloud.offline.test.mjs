import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {candidateCollector, candidateEnvironment, auditCandidate, CANDIDATE_UPLOAD_FILES,
  safeCandidateRecord} from './candidate-cloud.mjs';
import {ALL_SESSION_RULE_CASES, SESSION_RULE_CASES, candidateFailure} from './session-candidate.integration.mjs';
import {PROJECT, HOSTS, strictDenial} from './isolation.mjs';

const source = (path) => readFileSync(new URL(path, import.meta.url), 'utf8');
const local = {lo: [{internal: true, address: '127.0.0.1'}]};
const env = () => ({GCLOUD_PROJECT: PROJECT, GOOGLE_CLOUD_PROJECT: PROJECT,
  ...HOSTS, RENEWAL_CONTAINER: 'network-none'});

test('candidate cloud source audit and fixed root Rules hashes pass', () => assert.equal(auditCandidate().staticAudit, 'PASS'));
test('exactly 13 sanitized upload paths, no app configuration or credentials', () => {
  assert.equal(CANDIDATE_UPLOAD_FILES.length, 13);
  assert.equal(new Set(CANDIDATE_UPLOAD_FILES).size, 13);
  assert(!CANDIDATE_UPLOAD_FILES.some((path) => /firebase\.json|\.firebaserc|google-services|functions\/|\.dart$/.test(path)));
});
test('main application is not a permissible upload package', () => {
  // Prevent a future operator from uploading the entire existing app workspace.
  assert.throws(() => auditCandidate({upload: true}), /Unexpected upload inventory/);
});
test('original 12 candidates preserved and 262 declared IDs unique', () => {
  assert.equal(SESSION_RULE_CASES.length, 12);
  assert.equal(ALL_SESSION_RULE_CASES.length, 262);
  assert.equal(new Set(ALL_SESSION_RULE_CASES).size, 262);
  assert.deepEqual(ALL_SESSION_RULE_CASES.slice(0, 12), SESSION_RULE_CASES);
});
test('expired unknown installation and newly renewed installation are distinct fixtures', () => {
  const text = source('./session-candidate.integration.mjs');
  assert.match(text, /expiredSubscription = \['expired', 'renewal'\]\.includes\(uid\)/);
  assert.match(text, /\['renewed', 'active', 'renewal-only', false/);
});
test('empty and incomplete report cannot pass', () => {
  const c = candidateCollector(); assert.equal(c.summary().complete, false);
  c.accept({id: ALL_SESSION_RULE_CASES[0], result: 'PASS'});
  assert.equal(c.summary().complete, false);
});
for (const result of ['SKIP', 'NOT_IMPLEMENTED', 'KNOWN SECURITY GAP']) {
  test(`${result} is not an executed candidate PASS`, () => {
    assert.equal(candidateCollector().accept({id: ALL_SESSION_RULE_CASES[0], result}), false);
  });
}
test('duplicate IDs invalidate a full suite', () => {
  const c = candidateCollector();
  for (const id of ALL_SESSION_RULE_CASES) assert(c.accept({id, result: 'PASS'}));
  assert.equal(c.summary().complete, true);
  assert.equal(c.accept({id: ALL_SESSION_RULE_CASES[0], result: 'PASS'}), false);
  assert.equal(c.summary().complete, false);
});
test('unknown ID rejected', () => assert.equal(candidateCollector().accept({id: 'unknown', result: 'PASS'}), false));
test('failed report never claims remediation', () => {
  const c = candidateCollector();
  for (const id of ALL_SESSION_RULE_CASES) c.accept({id, result: 'FAIL'});
  assert.equal(c.summary().failed, 262);
  assert.equal(c.summary().securityRemediationVerified, false);
  assert.equal(c.summary().storageAuthorization, 'BLOCKED');
});
test('network disabled exact demo environment accepted', () => candidateEnvironment(env(), local, 'linux'));
for (const change of [
  {GCLOUD_PROJECT: 'synthetic-non-demo'}, {HTTPS_PROXY: 'synthetic'},
  {GOOGLE_APPLICATION_CREDENTIALS: 'synthetic'}, {FIREBASE_TOKEN: 'synthetic'},
  {FIRESTORE_EMULATOR_HOST: '192.0.2.1:8188'}, {RENEWAL_CONTAINER: ''},
  {FIREBASE_CONFIG: '{bad'}, {FIREBASE_CONFIG: JSON.stringify({projectId: PROJECT, apiKey: 'synthetic'})},
  {FIREBASE_CONFIG: JSON.stringify({projectId: PROJECT, databaseURL: 'https://example.invalid'})},
]) {
  test(`unsafe configuration ${Object.keys(change)[0]} rejected`, () =>
    assert.throws(() => candidateEnvironment({...env(), ...change}, local, 'linux')));
}
test('CLI-generated exact demo configuration sanitized without weakening guard', () => {
  const actual = candidateEnvironment({...env(), FIREBASE_CONFIG: JSON.stringify({projectId: PROJECT,
    storageBucket: `${PROJECT}.appspot.com`, databaseURL: `https://${PROJECT}.firebaseio.com`})}, local, 'linux');
  assert.equal(actual.FIREBASE_CONFIG, undefined);
});
test('non-loopback interface rejected', () => assert.throws(() => candidateEnvironment(env(), {
  eth: [{internal: false, address: '192.0.2.1'}],
}, 'linux')));
for (const code of ['unavailable', 'cancelled', 'deadline-exceeded', 'unknown', undefined]) {
  test(`non-denial ${code} cannot satisfy negative assertions`, async () => {
    await assert.rejects(strictDenial(async () => { throw {code}; }, 'permission-denied'), /PERMISSION_DENIAL_NOT_PROVEN/);
  });
}
test('unexpected allow remains failure with distinct diagnostic', async () => {
  await assert.rejects(strictDenial(async () => {}, 'permission-denied'), /UNEXPECTED_ALLOW/);
  assert.equal(candidateFailure(Error('UNEXPECTED_ALLOW')), 'UNEXPECTED_ALLOW');
});
test('fixed error reporting withholds arbitrary messages and fields', () => {
  assert.equal(candidateFailure(Error('synthetic-sensitive-text')), 'UNCLASSIFIED_SAFE_FAILURE');
  const safe = safeCandidateRecord({id: ALL_SESSION_RULE_CASES[0], result: 'FAIL',
    category: 'synthetic-sensitive-text', raw: 'synthetic-sensitive-text'});
  assert(!JSON.stringify(safe).includes('synthetic-sensitive-text'));
});
test('workflow manual/private/network-none with no secrets, deployment, host mounts or ports', () => {
  const text = source('../../.github/workflows/main-renewal-candidate.yml');
  assert.match(text, /workflow_dispatch/); assert.match(text, /repository\.private == true/);
  assert.match(text, /--network=none/); assert.match(text, /--read-only/);
  assert(!/secrets\.|firebase deploy|--privileged|--volume|--publish/.test(text));
});
test('runtime explicit localhost readiness, deadline and complete collector required', () => {
  const text = source('./candidate-run.mjs');
  assert.match(text, /allowDuplicateEmails/); assert.match(text, /PERMISSION_DENIED/);
  assert.match(text, /15 \* 60000/); assert.match(text, /!summary.complete \|\| summary.failed/);
  assert.match(text, /redirect: 'error'/); assert.match(text, /mkdtempSync/);
});
test('Java21/dependencies prepared before non-root isolated execution', () => {
  const text = source('./Dockerfile.candidate');
  assert.match(text, /temurin:21/); assert.match(text, /--ignore-scripts/);
  assert.match(text, /setup:emulators:firestore/); assert.match(text, /USER 10001:10001/);
  assert(!/setup:emulators:storage|emulators:start|COPY \. /m.test(text));
});
test('no wildcard test-source COPY expands container upload surface', () => {
  assert(!/COPY[^\n]*\*|COPY \. /m.test(source('./Dockerfile.candidate')));
  assert.match(source('./Dockerfile.candidate.dockerignore'), /^\*\*\r?\n/);
});
