import {readFileSync} from 'node:fs';
import {spawn} from 'node:child_process';
import {PROJECT, HOSTS, assertConfig, assertIsolation} from './isolation.mjs';
import {CASE_IDS} from './rules.integration.test.mjs';

async function main() {
  assertIsolation(process.env);
  assertConfig(JSON.parse(readFileSync(new URL('../../firebase.renewal-emulator.json', import.meta.url), 'utf8')));
  if (process.argv.includes('--integration')) {
    // Confirm Auth really responds on the explicit local endpoint, not a banner.
    const response = await fetch(`http://${HOSTS.FIREBASE_AUTH_EMULATOR_HOST}/emulator/v1/projects/${PROJECT}/accounts`, {
      redirect: 'error', signal: AbortSignal.timeout(10000),
    });
    if (!response.ok) throw new Error('EMULATOR_STARTUP_FAILED');
    const accounts = await response.json();
    if (accounts.users !== undefined && !Array.isArray(accounts.users)) throw new Error('EMULATOR_STARTUP_FAILED');
    const {runIntegration} = await import('./rules.integration.test.mjs');
    await runIntegration();
    return;
  }
  const child = spawn('/opt/test-tools/node_modules/.bin/firebase', [
    'emulators:exec', '--only', 'auth,firestore,storage', '--project', PROJECT,
    '--config', 'firebase.renewal-emulator.json', '--non-interactive',
    'node test/renewal_security/run.mjs --integration',
  ], {cwd: new URL('../../', import.meta.url), env: process.env, stdio: ['ignore', 'pipe', 'pipe']});
  // Never forward raw CLI/SDK errors, URLs or authentication response bodies.
  let partial = '';
  const results = new Map();
  let invalidReport = false;
  child.stdout.setEncoding('utf8');
  child.stdout.on('data', (chunk) => {
    partial = (partial + chunk).slice(-65536);
    const lines = partial.split('\n'); partial = lines.pop();
    for (const line of lines) {
      try {
        const value = JSON.parse(line);
        if (/^R-(CONTROL|TARGET)-[a-z-]+$/.test(value.id ?? '') &&
            ['PASS', 'FAIL'].includes(value.result)) {
          if (!CASE_IDS.includes(value.id) || results.has(value.id)) invalidReport = true;
          results.set(value.id, value.result);
          console.log(JSON.stringify({id: value.id, result: value.result,
            category: ['UNEXPECTED_ALLOW', 'PERMISSION_DENIAL_NOT_PROVEN',
              'UNEXPECTED_OPERATION_FAILURE'].includes(value.category) ? value.category : undefined,
            securityRemediationVerified: false}));
        }
      } catch { /* Raw output deliberately withheld. */ }
    }
  });
  child.stderr.on('data', () => {});
  const status = await new Promise((resolve, reject) => {
    child.once('error', reject); child.once('close', resolve);
  });
  const complete = !invalidReport && results.size === CASE_IDS.length &&
    CASE_IDS.every((id) => results.has(id));
  console.log(JSON.stringify({suite: 'main-renewal-current-rules',
    total: CASE_IDS.length, reported: results.size,
    passed: [...results.values()].filter((result) => result === 'PASS').length,
    failed: [...results.values()].filter((result) => result === 'FAIL').length,
    complete, securityRemediationVerified: false}));
  if (!complete || [...results.values()].some((result) => result !== 'PASS')) {
    throw new Error('EMULATOR_SUITE_FAILED');
  }
  if (status !== 0) throw new Error('EMULATOR_SUITE_FAILED');
}

main().catch((error) => {
  const category = /^(ISOLATION_[A-Z_]+|EMULATOR_STARTUP_FAILED|TARGET_AUTHORIZATION_NOT_IMPLEMENTED)$/.test(error?.message)
    ? error.message : 'EMULATOR_SUITE_FAILED';
  console.error(JSON.stringify({result: 'FAIL', category, securityRemediationVerified: false}));
  process.exitCode = 1;
});
