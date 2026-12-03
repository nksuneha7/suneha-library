import {assertIsolation, PROJECT} from './isolation.mjs';

export const BACKEND_CASES = Object.freeze([
  'M3-password-identity', 'M3-invalid-auth', 'M3-forged-handle',
  'M3-active-enrollment', 'M3-trial-enrollment', 'M3-begin-idempotency',
  'M3-concurrent-nonce', 'M3-lost-response-retry', 'M3-concurrent-last-slot',
  'M3-legacy-full', 'M3-legacy-preserved', 'M3-wrong-key', 'M3-cross-owner',
  'M3-challenge-expiry', 'M3-abandoned-proof', 'M3-owner-generation',
  'M3-device-generation', 'M3-session-revocation', 'M3-device-revocation',
  'M3-session-expiry', 'M3-expired-known-device', 'M3-renewal-only',
  'M3-trusted-renewal', 'M3-billing-not-renewed', 'M3-renewal-device-limit',
  'M3-protected-operation', 'M3-revocation-write-race', 'M3-recovery-write-denied',
  'M3-custom-exchange-uid', 'M3-refresh-revoked', 'M3-super-admin-separate',
  'M3-blocked-owner',
]);
export const NOT_IMPLEMENTED = Object.freeze([
  'durable-stale-record-cleanup', 'production-signed-token-verification',
]);
export const ACTIVATION_CASES = Object.freeze([
  'M4-pending-issuance', 'M4-custom-token-exchange', 'M4-pending-denied',
  'M4-activation', 'M4-duplicate-activation', 'M4-concurrent-activation',
  'M4-mint-failure', 'M4-lost-response', 'M4-pending-expiry',
  'M4-owner-generation', 'M4-device-generation', 'M4-cross-owner',
  'M4-cross-device', 'M4-revoked-refresh', 'M4-cancel-activation-race',
  'M4-pending-last-slot', 'M4-active-mint-failure', 'M4-remint-failure',
  'M4-unbound-activation', 'M4-cancel-reservation', 'M4-concurrent-mint',
]);
export const ALL_BACKEND_CASES = Object.freeze([...BACKEND_CASES, ...ACTIVATION_CASES]);
export const PREPARED_ONLY = 'NOT VERIFIED: real emulator execution required';
export const SAFE_CATEGORIES = Object.freeze([
  'EXPECTED_AUTHORIZATION_DENIAL_NOT_PROVEN', 'UNEXPECTED_AUTHORIZATION_ALLOW',
  'EMULATOR_STARTUP_FAILED', 'ISOLATION_CONFIG', 'ASSERTION_FAILED',
  'UNEXPECTED_AUTHORIZATION_ERROR', 'TRANSACTION_ABORTED', 'NETWORK_UNAVAILABLE',
  'DEADLINE_EXCEEDED', 'UNCLASSIFIED_SAFE_FAILURE',
]);

export function safeResult(record) {
  if (!record || !ALL_BACKEND_CASES.includes(record.id) || !['PASS', 'FAIL'].includes(record.result)) {
    throw Error('INVALID_SUITE_REPORT');
  }
  return {id: record.id, result: record.result,
    category: SAFE_CATEGORIES.includes(record.category) ? record.category : undefined,
    rulesEnforcementVerified: false, securityRemediationVerified: false};
}

// Firebase CLI may add synthetic config to the child. Validate, then remove ONLY
// that known generated config; inherited credentials/proxies still fail closed.
export function backendEnvironment(input, interfaces, platform) {
  const env = {...input};
  if (env.FIREBASE_CONFIG) {
    let config;
    try { config = JSON.parse(env.FIREBASE_CONFIG); } catch { throw Error('ISOLATION_CONFIG'); }
    if (!config || config.projectId !== PROJECT ||
        Object.keys(config).some((key) => !['projectId', 'storageBucket'].includes(key)) ||
        (config.storageBucket !== undefined && config.storageBucket !== `${PROJECT}.appspot.com`)) {
      throw Error('ISOLATION_CONFIG');
    }
    delete env.FIREBASE_CONFIG;
  }
  assertIsolation(env, interfaces, platform);
  return env;
}

export async function expectAuthorizationFailure(operation, reason, code = 'permission-denied') {
  try {
    await operation();
  } catch (error) {
    if (error?.name === 'AuthorizationError' && error.code === code && error.reason === reason) return;
    throw Error('EXPECTED_AUTHORIZATION_DENIAL_NOT_PROVEN');
  }
  throw Error('UNEXPECTED_AUTHORIZATION_ALLOW');
}

export function safeCategory(error) {
  if (['EXPECTED_AUTHORIZATION_DENIAL_NOT_PROVEN', 'UNEXPECTED_AUTHORIZATION_ALLOW',
    'EMULATOR_STARTUP_FAILED', 'ISOLATION_CONFIG'].includes(error?.message)) return error.message;
  if (error?.name === 'AssertionError') return 'ASSERTION_FAILED';
  if (error?.name === 'AuthorizationError') return 'UNEXPECTED_AUTHORIZATION_ERROR';
  if (error?.code === 10) return 'TRANSACTION_ABORTED';
  if (error?.code === 14) return 'NETWORK_UNAVAILABLE';
  if (error?.code === 4) return 'DEADLINE_EXCEEDED';
  return 'UNCLASSIFIED_SAFE_FAILURE';
}

export function resultsCollector() {
  const results = new Map();
  let invalid = false;
  return {
    accept(record) {
      if (!record || !ALL_BACKEND_CASES.includes(record.id) ||
          !['PASS', 'FAIL'].includes(record.result) || results.has(record.id)) {
        invalid = true; return false;
      }
      results.set(record.id, record.result);
      return true;
    },
    summary() {
      return {suite: 'main-app-backend-admin-transactions', total: ALL_BACKEND_CASES.length,
        reported: results.size, passed: [...results.values()].filter((value) => value === 'PASS').length,
        failed: [...results.values()].filter((value) => value === 'FAIL').length,
        complete: !invalid && results.size === ALL_BACKEND_CASES.length,
        notImplemented: NOT_IMPLEMENTED, rulesEnforcementVerified: false,
        productionTokenAuthenticityVerified: false, securityRemediationVerified: false};
    },
  };
}
