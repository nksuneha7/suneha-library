import {readFileSync, mkdtempSync, copyFileSync} from 'node:fs';
import {spawn} from 'node:child_process';
import {PROJECT, HOSTS, assertConfig} from './isolation.mjs';
import {backendEnvironment, resultsCollector, safeCategory, safeResult} from './backend-support.mjs';
import {auditBackend} from './backend-audit.mjs';

async function main() {
  const env = backendEnvironment(process.env);
  auditBackend();
  assertConfig(JSON.parse(readFileSync(new URL('../../firebase.renewal-emulator.json', import.meta.url), 'utf8')));
  const collector = resultsCollector();
  const emit = (record) => {
    if (!collector.accept(record)) throw Error('INVALID_SUITE_REPORT');
    console.log(JSON.stringify(safeResult(record)));
  };
  if (process.argv.includes('--integration')) {
    const auth = await fetch(`http://${HOSTS.FIREBASE_AUTH_EMULATOR_HOST}/emulator/v1/projects/${PROJECT}/accounts`, {
      redirect: 'error', signal: AbortSignal.timeout(10000),
    });
    if (!auth.ok) throw Error('EMULATOR_STARTUP_FAILED');
    const body = await auth.json();
    if (body.users !== undefined && !Array.isArray(body.users)) throw Error('EMULATOR_STARTUP_FAILED');
    // A real unauthenticated Firestore request must reach the explicit emulator
    // and receive its Rules denial. This is startup evidence, not Rules coverage.
    const firestore = await fetch(`http://${HOSTS.FIRESTORE_EMULATOR_HOST}/v1/projects/${PROJECT}/databases/(default)/documents/users/m3-startup-probe`, {
      redirect: 'error', signal: AbortSignal.timeout(10000),
    });
    const denial = await firestore.json();
    if (firestore.status !== 403 || denial?.error?.status !== 'PERMISSION_DENIED') throw Error('EMULATOR_STARTUP_FAILED');
    console.log(JSON.stringify({startup: 'AUTH_HTTP_AND_FIRESTORE_DENIAL_CONFIRMED', securityRemediationVerified: false}));
    const {runBackendIntegration} = await import('./backend.integration.mjs');
    await runBackendIntegration(emit);
  } else {
    // CLI debug/registry files need writable space in a read-only container.
    // Copy only demo config + exact Rules, never app/credential configuration.
    const workspace = mkdtempSync('/tmp/suneha-m3-');
    for (const file of ['firebase.renewal-emulator.json', 'firestore.rules', 'storage.rules']) {
      copyFileSync(new URL(`../../${file}`, import.meta.url), `${workspace}/${file}`);
    }
    const child = spawn('/opt/backend-tools/node_modules/.bin/firebase', [
      'emulators:exec', '--only', 'auth,firestore', '--project', PROJECT,
      '--config', 'firebase.renewal-emulator.json', '--non-interactive',
      'node /suite/test/renewal_security/backend-run.mjs --integration',
    ], {cwd: workspace, env, detached: true,
      stdio: ['ignore', 'pipe', 'pipe']});
    let partial = '';
    let invalid = false;
    let timedOut = false;
    let startupConfirmed = false;
    const timeout = setTimeout(() => {
      timedOut = true;
      try { process.kill(-child.pid, 'SIGKILL'); } catch { /* Child may have exited. */ }
    }, 12 * 60000);
    child.stdout.setEncoding('utf8');
    child.stdout.on('data', (chunk) => {
      partial = (partial + chunk).slice(-65536);
      const lines = partial.split('\n'); partial = lines.pop();
      for (const line of lines) {
        let value;
        try { value = JSON.parse(line); } catch { continue; }
        if (value?.startup === 'AUTH_HTTP_AND_FIRESTORE_DENIAL_CONFIRMED') {
          startupConfirmed = true;
          console.log(JSON.stringify({startup: value.startup, securityRemediationVerified: false}));
        }
        if (value?.id?.startsWith('M3-') || value?.id?.startsWith('M4-')) {
          try { emit(value); } catch { invalid = true; }
        }
      }
    });
    child.stderr.on('data', () => {}); // Raw SDK/CLI output never forwarded.
    let status;
    try {
      status = await new Promise((resolve, reject) => {
        child.once('error', reject); child.once('close', resolve);
      });
    } finally { clearTimeout(timeout); }
    if (invalid || timedOut || !startupConfirmed || status !== 0) {
      console.log(JSON.stringify({...collector.summary(), startupConfirmed}));
      throw Error('BACKEND_SUITE_FAILED');
    }
  }
  const summary = collector.summary();
  console.log(JSON.stringify(summary));
  if (!summary.complete || summary.failed) throw Error('BACKEND_SUITE_FAILED');
}

main().catch((error) => {
  const category = /^ISOLATION_[A-Z_]+$/.test(error?.message) ? error.message : safeCategory(error);
  console.error(JSON.stringify({result: 'FAIL', category, securityRemediationVerified: false}));
  process.exitCode = 1;
});
