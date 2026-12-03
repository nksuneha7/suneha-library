# Milestone 3: actual backend emulator test preparation

## Milestone 4B current status

The reported historical cloud baseline is run 38891927710: 32/32 PASS. Its 32
assertion bodies are preserved. This update adds 21 separately identified M4 cases
(53 total prepared) against the ACTUAL updated main-app modules. New cases are
PREPARED / NOT EXECUTED; no cloud run or production readiness is claimed.

Review confirmed potential P0 activation-boundary defects in inactive 4A code:
plain owner authentication could activate by SID without installation proof, and
pending cancellation/compensation was not bound to an exact reservation/attempt.
Local corrections require session-bound token identity plus key proof, action-
separate activation/cancellation payloads, durable mint fences, exact reservation
cleanup, stable lease deadlines and live capacity/subscription rechecks.
Failure after a previous successful mint cannot discard its usable credentials;
active devices are never removed by late mint compensation. Tokens are not stored.

The new tests cover pending denial, actual Admin SDK emulator token creation and
exchange, duplicate/concurrent activation, mint failure, lost responses, pending
expiry, owner/device generations, cross-owner/key rejection, refreshed revoked
tokens, cancellation/activation and pending-slot races. Admin's emulator signer
uses unsigned tokens: this does NOT verify production signed-token authenticity.
The original 12 Rules tests/expectations remain unchanged and separate. Existing
UID-only client Rules remain insecure; backend PASS cannot prove client protection.

The existing cloud workspace retains its successful startup diagnostics and demo
CLI-environment validation. No workflow permissions/network isolation change.
Its 18-file allowlist remains unchanged. Main and cloud harness diagnostics need
not be byte-identical; actual authorization module hashes MUST be identical.

Explicit pending cancellation is implemented in inactive code. Automated durable
cleanup, mint-worker crash takeover, production signer/IAM verification, native
key/persistence/callback compatibility, secure legacy full-capacity migration and
Firestore/Storage enforcement remain blockers. The historical direct `complete()`
helper is not an approved new production callable. Do not activate either path.
Milestone 4B remains incomplete until real emulator tests execute after approval.

STATUS: 32 real Auth/Firestore cases PREPARED, NOT EXECUTED, NOT VERIFIED.
The resource preflight found 340 MiB free RAM; no local emulator or Docker execution.
No runtime callable, application authorization module, Rules or Flutter file changes.

The existing main-app isolation setup is extended in place, not a standalone service
or a copy of the authorization implementation. `backend-sources.json` pins the exact
three actual source module hashes. `backend.integration.mjs` imports those files
directly. It never imports the memory store or real `functions/index.js`.

## Prepared integration coverage

32 fixed unique IDs cover password identity, invalid identity/handles, active/trial
enrollment, begin retries, concurrent nonce consumption, lost-response retries,
independent Admin clients competing for the last slot, legacy device preservation,
wrong key/owner, challenge expiry/abandonment, owner/device generations, revocation,
lease expiry, expired known-device reads, renewal-only denial, trusted renewal and
device limits, protected transaction checks and revocation/write ordering, custom
emulator exchange/UID, refresh after revocation, blocked owner and admin separation.

The real Firestore transaction/race tests use two distinct Admin SDK applications
and clients. Last-slot competition requires exactly one successful enrollment and
one exact `AuthorizationError/resource-exhausted/device-limit`; aborted/network
transactions do not count as a security denial. The write/revocation race accepts
either valid serial ordering, but no write after a completed revocation can pass.
It does not artificially mutate a locked document from inside its own transaction.

Fixture-only Admin writes create synthetic accounts/owner/subscription records.
Assertions invoke the actual service with real project-bound Admin Firestore/Auth.
Admin bypasses Rules; backend guard tests are NOT client Rules enforcement tests.
All original twelve client Rules cases and expectations are preserved untouched.
Those cases are NOT run by this backend-only workflow; current gaps remain open.

Auth uses synthetic Email/Password REST login to the exact local Auth Emulator,
then the actual service's Admin `verifyIdToken(token, true)` path. Test-only unsigned
custom tokens exchange through that same local emulator to attach synthetic session
claims to the original UID. They are not minted by the application module, not
owner-wide custom-claim flags, and do not prove production token authenticity.
Forged emulator tokens cannot establish production anti-forgery guarantees.
No real phone/password callable or native Flutter login is tested by this suite.

