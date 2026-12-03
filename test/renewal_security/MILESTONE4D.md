# Milestone 4D — verification preparation, runtime stays disabled

## Scope and exact changes

No application runtime, backend authorization module, root Rules, default Firebase
configuration, previous prototype or cloud workspace is changed in this milestone.
Both disabled runtime paths remain disabled. No deploy, build, commit, push, cloud
execution, real billing, or production Firebase request is authorized/performed.

Modified existing files:

1. `test/screens/device_login_diagnostic_flow_test.dart`
2. `test/services/owner_authorization_session_test.dart`
3. `test/screens/owner_authorization_gate_test.dart`
4. `test/renewal_security/session-candidate-rules.mjs`
5. `test/renewal_security/session-candidate.integration.mjs`

New files:

6. `test/renewal_security/candidate-cloud.mjs`
7. `test/renewal_security/candidate-cloud.offline.test.mjs`
8. `test/renewal_security/candidate-run.mjs`
9. `test/renewal_security/Dockerfile.candidate`
10. `test/renewal_security/Dockerfile.candidate.dockerignore`
11. `.github/workflows/main-renewal-candidate.yml`
12. `test/renewal_security/MILESTONE4D.md`

## Flutter regression: outdated diagnostic assertion

The diagnostic test constructed an **expired**, never-yet-validated owner. A first
`unavailable` failure set `_initialValidationFailed`. DeviceRevocationGate's build
explicitly renders Retry without mounting its protected child for that state.
The old diagnostic assertion expected `Owner app`, contradicting this intentional
fail-closed behavior and the existing revocation-gate regression tests.

Only the diagnostic test is corrected. It now requires protected child absence,
Retry presence, no sign-out, one validation call, and then a second successful
validation after tapping Retry before the protected child can appear. Missing and
unauthenticated-device assertions and diagnostic privacy assertions remain intact.
The application gate is unchanged; no security failure was converted to a gap/PASS.

New fake-transport tests cover same-UID/different-session response denial, late
validation after logout invalidation, pending-session restore without enrollment,
stale same-UID restore and no protected widget construction before the live check.
These do NOT prove native Firebase callback or Android persistence behavior.

## Firestore candidate

The real-schema generator retains all current validators. Each security-sensitive
source replacement must match exactly once, failing closed on source drift. The
candidate is loaded explicitly by initializeTestEnvironment, not deployed and not
referenced by the application's firebase.json. Root Rules hashes are audited.

**262 mocked-auth CLIENT Rules cases PREPARED, NOT EXECUTED:**

- Original 12 candidate IDs preserved, plus 250 additional cases.
- Active and expired-authorized owners: read/list positive controls across six
  collections; active seat/room update positives and expired update denials.
- Plain UID, renewal-only, missing device, revoked session, pending session,
  expired lease and cross-owner: get/list/create/update/delete denial matrix for
  students, seats, rooms, fee_transactions, expenses and student_search_index.
- Revoked session, device generation, tombstone, owner generation and blocked owner.
- Anonymous protected reads; ordinary owner global-payment denial.
- Renewal plans/current subscription allowed; library denied; renewed subscription
  without activated device still denied. Existing billing backend is not simulated
  as successful purchase or claimed covered by these Rules tests.

Negative tests require exact permission-denied. Unexpected allow, wrong error,
network/cancellation, fixture/startup failure and incomplete execution cannot pass.
Only synthetic fixture setup bypasses Rules. Positive client operations do not.

These are authorization-boundary tests, NOT exhaustive business-validator, batch,
getAfter budget, full Auth-to-Rules or native login verification. Complex student
fee-save transactions, reservations, query shapes and lookup budgets still need
additional integration controls before enforcement. Super Admin routing is unchanged
but its full candidate compatibility still needs integration coverage. Bootstrap
and trusted security_state record creation remain migration dependencies.

## Storage: BLOCKED, no insecure fallback or speculative candidate

Current Storage authorization is UID-only for both student-photo variants and
default-library branding. A plain authenticated owner can therefore still request
these objects without a live device session. This existing gap is NOT fixed.

Current backend checks require owner/status, session, security generation, device,
revocation tombstone and subscription state. Reading only session + device misses
owner generation/blocking; reading only session + owner misses device removal.
Current device removal does not revoke every session record. Claims or expiring
cached scope alone cannot replace these live checks.

Storage Rules permit at most two Firestore document lookups. No candidate Storage
grant is added because its required live update protocol does not yet exist.
Mocking a projection in fixtures would not validate that protocol.

Two possible designs need separate approval and real backend concurrency tests:

1. Private object namespace + authenticated media gateway. Each operation uses the
   actual backend runAuthorized guard before Admin Storage I/O. Direct SDK access
   is denied. This changes upload/download integration; Admin I/O bypasses Rules
   and must not be confused with client Rules enforcement.
2. Two-document live projection: owner authority head plus session/media lease.
   Must first impose an approved bounded session manifest per device and atomically
   update/revoke every live projected lease on device removal/rotation. Owner head
   must immediately fence blocks, generations and write eligibility. All legacy
   removal/admin/billing paths must participate before any projection can grant.
   Existing code has neither bounded fanout nor the required writers; a TTL/fanout
   promise alone is insufficient. Stale/missing projections must deny.

