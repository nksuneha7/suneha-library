import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {PROJECT, HOSTS} from './isolation.mjs';
import {ALL_BACKEND_CASES, ACTIVATION_CASES} from './backend-support.mjs';
import {BACKEND_CASES, NOT_IMPLEMENTED, backendEnvironment, expectAuthorizationFailure,
  resultsCollector, safeCategory, safeResult} from './backend-support.mjs';
import {auditBackend, UPLOAD_FILES} from './backend-audit.mjs';

const local = {lo: [{internal: true, address: '127.0.0.1'}]};
const env = () => ({GCLOUD_PROJECT: PROJECT, GOOGLE_CLOUD_PROJECT: PROJECT,
  ...HOSTS, RENEWAL_CONTAINER: 'network-none'});
const source = (path) => readFileSync(new URL(path, import.meta.url), 'utf8');

test('exact actual-module hashes and static package audit pass', () => {
  assert.equal(auditBackend().moduleHashes, 'PASS');
});
test('32 unique integration IDs, none presented as executed', () => {
  assert.equal(BACKEND_CASES.length, 32); assert.equal(new Set(BACKEND_CASES).size, 32);
});

test('4B activation case inventory is separate and complete', () => {
  assert.equal(ACTIVATION_CASES.length, 21);
  assert.equal(ALL_BACKEND_CASES.length, 53);
  assert.equal(new Set(ALL_BACKEND_CASES).size, 53);
  const text = source('./backend.integration.mjs');
  for (const id of ACTIVATION_CASES) assert.equal(text.split(`'${id}'`).length - 1, 1);
});
test('durable cleanup remains NOT IMPLEMENTED while cancellation is inactive code', () => {
  assert(!NOT_IMPLEMENTED.includes('explicit-cancellation-api'));
  assert(NOT_IMPLEMENTED.includes('durable-stale-record-cleanup'));
});
test('minimal demo CLI-generated configuration is validated then removed', () => {
  const actual = backendEnvironment({...env(), FIREBASE_CONFIG: JSON.stringify({projectId: PROJECT,
    storageBucket: `${PROJECT}.appspot.com`})}, local, 'linux');
  assert.equal(actual.FIREBASE_CONFIG, undefined);
});
for (const config of ['not-json', 'null', JSON.stringify({projectId: 'synthetic-non-demo'}),
  JSON.stringify({projectId: PROJECT, apiKey: 'synthetic'}),
  JSON.stringify({projectId: PROJECT, storageBucket: 'synthetic-wrong-bucket'}),
  JSON.stringify({projectId: PROJECT, databaseURL: 'https://example.invalid'})]) {
  test(`invalid generated config ${config} fails closed`, () => {
    assert.throws(() => backendEnvironment({...env(), FIREBASE_CONFIG: config}, local, 'linux'));
  });
}
test('generated demo config cannot hide credential variables', () => {
  assert.throws(() => backendEnvironment({...env(), FIREBASE_CONFIG: JSON.stringify({projectId: PROJECT}),
    GOOGLE_APPLICATION_CREDENTIALS: 'synthetic'}, local, 'linux'));
});
test('host execution remains rejected', () => assert.throws(() => backendEnvironment(env(), local, 'win32')));
test('wrong project remains rejected', () => assert.throws(() => backendEnvironment({...env(),
  GCLOUD_PROJECT: 'synthetic-non-demo'}, local, 'linux')));
test('outbound network interface remains rejected', () => assert.throws(() => backendEnvironment(env(),
  {eth0: [{internal: false, address: '192.0.2.1'}]}, 'linux')));
