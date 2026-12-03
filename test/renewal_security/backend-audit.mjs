import assert from 'node:assert/strict';
import {readFileSync, readdirSync, lstatSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {resolve, relative, sep} from 'node:path';
import {assertConfig} from './isolation.mjs';

export const UPLOAD_FILES = Object.freeze([
  '.github/workflows/main-renewal-backend.yml',
  'firebase.renewal-emulator.json', 'firestore.rules', 'storage.rules',
  'functions/security/authorization_contract.js', 'functions/security/installation_proof.js',
  'functions/security/owner_authorization.js',
  'test/renewal_security/isolation.mjs', 'test/renewal_security/rules.integration.test.mjs',
  'test/renewal_security/backend-support.mjs', 'test/renewal_security/backend-sources.json',
  'test/renewal_security/backend.integration.mjs', 'test/renewal_security/backend-run.mjs',
  'test/renewal_security/backend-audit.mjs', 'test/renewal_security/backend.offline.test.mjs',
  'test/renewal_security/Dockerfile.backend', 'test/renewal_security/Dockerfile.backend.dockerignore',
  'test/renewal_security/MILESTONE3.md',
]);
const root = fileURLToPath(new URL('../../', import.meta.url));
export function auditBackend({upload = false} = {}) {
  const sources = JSON.parse(readFileSync(new URL('./backend-sources.json', import.meta.url), 'utf8'));
  assert.deepEqual(Object.keys(sources).sort(), UPLOAD_FILES.filter((p) => p.startsWith('functions/')).sort());
  for (const path of UPLOAD_FILES) {
    assert(!lstatSync(resolve(root, path)).isSymbolicLink(), 'Symlink rejected');
    const bytes = readFileSync(resolve(root, path));
    const source = bytes.toString('utf8');
    assert(!/-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----|AIza[0-9A-Za-z_-]{30}|gh[pousr]_[A-Za-z0-9]{20}|[A-Z]:[\\]/.test(source), 'Upload-sensitive material');
    if (sources[path]) assert.equal(createHash('sha256').update(bytes).digest('hex'), sources[path], 'Actual module hash mismatch');
  }
  assertConfig(JSON.parse(readFileSync(resolve(root, 'firebase.renewal-emulator.json'), 'utf8')));
  const workflow = readFileSync(resolve(root, UPLOAD_FILES[0]), 'utf8');
  assert.match(workflow, /on:\s*\n  workflow_dispatch:/);
  assert(!/pull_request|\n  push:|schedule:|secrets\.|id-token:|deploy/.test(workflow));
  assert.match(workflow, /github\.event\.repository\.private == true/);
  assert.match(workflow, /persist-credentials: false/);
  assert.match(workflow, /--network=none/);
  const allowed = new Set(UPLOAD_FILES);
  if (upload) {
    const actual = [];
    function walk(directory) {
      for (const entry of readdirSync(directory, {withFileTypes: true})) {
        if (entry.name === '.git') continue;
        const path = resolve(directory, entry.name);
        assert(!lstatSync(path).isSymbolicLink(), 'Symlink rejected');
        if (entry.isDirectory()) walk(path);
        else actual.push(relative(root, path).split(sep).join('/'));
      }
    }
    walk(root);
    assert.deepEqual(actual.sort(), [...allowed].sort(), 'Upload inventory mismatch');
  }
  return {approvedFileCount: UPLOAD_FILES.length, moduleHashes: 'PASS',
    staticAudit: 'PASS', exactUploadInventory: upload ? 'PASS' : 'NOT_CHECKED_IN_MAIN_APP',
    emulatorIntegration: 'NOT VERIFIED'};
}
if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try { console.log(JSON.stringify(auditBackend({upload: process.argv.includes('--upload')}))); }
  catch { console.error('BACKEND_PACKAGE_AUDIT_FAILED'); process.exitCode = 1; }
}
