import assert from 'node:assert/strict';
import {readFileSync, readdirSync, lstatSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {resolve, relative, sep} from 'node:path';
import {createHash} from 'node:crypto';
import {assertConfig, assertIsolation, PROJECT} from './isolation.mjs';
import {ALL_SESSION_RULE_CASES} from './session-candidate.integration.mjs';

export const CANDIDATE_UPLOAD_FILES = Object.freeze([
  '.github/workflows/main-renewal-candidate.yml',
  'firebase.renewal-emulator.json', 'firestore.rules', 'storage.rules',
  'test/renewal_security/isolation.mjs',
  'test/renewal_security/session-candidate-rules.mjs',
  'test/renewal_security/session-candidate.integration.mjs',
  'test/renewal_security/candidate-cloud.mjs',
  'test/renewal_security/candidate-cloud.offline.test.mjs',
  'test/renewal_security/candidate-run.mjs',
  'test/renewal_security/Dockerfile.candidate',
  'test/renewal_security/Dockerfile.candidate.dockerignore',
  'test/renewal_security/MILESTONE4D.md',
]);
const root = fileURLToPath(new URL('../../', import.meta.url));
export const CURRENT_RULE_HASHES = Object.freeze({
  'firestore.rules': '21c8df30f0b07bd77c55e922594434f9b66e79707a931cb6cf42df44f7f09552',
  'storage.rules': '74548cfc92425a70feabaadb52a92e9e5a56064468b797e1bd9ef3a07417afb9',
});

export function candidateEnvironment(input, interfaces, platform) {
  const env = {...input};
  // Firebase CLI generates this. Check and remove it; never accept arbitrary
  // Firebase config or weaken the existing shared isolation guard.
  if (env.FIREBASE_CONFIG) {
    let config;
    try { config = JSON.parse(env.FIREBASE_CONFIG); } catch { throw Error('ISOLATION_CONFIG'); }
    if (!config || config.projectId !== PROJECT ||
        Object.keys(config).some((key) => !['projectId', 'storageBucket', 'databaseURL'].includes(key)) ||
        (config.storageBucket !== undefined && config.storageBucket !== `${PROJECT}.appspot.com`) ||
        (config.databaseURL !== undefined && ![
          `https://${PROJECT}.firebaseio.com`, `https://${PROJECT}-default-rtdb.firebaseio.com`,
        ].includes(config.databaseURL))) throw Error('ISOLATION_CONFIG');
    delete env.FIREBASE_CONFIG;
  }
  assertIsolation(env, interfaces, platform);
  return env;
}

export function candidateCollector() {
  const seen = new Map();
  let invalid = false;
  return {
    accept(record) {
      if (!record || !ALL_SESSION_RULE_CASES.includes(record.id) || seen.has(record.id) ||
          !['PASS', 'FAIL'].includes(record.result)) { invalid = true; return false; }
      seen.set(record.id, record.result);
      return true;
    },
    summary() {
      return {suite: 'main-renewal-candidate-firestore-only', total: ALL_SESSION_RULE_CASES.length,
        reported: seen.size, passed: [...seen.values()].filter((v) => v === 'PASS').length,
        failed: [...seen.values()].filter((v) => v === 'FAIL').length,
        complete: !invalid && seen.size === ALL_SESSION_RULE_CASES.length,
        authMode: 'mocked-auth-client-rules', storageAuthorization: 'BLOCKED',
        nativeAuthIntegration: 'NOT_VERIFIED', securityRemediationVerified: false};
    },
  };
}

export function safeCandidateRecord(record) {
  const categories = ['UNEXPECTED_ALLOW', 'PERMISSION_DENIAL_NOT_PROVEN', 'UNEXPECTED_PERMISSION_DENIED',
    'NETWORK_OR_CANCELLATION', 'ASSERTION_FAILED', 'UNCLASSIFIED_SAFE_FAILURE'];
  return {id: record.id, result: record.result,
    ...(categories.includes(record.category) ? {category: record.category} : {}),
    securityRemediationVerified: false};
}

export function auditCandidate({upload = false} = {}) {
  for (const [path, expected] of Object.entries(CURRENT_RULE_HASHES)) {
    assert.equal(createHash('sha256').update(readFileSync(resolve(root, path))).digest('hex'), expected,
        'Original Rules changed: review candidate before testing');
  }
  for (const path of CANDIDATE_UPLOAD_FILES) {
    assert(!lstatSync(resolve(root, path)).isSymbolicLink());
    const text = readFileSync(resolve(root, path), 'utf8');
    assert(!/-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----|AIza[0-9A-Za-z_-]{30}|gh[pousr]_[A-Za-z0-9]{20}|[A-Z]:[\\]/.test(text), 'Sensitive material');
  }
  assertConfig(JSON.parse(readFileSync(resolve(root, 'firebase.renewal-emulator.json'), 'utf8')));
  const workflow = readFileSync(resolve(root, CANDIDATE_UPLOAD_FILES[0]), 'utf8');
  assert.match(workflow, /on:\s*\n  workflow_dispatch:/);
  assert.match(workflow, /github\.event\.repository\.private == true/);
  assert.match(workflow, /persist-credentials: false/);
  assert.match(workflow, /--network=none/);
  assert(!/pull_request|\n  push:|schedule:|secrets\.|id-token:|firebase deploy/.test(workflow));
  if (upload) {
    const actual = [];
    function walk(directory) {
      for (const entry of readdirSync(directory, {withFileTypes: true})) {
        if (entry.name === '.git') continue;
        const path = resolve(directory, entry.name);
        assert(!lstatSync(path).isSymbolicLink());
        const portable = relative(root, path).split(sep).join('/');
        // Reject an unexpected directory before traversing it (especially the
        // main application's SDK caches, credentials or node_modules).
        if (entry.isDirectory()) {
          assert(CANDIDATE_UPLOAD_FILES.some((file) => file.startsWith(`${portable}/`)), 'Unexpected upload inventory');
          walk(path);
        } else {
          assert(CANDIDATE_UPLOAD_FILES.includes(portable), 'Unexpected upload inventory');
          actual.push(portable);
        }
      }
    }
    walk(root);
    assert.deepEqual(actual.sort(), [...CANDIDATE_UPLOAD_FILES].sort(), 'Unexpected upload inventory');
  }
  return {fileCount: CANDIDATE_UPLOAD_FILES.length, staticAudit: 'PASS',
    exactInventory: upload ? 'PASS' : 'NOT_CHECKED_IN_MAIN_APP', integration: 'NOT_EXECUTED'};
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try { console.log(JSON.stringify(auditCandidate({upload: process.argv.includes('--upload')}))); }
  catch { console.error('CANDIDATE_AUDIT_FAILED'); process.exitCode = 1; }
}