test('exact backend authorization error is accepted', async () => {
  await expectAuthorizationFailure(() => Promise.reject({name: 'AuthorizationError',
    code: 'permission-denied', reason: 'renewal-only'}), 'renewal-only');
});
for (const error of [new Error('network'), {name: 'AuthorizationError', code: 'unavailable', reason: 'renewal-only'},
  {name: 'AuthorizationError', code: 'permission-denied', reason: 'other'},
  {name: 'Error', code: 'permission-denied', reason: 'renewal-only'}, {code: 10}, {code: 14}, {code: 4}]) {
  test(`non-exact authorization denial ${JSON.stringify(error)} fails`, async () => {
    await assert.rejects(expectAuthorizationFailure(() => Promise.reject(error), 'renewal-only'),
      /EXPECTED_AUTHORIZATION_DENIAL_NOT_PROVEN/);
  });
}
test('unexpected allow fails', async () => {
  await assert.rejects(expectAuthorizationFailure(async () => {}, 'renewal-only'), /UNEXPECTED_AUTHORIZATION_ALLOW/);
});
test('empty or incomplete test execution cannot pass', () => {
  const collector = resultsCollector(); assert.equal(collector.summary().complete, false);
  collector.accept({id: BACKEND_CASES[0], result: 'PASS'}); assert.equal(collector.summary().complete, false);
});
test('duplicate result invalidates otherwise complete suite', () => {
  const collector = resultsCollector(); ALL_BACKEND_CASES.forEach((id) => collector.accept({id, result: 'PASS'}));
  collector.accept({id: BACKEND_CASES[0], result: 'PASS'}); assert.equal(collector.summary().complete, false);
});
test('unknown case invalidates otherwise complete suite', () => {
  const collector = resultsCollector(); ALL_BACKEND_CASES.forEach((id) => collector.accept({id, result: 'PASS'}));
  collector.accept({id: 'M3-unknown', result: 'PASS'}); assert.equal(collector.summary().complete, false);
});
test('SKIP cannot replace a declared integration result', () => {
  const collector = resultsCollector(); assert.equal(collector.accept({id: BACKEND_CASES[0], result: 'SKIP'}), false);
});
test('complete failing suite stays failing and never proves remediation', () => {
  const collector = resultsCollector(); ALL_BACKEND_CASES.forEach((id, i) => collector.accept({id, result: i ? 'PASS' : 'FAIL'}));
  const summary = collector.summary(); assert.equal(summary.complete, true); assert.equal(summary.failed, 1);
  assert.equal(summary.securityRemediationVerified, false); assert.equal(summary.rulesEnforcementVerified, false);
});
test('complete synthetic report cannot claim production token authenticity', () => {
  const collector = resultsCollector(); ALL_BACKEND_CASES.forEach((id) => collector.accept({id, result: 'PASS'}));
  assert.equal(collector.summary().productionTokenAuthenticityVerified, false);
});
for (const error of [new Error('synthetic-sensitive-response'), {message: 'synthetic-sensitive-response', code: 14},
  {name: 'AssertionError', message: 'synthetic-sensitive-response'}]) {
  test(`safe error category never includes arbitrary error text ${error.code || error.name}`, () => {
    assert(!safeCategory(error).includes('synthetic-sensitive-response'));
  });
}
test('integration imports actual main modules, never the memory implementation/index', () => {
  const text = source('./backend.integration.mjs');
  assert(text.includes("require('../../functions/security/owner_authorization.js')"));
  assert(!/security_memory_store|functions\/index|setCustomUserClaims/.test(text));
  assert(text.includes('client.auth.createCustomToken(ownerUid, claims)'));
  for (const id of BACKEND_CASES) assert.equal(text.split(`'${id}'`).length - 1, 1);
});
test('two independent real Admin clients back concurrency tests', () => {
  const text = source('./backend.integration.mjs');
  assert(text.includes("'m3-server-a'")); assert(text.includes("'m3-server-b'"));
  assert(text.includes('Promise.allSettled')); assert(text.includes('f.complete(b, second, 1)'));
});
test('Rules cases remain separate and unchanged in scope', () => {
  const text = source('./backend-run.mjs');
  assert(text.includes("'--only', 'auth,firestore'"));
  assert(!text.includes('runIntegration('));
});
test('Docker context contains exactly the approved files plus parent directory entries', () => {
  const patterns = source('./Dockerfile.backend.dockerignore').trim().split(/\r?\n/);
  assert.equal(patterns[0], '**');
  const files = patterns.slice(1).filter((p) => !p.endsWith('/')).map((p) => p.slice(1));
  assert.deepEqual(files.sort(), [...UPLOAD_FILES].sort());
});
test('no credential/default config/application entrypoint is an upload file', () => {
  assert(!UPLOAD_FILES.some((p) => /google-services|firebase_options|\.firebaserc|functions\/index|package-lock|node_modules/.test(p)));
});
test('workflow is manual/private with no persisted credentials or secret references', () => {
  const text = source('../../.github/workflows/main-renewal-backend.yml');
  assert(text.includes('workflow_dispatch:')); assert(text.includes('github.event.repository.private == true'));
  assert(!/pull_request|\n  push:|schedule:|secrets\.|id-token:/.test(text));
  assert(text.includes('persist-credentials: false')); assert(text.includes('--network=none'));
});
test('runner caps runtime, strips raw output, checks complete result inventory', () => {
  const text = source('./backend-run.mjs');
  assert(text.includes('12 * 60000')); assert(text.includes("child.stderr.on('data', () => {})"));
  assert(text.includes('!summary.complete || summary.failed'));
});
test('result sanitization removes unexpected fields and arbitrary categories', () => {
  const value = safeResult({id: BACKEND_CASES[0], result: 'FAIL', category: 'SYNTHETIC_SECRET',
    token: 'synthetic-secret', uid: 'synthetic-owner', url: 'https://example.invalid'});
  assert.equal(value.category, undefined); assert.equal(value.token, undefined);
  assert.equal(value.uid, undefined); assert.equal(value.url, undefined);
});
test('startup checks actual Auth HTTP and exact Firestore denial response', () => {
  const text = source('./backend-run.mjs');
  assert(text.includes('auth.ok')); assert(text.includes("firestore.status !== 403"));
  assert(text.includes("denial?.error?.status !== 'PERMISSION_DENIED'"));
});
test('CLI logs run in ephemeral writable demo directory, not read-only application source', () => {
  const text = source('./backend-run.mjs');
  assert(text.includes("mkdtempSync('/tmp/suneha-m3-')"));
  assert(text.includes('cwd: workspace'));
  assert(text.includes('node /suite/test/renewal_security/backend-run.mjs --integration'));
  assert(text.includes('!startupConfirmed'));
});

test('authorization_contract exports SESSION_STATES with pending, active, revoked, failed', () => {
  const contract = source('../../functions/security/authorization_contract.js');
  assert(contract.includes('SESSION_STATES'));
  assert(contract.includes('"pending"'));
  assert(contract.includes('"active"'));
  assert(contract.includes('"revoked"'));
  assert(contract.includes('"failed"'));
});

test('owner_authorization exports two-phase issuance and activation methods', () => {
  const authModule = source('../../functions/security/owner_authorization.js');
  assert(authModule.includes('issueSession'));
  assert(authModule.includes('issuePendingSession'));
  assert(authModule.includes('activateSession'));
  assert(authModule.includes('cancelPendingSession'));
  // Token minting is outside runTransaction
  assert(authModule.includes('const prepared = await issuePendingSession(handle, input);'));
  assert(authModule.includes('customToken = await mintToken(user.uid,'));
});

test('sessionValid strictly rejects non-active states including pending', () => {
  const authModule = source('../../functions/security/owner_authorization.js');
  assert(authModule.includes('session.state !== "active"'));
  assert(authModule.includes('pendingExpiresAt'));
});
