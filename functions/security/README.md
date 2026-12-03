# Milestone 2: inactive main-app backend authorization

## Milestone 4B review (current, supersedes historical issuance notes below)

INACTIVE. The two-phase API now requires an exchanged SID/version-bound identity
AND an installation signature over the exact session/nonce/owner/key/generations/
deadline/action. Activation and cancellation proofs are distinct. No plain owner
identity plus guessed SID may activate. Pending leases never authorize operations.
The deadline is fixed at preparation; duplicate activation never extends it.

Minting occurs outside transactions with a durable per-session attempt fence.
Compensation cannot revoke active leases or remove a different reservation. A
failed remint after an earlier successful mint leaves those earlier credentials
usable for activation. Tokens are returned, never written to Firestore or logs.
Cancellation requires the key proof and deletes only its exact pending device
reservation, touching the shared registration lock. Activation rechecks purchased
capacity, subscription and generations before any write; a new pending device
cannot activate after subscription expiry. Legacy slots are not adopted/evicted.

Real-emulator verification is PREPARED, NOT EXECUTED. Original `complete()` remains
only for the historical inactive one-phase tests; NEVER export it as the new
production issuance path. Durable stale/fenced-operation recovery, native Keystore,
same-UID Flutter races and deployment/migration remain blockers. UID-only client
Rules are unchanged/insecure. Backend PASS does not protect direct client access.

This is actual backend module code, NOT activated production authorization.
`index.js`, existing callables, Rules, billing and Flutter do not import it.
There is no Firebase initialization, token minting, network listener or deployment.
No existing record is migrated or changed by adding these files.

## Dependency/identity boundary

`createOwnerAuthorization({db, auth, projectId, now})` requires trusted, explicitly
project-bound Firestore and Firebase Admin Auth dependencies. A future server adapter
must supply these, never deserialize dependencies from a client. The module does
not accept `request.data.uid`, roles, limits, generations, scope or device IDs.

`authenticate(idToken)` invokes the injected Admin Auth `verifyIdToken(token, true)`.
Only the factory's private WeakMap admits the resulting opaque handle. A decoded
claim object or forged UID is not a handle. All operations use that verified UID,
recheck token expiry and reread live owner, setup, role and authorization state.
The offline Auth fake proves API usage, NOT production JWT signature verification.

P-256 SPKI public keys must be canonical DER encoded as unpadded base64url. Proofs
are SHA-256 ECDSA canonical DER signatures. The signed JSON array contains a fixed
domain/version, trusted project ID, UID, action, operation, challenge, random nonce,
key fingerprint, both generations, target and server timestamps. Key fingerprints
are SHA-256 of canonical SPKI; new device IDs are derived `key_<fingerprint>`.
Private keys never reach the server. Hardware/non-exportable Android key provenance
is NOT established by a public-key signature; Keystore integration remains required.

## Records and atomic operations

All paths are below `users/{verifiedUid}` unless stated otherwise:

| Path | Purpose |
| --- | --- |
| `subscription/current` | Existing trusted subscription and purchased entitlement snapshot; never written here |
| `devices/{deviceId}` | Existing legacy slots counted unchanged; new key-bound slots add versioned `security` metadata |
| `internal/device_registration_lock` | Same existing lock/version, coordinates enrollment and removal |
| `security_state/current` | Server-owned owner authorization generation |
| `security_challenges/{randomId}` | Versioned 60-second action-separated nonce and public proof context |
| `security_operations/{operationId}` | Idempotency pointer; never rebound to another key/action/target |
| `security_sessions/{randomSid}` | Server-owned 15-minute lease, scope, expiry and generations |
| `security_device_revocations/{keyHash}` | Durable revoked-key tombstone; no automatic reenrollment |

These lifetimes are local implementation defaults, not activated production policy.
New security collections currently fall under the root Rules default denial; do
not move them under the library wildcard. Existing device writes stay server-only.

`begin` creates a challenge/operation but consumes NO device slot. `complete`
verifies the key, rereads authority and atomically consumes the challenge, records
one lease, and enrolls a device only if necessary/allowed. Random IDs are generated
outside retriable transaction callbacks. Every active-subscription issuance checks
the purchased device entitlement; no current plan-catalog lookup changes limits.
Legacy `maxDevices`/`deviceLimit` and canonical finite/explicit unlimited semantics
are preserved. Missing/malformed canonical data fails closed, never unlimited.

