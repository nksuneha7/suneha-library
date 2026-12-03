# Milestone 4C — disabled integration slice, NOT runtime remediation

The new Dart gate is a literal `false`, not remote configuration or a build
define. The new backend adapter is default-disabled and is NOT exported by
`functions/index.js`. Current `firebase.json`, Firestore Rules, Storage Rules,
billing code, subscriptions, and existing device callables are unchanged.

## Locally implemented

- Existing explicit-login coordinator owns registration, durable pending intent,
  error/sign-out behavior and retries. The disabled registration branch uses the
  actual begin -> signed issue -> same-UID custom exchange -> forced claim refresh
  -> signed activation -> live authorize protocol; it does not use historical
  one-phase `complete()`.
- Session state blocks protected builders before activation, on failures, stale
  completion, expired leases and invalid UID. Reopen uses authorize only, without
  enrolling/minting. Same UID alone never means same authorization session.
- Android channel prepares non-exportable P-256/SHA-256 Android Keystore proof
  (API 23+), canonical SPKI/public key and DER signature. No Android ID, signing
  certificate, private-key export or software fallback. No key is created merely
  by opening the existing app.
- Recovery widget does not mount MainNavigation, OwnerProfileRepository, library
  streams or Dashboard. Plans use the existing Play flow. Returning from billing
  grants nothing: another signed backend enrollment/activation is required.
- Backend adapter derives identity through the real authorization factory, never
  input UID/claims. It exposes no trusted business callback to clients. Authorize
  responses now include the server lease expiry, an additive response field.
- Source-only Firestore candidate is generated from the real schema. It fences
  the common owner helper (including overlapping library grants), keeps business
  validators/Super Admin handling, and separately allows plans/current-subscription
  reads for activated renewal-only sessions. No UID fallback grants library access.

## Security blockers — do not enable either runtime gate

1. **Rules migration is not complete.** Root Rules remain UID-based. Current
   backend callables are not all session-guarded. Ordinary Firebase tokens still
   reach existing protected paths. The new adapter does not secure old endpoints.
2. **Storage candidate is deliberately NOT implemented/activated.** Backend
   authorization needs owner state/generation, session, device and tombstone.
   Directly translating these checks exceeds Storage's two Firestore-document
   lookup budget. A server-owned live authorization projection and atomic update
   protocol across owner blocks/device removal/session revocation/billing changes
   must be designed and tested first. A cached claim, missing record, or stale
   projection must never grant access. Download-token URLs and already downloaded
   bytes remain separately non-revocable through Rules alone.
3. **Legacy devices:** enrollment counts all existing slots and never adopts an
   Android ID based only on client input. Keystore identity is different from the
   legacy validator's Android/install ID. The existing revocation/device gates
   remain in the protected subtree; coordinate verified key enrollment/migration
   before enablement, otherwise they may correctly deny the new key session.
4. **Native/auth races NOT VERIFIED:** Android Keystore behavior, reinstall/key
   loss, same-UID authStateChanges/idTokenChanges ordering, overlapping login or
   logout during custom exchange, token persistence and interrupted process must
   pass Flutter/Android integration tests. Unit fakes do not prove these properties.
   Hardware-backed key attestation is not provided or claimed; Keystore API
   non-exportability is not proof that every device has hardware-backed storage.
5. **Interrupted issuance recovery not complete:** existing pending intent is
   durable, but a challenge/operation retry journal and durable pending-reservation
   cleanup are not implemented. An interrupted mint/lost response can leave a
   reserved slot. Do not retry with a new key or delete another operation's slot.
6. **Candidate Rules NOT VERIFIED:** 12 additional mocked-auth CLIENT cases are
   prepared separately from 53 existing backend and 12 historical Rules cases.
   Rules compilation, real Auth-to-Rules, queries, writes, getAfter transaction
   budgets, full business compatibility and bootstrap need emulator verification.
   Candidate requires a trusted security_state/current record; backend's legacy
   default generation-zero alone does not create it. No automatic migration exists.