Expiry uses the module's injected server clock with real stored Firestore Timestamp
values; it does not wait fifteen minutes or claim Firestore TTL deletion coverage.
The abandonment case proves an expired unused challenge consumes/releases no device
slot and does not remove another operation's device. Explicit cancellation API and
durable stale-record cleanup do not exist and are reported NOT IMPLEMENTED, not PASS.

## Safe local offline checks

    node --max-old-space-size=96 --test test/renewal_security/offline.test.mjs test/renewal_security/backend.offline.test.mjs
    node test/renewal_security/backend-audit.mjs

The audit in the full main project checks only the explicit approved files/source
hashes. `--upload` additionally requires EXACTLY the 18 listed files and rejects
the main app, Firebase config, credentials and all additional files. Do not upload
this entire application repository. No staging directory, repository, upload,
commit, push or cloud execution is performed by this preparation.

Before separately approved cloud execution, prepare an explicitly audited sanitized
package of `UPLOAD_FILES` in `backend-audit.mjs`, preserving relative paths. Verify
the destination is PRIVATE. The prepared manual-only workflow rejects extras before
building. It prepares pinned Admin/tool dependencies and Java 21/Firestore JARs
online, then runs only Auth/Firestore inside a non-root, read-only, network-none
container with no host mounts/credentials/ports and a fresh temporary HOME. Image
source stays read-only; CLI logs use an ephemeral writable directory containing
only the explicit demo config and exact Rules. Auth HTTP and Firestore denial
readiness are probed rather than inferred from a startup banner. Image
tags/transitive dependencies are not digest/lockfile pinned or supply-chain attested;
review/prebuild before approval. Runtime has a twelve-minute kill limit and workflow
has a twenty-five-minute limit. No raw SDK/CLI responses or tokens are forwarded.

CLI-generated FIREBASE_CONFIG is removed only after strict exact-demo validation;
all inherited credentials/proxies and nonlocal endpoints remain forbidden. Unknown
CLI-generated fields fail closed and need inspection, not an isolation bypass.
No storage emulator starts in this backend-only job. Its exact localhost host value
remains reserved by the shared isolation contract; no Storage request is made.

## Next session activation slice: requirements, NOT implementation

1. Introduce versioned pending issuance/lease state. Pending must never grant client
   access. Reserve capacity atomically across BOTH legacy and new enrollment paths;
   do not add an uncoordinated second counter/reservation state machine.
2. Bind operation, UID, key proof, random SID, generations, scope and fixed deadline
   before minting. Claim an issuance worker/fence transactionally. Mint outside all
   retry callbacks through a trusted injected Admin `createCustomToken` signer.
3. Activation must recheck owner/status/setup, trusted subscription, key/device and
   owner generations, pending deadline, reservation ownership and purchased limits.
   Return protected credentials only after successful fenced activation.
4. Mint failure/activation failure must revoke pending authorization and release
   ONLY that operation's pending capacity. A crash must remain fail-closed until a
   durable/idempotent recovery worker or safe expiry process resolves it.
5. Lost responses reuse the SAME SID/deadline; never extend a lease/enroll twice.
   Retried minting, if permitted, must not create a second activated lease. Define
   what happens to already minted but never delivered tokens before enabling this.
6. Preserve Firebase UID and provider links. Add explicit session/generation state
   alongside UID and idTokenChanges; same-UID callbacks cannot imply completion.
   Required native tests: callback ordering and process-death/persistence/logout
   races, including phone custom-token chaining and password reauthentication.
7. Renewal-only access must have live server enforcement before Flutter recovery
   navigation opens. Preserve genuine expired authorized-device read-only scope.
   Trusted billing success refreshes subscription but cannot promote an old recovery
   lease. New proof, limit check, activation and validated token must precede mounting
   protected listeners. Billing failure remains recovery-only.
8. Legacy full-slot migration, Keystore proof, protected callable guards, Firestore
   overlapping matches and Storage lookup budgets remain separate required work.

No production signed-token minting/activation, cleanup service, Rules enforcement,
Flutter recovery or device migration is activated. Existing expired-owner renewal
is still not fixed at runtime. Download-token URLs, bearer-token theft and offline
cached data remain limitations. Cloud PASS alone would not prove native behavior
or production readiness. Separate execution approval is still required.