The existing shared registration lock and a transaction query of all existing
device documents serialize last-slot competition. Legacy documents consume their
existing slots and are never adopted by a supplied Android ID. Existing bound
keys receive a fresh lease without rewriting/registering the device again.
There is no pending reservation spanning external operations in this slice: all
enrollment/lease-record writes commit together, with no external token call.
Abandoned challenges expire without slot cleanup. Failed atomic writes consume
neither nonce nor slot. Completed retries return the same SID/deadline; they do
not extend it or repeat enrollment. Successful enrollment's `enrolled` flag becomes
false on retry; clients must treat it as diagnostic, not authority.

Revocation actions are signed and nonce-bound: revoke a same-key session, revoke
the current key/device (delete ONLY that slot, durable tombstone), or increment
the owner's generation to fence all existing leases/challenges. Retried reductions
do not delete another operation/device. Session revocation alone does not ban a
still-valid installation from proving possession and receiving a later lease;
permanent device revocation uses its tombstone. No admin recovery/key rotation or
legacy-slot transfer policy is implemented.

## Authorization scopes

- Active/trial, unexpired subscription + key proof + available/existing slot:
  `protected-write`.
- Expired subscription + already enrolled, live key proof: `protected-read-only`.
- Missing/inactive/expired subscription without an enrolled key: `renewal-only`,
  without enrolling a device or consuming a protected-device slot.
- Blocked/disabled/rejected/suspended, unknown status or missing/incomplete owner:
  denied. Active/approved and a legacy absent/empty status are accepted; other
  legitimate historical status values require explicit compatibility review.
- A `super_admins/{uid}` record uses the separate existing admin flow, not this
  owner issuer. Existing Super Admin routing/permissions are unchanged.

`authorize(handle, capability)` requires Firebase-verified claims
`sunehaAuthorizationVersion: 1`, `sunehaSessionId: <sid>`, AND matching live records.
Claims alone never grant access. It rechecks owner/device generations, revocation,
expiry, scope and current subscription. A write lease loses writes immediately
on authoritative subscription expiry but may retain permitted reads. A read-only
or recovery lease never promotes itself merely because payment completes.

`runAuthorized(handle, capability, serverOperation)` performs the same checks INSIDE
the protected Firestore transaction. The trusted callback must use its supplied
transaction/verified UID, read before writing, and perform no external I/O. A
separate `authorize()` followed by an unrelated write is not an atomic guard.
The callback is backend-owned code, never a function supplied by a network client.
Admin transactions bypass Rules; this backend guard does not protect client SDKs.

Trusted renewal must first be verified through existing Google Play ownership and
billing logic. Then a new key-proof operation rechecks subscription/limits and issues
a new protected lease. Old renewal claims remain renewal-only. Offline tests seed
the authoritative subscription change; they do NOT prove Google Play verification.

## Important implementation boundary / not ready to activate

Session issuance here means atomic server-owned LEASE RECORD issuance, not a usable
Firebase custom token. Token mint/exchange/activation and mint-failure recovery
are deliberately not implemented or exported. Do not call `complete()` from
production until that protocol is finalized: mint failure after a successful
transaction would otherwise leave an enrolled slot/lease record awaiting recovery.
An idempotent retry can reuse the record, but that is not a verified token pipeline.

No Rules integration, callable adapter/exports, Flutter routing, Keystore bridge,
renewal-only listeners or native same-UID lifecycle handling is activated. Therefore
existing expired-owner renewal and known client Rules authorization gaps remain.
Existing old device-management paths must be included in the eventual migration;
they cannot remain an unreviewed alternative authorization boundary.

Before activation, real demo Firebase integration must verify Admin transaction
query/lock behavior alongside existing registration/removal, session replay and
generation conflicts, and actual Firebase Auth token compatibility. The in-memory
MVCC tests are NOT real Firestore concurrency tests. Add synthetic Rules tests for
every real path/overlapping grant; Storage needs its separate lookup-budget design.
Do not expose the new session records through a broad owner read/write grant.

Rate limits, durable expired challenge/session cleanup, recovery/step-up policy,
legacy migration at full device capacity, token issuance/rotation overlap and
sign-out-all reauthentication policy remain launch blockers. Bearer-token theft,
cached data and existing download-token URLs remain explicit security limitations.

## Safe offline checks

From `functions`:

    node --max-old-space-size=96 --test test/owner_authorization.test.js
    node node_modules/eslint/bin/eslint.js security/*.js test/helpers/security_memory_store.js test/owner_authorization.test.js

No test in this new suite imports/initializes Firebase or contacts a network.
Only generated ephemeral synthetic keys/accounts and an optimistic memory store
are used. Run existing Flutter/isolation/backend regressions separately.
Do not deploy, export callables, start emulators/Docker on a low-memory host, or
change Rules until separately tested migration and integration work is complete.
