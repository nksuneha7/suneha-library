// SOURCE-ONLY candidate: current root Rules and historical cases stay unchanged.
// Not referenced by firebase.json or any deployment/runtime configuration.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';

export function candidateFirestoreRules() {
  let rules = readFileSync(new URL('../../firestore.rules', import.meta.url), 'utf8').replace(/\r\n/g, '\n');
  const old = 'return isOwner(uid) && isAccountNotBlocked(uid);';
  assert.equal(rules.split(old).length, 2, 'Unexpected source contract');
  rules = rules.replace(old, `return isOwner(uid) && isAccountNotBlocked(uid) && sessionAccess(uid, true)
        && (request.method in ['get', 'list'] || sessionWrite(uid));`);
  const helpers = `
    // Candidate requires server-owned security_state/current to exist.
    // No UID-only fallback, no client enrollment, no legacy slot adoption.
    function sessionAccess(uid, protectedAccess) {
      let sid = request.auth.token.get('sunehaSessionId', '');
      let session = get(/databases/$(database)/documents/users/$(uid)/security_sessions/$(sid)).data;
      let state = get(/databases/$(database)/documents/users/$(uid)/security_state/current).data;
      let owner = get(/databases/$(database)/documents/users/$(uid)).data;
      return isOwner(uid)
        && request.auth.token.get('sunehaAuthorizationVersion', 0) == 1
        && session.schemaVersion == 1 && session.phase == 'two-phase'
        && session.id == sid && session.ownerUid == uid
        && session.state == 'active' && session.tokenReady == true
        && session.issuedAt <= request.time && session.expiresAt > request.time
        && session.expiresAt <= session.issuedAt + duration.value(15, 'm')
        && state.schemaVersion == 1 && state.generation == session.ownerGeneration
        && owner.isLibrarySetupComplete == true
        && owner.get('status', '') in ['', 'active', 'approved']
        && !exists(/databases/$(database)/documents/users/$(uid)/security_device_revocations/$(session.keyHash))
        && session.scope in ['renewal-only', 'protected-read-only', 'protected-write']
        && (!protectedAccess || (session.scope != 'renewal-only' && liveSessionDevice(uid, session)));
    }
    function liveSessionDevice(uid, session) {
      let device = get(/databases/$(database)/documents/users/$(uid)/devices/$(session.deviceId)).data;
      let subscription = get(/databases/$(database)/documents/users/$(uid)/subscription/current).data;
      return device.ownerUid == uid && device.security.schemaVersion == 1
        && device.security.state == 'active'
        && device.security.keyHash == session.keyHash
        && device.security.generation == session.deviceGeneration
        && subscription.status in ['active', 'trial', 'expired']
        && subscription.endDate is timestamp;
    }
    function sessionWrite(uid) {
      let sid = request.auth.token.get('sunehaSessionId', '');
      return sessionAccess(uid, true)
        && get(/databases/$(database)/documents/users/$(uid)/security_sessions/$(sid)).data.scope == 'protected-write';
    }
`;
  const replaceOnce = (before, after) => {
    assert.equal(rules.split(before).length, 2, 'Unexpected source contract');
    rules = rules.replace(before, after);
  };
  replaceOnce('    function isSuperAdmin() {', `${helpers}\n    function isSuperAdmin() {`);
  replaceOnce('return existsAfter(/databases/$(database)/documents/users/$(uid)/subscription/current)',
      'return sessionWrite(uid) && existsAfter(/databases/$(database)/documents/users/$(uid)/subscription/current)');
  replaceOnce("allow read: if isSuperAdmin() || (request.auth != null && isUnblockedOwner(request.auth.uid));",
      "allow read: if isSuperAdmin() || (request.auth != null && sessionAccess(request.auth.uid, false));");
  replaceOnce("match /subscription/{docId} {\n        allow read: if isUnblockedOwner(uid) || isSuperAdmin();",
      "match /subscription/{docId} {\n        allow read: if (docId == 'current' && sessionAccess(uid, false)) || isSuperAdmin();");
  // Source files may use CRLF. Fail closed if the narrow renewal exception did
  // not match; never silently test a different Rules candidate.
  assert.match(rules, /docId == 'current' && sessionAccess\(uid, false\)/);
  assert.match(rules, /return sessionWrite\(uid\) && existsAfter/);
  return rules;
}
