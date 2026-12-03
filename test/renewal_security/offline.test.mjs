import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {PROJECT, HOSTS, assertConfig, assertIsolation, strictDenial} from './isolation.mjs';
import {CASE_IDS} from './rules.integration.test.mjs';

const configUrl = new URL('../../firebase.renewal-emulator.json', import.meta.url);
const config = () => JSON.parse(readFileSync(configUrl, 'utf8'));
const env = () => ({GCLOUD_PROJECT: PROJECT, GOOGLE_CLOUD_PROJECT: PROJECT,
  RENEWAL_CONTAINER: 'network-none', ...HOSTS});
const loopback = {lo: [{internal: true, address: '127.0.0.1'},
  {internal: true, address: '::1'}]};

test('exact demo-only configuration is accepted', () => assertConfig(config()));
test('isolated Linux loopback environment is accepted', () => assertIsolation(env(), loopback, 'linux'));
for (const key of Object.keys(HOSTS)) {
  for (const value of ['localhost:443', '192.0.2.1:8080', '127.0.0.1:443', '']) {
    test(`${key} rejects non-exact endpoint ${value || 'missing'}`, () => {
      assert.throws(() => assertIsolation({...env(), [key]: value}, loopback, 'linux'));
    });
  }
}
for (const key of ['GCLOUD_PROJECT', 'GOOGLE_CLOUD_PROJECT']) {
  test(`${key} rejects non-demo identity`, () => {
    assert.throws(() => assertIsolation({...env(), [key]: 'synthetic-non-demo'}, loopback, 'linux'));
  });
}
for (const key of ['GOOGLE_APPLICATION_CREDENTIALS', 'FIREBASE_TOKEN', 'HTTPS_PROXY',
  'firebase_config', 'AWS_ACCESS_TOKEN', 'SERVICE_ACCOUNT_KEY', 'NODE_OPTIONS', 'NODE_PATH']) {
  test(`${key} is rejected`, () => {
    assert.throws(() => assertIsolation({...env(), [key]: 'synthetic'}, loopback, 'linux'));
  });
}
test('host execution is rejected', () => assert.throws(() => assertIsolation(env(), loopback, 'win32')));
test('container marker is mandatory', () => assert.throws(() => assertIsolation({...env(), RENEWAL_CONTAINER: ''}, loopback, 'linux')));
test('outbound network interface is rejected', () => assert.throws(() => assertIsolation(env(),
  {...loopback, eth0: [{internal: false, address: '192.0.2.2'}]}, 'linux')));
test('empty network evidence is rejected', () => assert.throws(() => assertIsolation(env(), {}, 'linux')));
for (const mutate of [
  (c) => { c.functions = {source: 'functions'}; },
  (c) => { c.firestore.rules = 'other.rules'; },
  (c) => { delete c.storage; },
  (c) => { c.emulators.auth.host = '0.0.0.0'; },
  (c) => { c.emulators.ui.enabled = true; },
]) {
  test(`configuration mutation ${String(mutate)} is denied`, () => {
    const value = config(); mutate(value); assert.throws(() => assertConfig(value));
  });
}
test('only exact Firestore permission denial passes', async () => {
  await strictDenial(() => Promise.reject({code: 'permission-denied'}), 'permission-denied');
});
test('only exact Storage permission denial passes', async () => {
  await strictDenial(() => Promise.reject({code: 'storage/unauthorized'}), 'storage/unauthorized');
});
test('unexpected successful access fails', async () => {
  await assert.rejects(strictDenial(() => Promise.resolve(), 'permission-denied'), /UNEXPECTED_ALLOW/);
});
for (const code of ['unavailable', 'cancelled', 'deadline-exceeded', 'unknown', undefined]) {
  test(`non-permission error ${code} fails`, async () => {
    await assert.rejects(strictDenial(() => Promise.reject({code}), 'permission-denied'),
      /PERMISSION_DENIAL_NOT_PROVEN/);
  });
}
test('synchronous fixture failure is not permission denial', async () => {
  await assert.rejects(strictDenial(() => { throw new Error('fixture'); }, 'permission-denied'),
    /PERMISSION_DENIAL_NOT_PROVEN/);
});

test('all twelve emulator case IDs are unique and explicit', () => {
  assert.equal(CASE_IDS.length, 12);
  assert.equal(new Set(CASE_IDS).size, 12);
  assert.equal(CASE_IDS.filter((id) => id.startsWith('R-TARGET-')).length, 5);
});
test('Docker context is deny-by-default with an exact safe allowlist', () => {
  const lines = readFileSync(new URL('./Dockerfile.dockerignore', import.meta.url), 'utf8')
    .trim().split(/\r?\n/);
  assert.deepEqual(lines, ['**', '!firebase.renewal-emulator.json', '!firestore.rules',
    '!storage.rules', '!test/', '!test/renewal_security/',
    '!test/renewal_security/isolation.mjs', '!test/renewal_security/rules.integration.test.mjs',
    '!test/renewal_security/run.mjs', '!test/renewal_security/offline.test.mjs']);
});
test('runner uses explicit demo/config and only local emulators', () => {
  const source = readFileSync(new URL('./run.mjs', import.meta.url), 'utf8');
  assert.ok(source.includes("'emulators:exec', '--only', 'auth,firestore,storage', '--project', PROJECT"));
  assert.ok(source.includes("'--config', 'firebase.renewal-emulator.json'"));
  assert.ok(source.includes("redirect: 'error'"));
  assert.ok(source.includes('assertIsolation(process.env)'));
  assert.ok(source.includes('results.size === CASE_IDS.length'));
  assert.ok(source.includes('results.has(value.id)'));
});
test('image has non-root runtime and does not copy default Firebase configuration', () => {
  const source = readFileSync(new URL('./Dockerfile', import.meta.url), 'utf8');
  assert.ok(source.includes('USER 10001:10001'));
  assert.ok(source.includes('COPY firebase.renewal-emulator.json firestore.rules storage.rules ./'));
  assert.equal(source.includes('COPY . '), false);
  assert.equal(source.includes('.firebaserc'), false);
});
test('integration loads actual Rules and never imports the production backend', () => {
  const source = readFileSync(new URL('./rules.integration.test.mjs', import.meta.url), 'utf8');
  assert.ok(source.includes("new URL('../../firestore.rules'"));
  assert.ok(source.includes("new URL('../../storage.rules'"));
  assert.equal(source.includes('functions/index'), false);
  assert.ok(source.includes('await cases[index]()'));
  assert.ok(source.includes('await env.cleanup()'));
});
