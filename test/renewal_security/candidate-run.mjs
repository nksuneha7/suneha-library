import {readFileSync, mkdtempSync, copyFileSync} from 'node:fs';
import {spawn} from 'node:child_process';
import {PROJECT, HOSTS, assertConfig} from './isolation.mjs';
import {candidateEnvironment, candidateCollector, safeCandidateRecord} from './candidate-cloud.mjs';

async function main() {
  const env = candidateEnvironment(process.env);
  assertConfig(JSON.parse(readFileSync(new URL('../../firebase.renewal-emulator.json', import.meta.url), 'utf8')));
  const collector = candidateCollector();
  const emit = (record) => {
    if (!collector.accept(record)) throw Error('INVALID_REPORT');
    console.log(JSON.stringify(safeCandidateRecord(record)));
  };
  if (process.argv.includes('--integration')) {
    // Prove endpoints respond, not just that CLI printed a ready banner.
    const auth = await fetch(`http://${HOSTS.FIREBASE_AUTH_EMULATOR_HOST}/emulator/v1/projects/${PROJECT}/config`, {
      redirect: 'error', signal: AbortSignal.timeout(10000),
    });
    if (!auth.ok || typeof (await auth.json())?.signIn?.allowDuplicateEmails !== 'boolean') throw Error('STARTUP_FAILED');
    const firestore = await fetch(`http://${HOSTS.FIRESTORE_EMULATOR_HOST}/v1/projects/${PROJECT}/databases/(default)/documents/users/candidate-startup`, {
      redirect: 'error', signal: AbortSignal.timeout(10000),
    });
    if (firestore.status !== 403 || (await firestore.json())?.error?.status !== 'PERMISSION_DENIED') throw Error('STARTUP_FAILED');
    console.log(JSON.stringify({startup: 'LOCAL_AUTH_AND_FIRESTORE_CONFIRMED'}));
    process.env = env;
    const {runSessionCandidate} = await import('./session-candidate.integration.mjs');
    await runSessionCandidate(emit);
  } else {
    const work = mkdtempSync('/tmp/suneha-candidate-');
    for (const file of ['firebase.renewal-emulator.json', 'firestore.rules', 'storage.rules']) {
      copyFileSync(new URL(`../../${file}`, import.meta.url), `${work}/${file}`);
    }
    const child = spawn('/opt/test-tools/node_modules/.bin/firebase', [
      'emulators:exec', '--only', 'auth,firestore', '--project', PROJECT,
      '--config', 'firebase.renewal-emulator.json', '--non-interactive',
      'node /suite/test/renewal_security/candidate-run.mjs --integration',
    ], {cwd: work, env, detached: true, stdio: ['ignore', 'pipe', 'pipe']});
    let partial = ''; let invalid = false; let startup = false; let timedOut = false;
    const timer = setTimeout(() => {
      timedOut = true;
      try { process.kill(-child.pid, 'SIGKILL'); } catch { /* Only our subprocess group. */ }
    }, 15 * 60000);
    child.stdout.setEncoding('utf8');
    child.stdout.on('data', (chunk) => {
      partial = (partial + chunk).slice(-65536);
      const lines = partial.split('\n'); partial = lines.pop();
      for (const line of lines) {
        let record;
        try { record = JSON.parse(line); } catch { continue; }
        if (record?.startup === 'LOCAL_AUTH_AND_FIRESTORE_CONFIRMED') startup = true;
        if (typeof record?.id === 'string' && record.id.startsWith('C4-')) {
          try { emit(record); } catch { invalid = true; }
        }
      }
    });
    child.stderr.on('data', () => {});
    let code;
    try { code = await new Promise((resolve, reject) => {
      child.once('error', reject); child.once('close', resolve);
    }); } finally { clearTimeout(timer); }
    if (invalid || timedOut || !startup || code !== 0) {
      console.log(JSON.stringify({...collector.summary(), startupConfirmed: startup}));
      throw Error('SUITE_FAILED');
    }
  }
  const summary = collector.summary();
  console.log(JSON.stringify(summary));
  if (!summary.complete || summary.failed) throw Error('SUITE_FAILED');
}

main().catch((error) => {
  const category = /^ISOLATION_[A-Z_]+$/.test(error?.message) ? error.message : 'CANDIDATE_SUITE_FAILED';
  console.error(JSON.stringify({result: 'FAIL', category, securityRemediationVerified: false}));
  process.exitCode = 1;
});