Required real Storage matrix, **BLOCKED / NOT EXECUTED** until a design is approved:
student_photos and students/profile paths, branding logo, new JPEG upload, SDK byte
read, replacement to new filename, same-path overwrite policy, metadata, deletion,
size/type/name validation, cross-owner/anonymous, readonly writes, pending/expired/
revoked sessions, missing/revoked devices, owner block/generation, renewal before
activation, overlapping matches, deletion/rotation race, genuine denial error and
unchanged bytes after denied overwrite. Preserve existing branding behavior and
the separately validated immutable-photo contract, not silently change root Rules.

Download-token URLs are bearer access outside authenticated SDK Rules evaluation.
Cached URLs/bytes are not revoked by new device Rules. Inventory and invalidate
existing tokens or migrate object references through an explicitly approved plan;
do not use token URLs as proof of Rules authorization. No tokens/objects are read
or modified in this milestone.

References: [Storage Rules conditions](https://firebase.google.com/docs/storage/security/rules-conditions)
and [getDownloadURL reference](https://firebase.google.com/docs/reference/js/storage#getdownloadurl).
Integration testing remains mandatory.

## Legacy-device migration contract (strategy only)

- Classify existing device docs without verified key security as LEGACY, separate
  from KEY_BOUND. Do not trust a client migration flag or client Android ID.
- Android-ID possession is not cryptographic proof of the old installation. The
  current UID-only legacy session cannot prove secure same-install migration.
- Require an independently trusted existing installation approval or an explicit
  verified recovery/admin approval binding UID + old slot + new public-key hash +
  nonce + generation + expiry. Password authentication alone must not silently
  adopt a full legacy slot. Approval channel/step-up policy needs owner approval.
- Use the existing device_registration_lock. Atomically validate approval and
  ownership, consume once, replace ONLY the explicitly approved legacy slot, bind
  key, preserve purchased/grandfathered device capacity and fence old sessions.
  Never double-count, evict another slot, or automatically adopt missing/revoked
  registrations. Expired owners without this proof remain renewal-only.
- Retry uses the same durable operation ID; competing migrations have one winner.
  Cancellation removes only its pending reservation. Key loss/reinstall is a new
  recovery, not proof of the old device. No automatic migration is implemented.

## Auth/restart/logout blockers

The existing AuthGate listens to authStateChanges and its role/session cache is
UID-based; same-UID custom exchange may not emit a new UID event. The disabled
protocol separately checks session claims and activation. Normal signOut can remove
the legacy current device; verification abort uses raw Auth sign-out instead.
Do not substitute normal device-removing logout in pending-login cancellation.

The new fake tests verify coordinator epoch fencing only. A Firebase exchange
already in flight can race another login/logout in the native SDK; durable
operation journaling, pending-slot cleanup, same-UID idTokenChanges reconciliation,
process interruption and error propagation still require native tests and further
coordinated implementation. No native behavior is declared verified.

## Cloud execution preparation

Separate manual/private **Firestore-only** workflow, inside the existing main-app
test infrastructure. Exact **13-file sanitized upload allowlist** is exported by
candidate-cloud.mjs. It rejects extra upload files and root Rules hash changes.
Do not upload the main application, firebase.json, credentials or .firebaserc.

Dependencies (existing tool versions) and Java21/Firestore artifact are prepared
before execution. Runtime is non-root/read-only/network=none, explicit demo project
demo-suneha-main-renewal, fixed loopback ports, no host mounts/ports/secrets. CLI uses
ephemeral writable demo config. Both Auth HTTP and genuine Firestore permission
denial must respond before tests. Candidate Rules load errors abort. Fixed IDs and
allowlisted categories only; raw SDK/CLI output is withheld. Duplicate, unknown,
missing, skipped or failing results fail the run. No gap PASS claims remediation.

Dependency preparation still contacts public registries and base images (not
production Firebase); transitive dependencies/images are not fully content-pinned.
Docker build/startup and actual Rules compilation have NOT been run. Prepared is
not executed or proven. Stage this exact package and audit it under separate
approval before uploading/executing. No prior cloud package/workflow is changed.

Original 53 backend emulator cases and 12 historical current-Rules cases remain
unchanged, with their known gaps. No known-current-gap case is remediated here.
Complete expired-owner renewal remains BLOCKED on Storage/callable authorization,
legacy migration, durable recovery, bootstrap, native races and emulator verification.

## Actual local results

- Focused Flutter regressions: **73 PASS, 0 FAIL**. Includes the formerly failing
  diagnostic case, all 26 prior new tests, five new race/widget cases, and the
  selected existing explicit-login/revocation/diagnostic tests. Synthetic fakes only.
- Actual backend offline unit suites: **105 PASS, 0 FAIL** (no backend source changed).
- Isolation/candidate/cloud offline suites: **142 PASS, 0 FAIL**.
- Five changed/new JavaScript modules: syntax checks **PASS**.
- Workflow YAML parsed; manual-only/private/minimal permissions assertions **PASS**.
- Targeted Flutter analyzer: **PASS, No issues found** after one style-only brace
  correction in the changed fake transport. `git diff --check`: **PASS**.
- Root Rules SHA-256 and unrelated-source preservation checks **PASS**; initial
  925-file inventory retained, with only the documented existing-file edits.
- Candidate Firestore integration: **262 PREPARED, NOT EXECUTED**. No compiled-Rules
  or emulator PASS is claimed. Storage integration: **BLOCKED**, no candidate grant.
- First memory sample: **346 MiB** free. No local emulator/Docker launch.
- Full cloud build, native Flutter auth callbacks/persistence and upload inventory
  on a separately staged package: **NOT EXECUTED**. Exact 13-path manifest and
  source audit prepared; main application is explicitly rejected as an upload.