7. **Renewal allowlist incomplete:** check coupon/trusted-time/plan resource access,
   billing callable authorization and post-renewal device-limit UI. No real purchase
   was made. Successful backend tests are not proof of end-to-end renewal security.

## Testing and next boundary

New Dart tests use only a synthetic transport; old Flutter regression tests use
their existing fakes. Backend unit tests are separate from emulator transactions.
The source manifest was refreshed for the additive lease-expiry response; the
53 original emulator IDs/assertions and 12 historical Rules cases are unchanged.
No previous cloud/prototype workspace was edited.

The whole renewal flow is **NOT yet end-to-end testable** in the existing isolated
cloud package: it lacks native Flutter execution, the new runtime transport,
candidate Rules loading and a verified Storage authorization projection. Prepare
these separately, audit exact upload inventory, and obtain cloud execution approval.
Do not upload the main application or production configuration.

Safe next task: resolve the Storage projection/revocation and legacy enrollment
contracts, then implement and verify a strictly demo-only callable/Rules integration
runner. Retain both disabled gates until native race tests and migration tests pass.

## Exact changed-file inventory

Modified existing files (pre-existing edits retained):

- `android/app/src/main/kotlin/com/sunehalibrary/app/MainActivity.kt`
- `lib/screens/auth_gate.dart`
- `lib/services/auth_service.dart`
- `functions/security/owner_authorization.js` (additive lease-expiry response only)
- `test/renewal_security/backend-sources.json` (updated matching source digest)

New files:

- `android/app/src/main/kotlin/com/sunehalibrary/app/InstallationProofChannel.kt`
- `lib/services/owner_authorization_session.dart`
- `lib/services/firebase_owner_session_transport.dart`
- `lib/screens/owner_authorization_gate.dart`
- `functions/security/session_runtime_adapter.js`
- `functions/test/session_runtime_adapter.test.js`
- `test/services/owner_authorization_session_test.dart`
- `test/screens/owner_authorization_gate_test.dart`
- `test/renewal_security/session-candidate-rules.mjs`
- `test/renewal_security/session-candidate.integration.mjs`
- `test/renewal_security/session-candidate.offline.test.mjs`
- `test/renewal_security/MILESTONE4C.md`

## Actual local verification

- New Flutter protocol/widget tests: **26 PASS, 0 FAIL** (synthetic fakes only).
- Wider Flutter run before the last two added cases: **65 PASS, 1 FAIL**.
  This comprises 24 new tests plus 41 passing existing tests and one existing
  diagnostic failure: `network validation is identifiable without changing
  handling`, in `device_login_diagnostic_flow_test.dart:80`, expects `Owner app`
  during the expired owner's initial network error. The existing gate instead
  deliberately shows Retry. Both that test and DeviceRevocationGate are unchanged.
  No assertion was weakened to hide this mismatch.
- Backend unit tests: **105 PASS, 0 FAIL** (95 actual-module + 10 adapter tests).
- Isolation/source-candidate offline tests: **107 PASS, 0 FAIL**.
- Six JavaScript syntax checks and targeted adapter ESLint checks: **PASS**.
- Targeted Flutter analyzer: **PASS, No issues found** after correcting the ten
  initial style-only diagnostics in new files.
- New-file secret, absolute-path and production-identifier scans: **PASS**.
- `git diff --check`: **PASS**; existing LF/CRLF warnings are not test failures.
- Original 913-file inventory preserved. Unrelated contents match the initial
  SHA-256 aggregate, allowing only the five documented changes above. The 53-case
  backend integration file and historical 12-case Rules file also byte-match the
  preserved cloud workspace.
- Twelve new Rules cases: **PREPARED, NOT EXECUTED**. Original 53 backend and 12
  historical Rules cases were preserved, not rerun locally.
- Available memory observed around **430 MiB**; no emulator/Docker was started.
- No production access, deployment, build, commit, push, or cloud execution.
