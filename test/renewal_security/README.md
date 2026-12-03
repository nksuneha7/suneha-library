# Main-app renewal authorization: Milestone 1 only

NOT a subscription-renewal fix. Production enforcement is unchanged.
No previous prototype is imported or modified. No deployment is authorized.

This suite explicitly loads the actual root Firestore and Storage Rules. It does
not use the default Firebase configuration, project alias, application credentials,
production functions entrypoint, real users or billing APIs. Its only project is
`demo-suneha-main-renewal`. The fixture bypass is used only to seed synthetic data;
all assertions use client SDKs subject to Rules, not Admin SDK reads.

## Lightweight offline verification (no downloads or Firebase access)

    node --max-old-space-size=64 --test test/renewal_security/offline.test.mjs

## Integration: NOT EXECUTED / NOT VERIFIED

Do not run on this low-memory PC. The latest preflight found 501 MiB available,
below the existing 1536 MiB local safety threshold. Preparing a Docker image is
also heavy: leave it to a separately approved machine/runner with sufficient RAM
and disk. No GitHub workflow, upload or remote execution is included/authorized.

On an approved clean Linux/Docker machine, from the app repository root:

    docker build -f test/renewal_security/Dockerfile -t suneha-renewal-tests .
    docker run --rm --network=none --read-only --cap-drop=ALL --security-opt=no-new-privileges --pids-limit=256 --memory=3g --tmpfs /tmp:rw,nosuid,nodev,size=512m suneha-renewal-tests

Do not mount host paths, credentials, a Docker socket, or host networking. Do not
publish ports or pass host environment variables. Docker-specific deny-by-default
context includes only Rules/config/test modules: no application credentials or
functions. Dependencies and emulator JARs prepare before isolated test execution.
Images/transitive dependencies are NOT supply-chain attested; tags are not digest
pinned. Audit/prebuild before cloud execution. No install was performed locally.

The runner rejects non-Linux/host execution, non-loopback interfaces, wrong project
IDs/endpoints and credential/proxy environment variables before starting Firebase.
It uses an explicit config, explicit project, fresh writable temporary HOME and
no outbound network. Raw emulator/SDK diagnostics are withheld. Host/container
integrity remains a trusted test-infrastructure assumption, not a production
security guarantee. Auth uses a real local readiness request; Rules tests here use
synthetic mocked-auth contexts, NOT actual login/token-exchange/native persistence.

## Twelve prepared cases and honest status

Seven CONTROL cases preserve current behavior: plan/subscription reads, active and
expired owner reads with an existing synthetic device document, cross-owner and
anonymous Firestore denials, cross-owner Storage denial.

Five TARGET cases demand denial for a missing-device student's read, room read,
search-index read, authenticated photo byte read, and post-renewal student read
without device authorization. These are expected to FAIL against current Rules.
They are not skipped, relabelled PASS, or claimed as remediation. Network/fixture
errors cannot count as permission denial. No integration result exists yet.

CONTROL device documents do not prove possession of a cryptographic key. Billing
verification, concurrency, all other business paths and native compatibility are
NOT covered by these twelve cases. Do not claim complete security from this suite.

## Why Milestones 2-6 are not activated

Native Android currently has no installation-key MethodChannel. The B3 prototype
uses synthetic admission, lacks expired-owner recovery and native persistence, and
its 32 real-emulator cases remain unexecuted. UID-only lifecycle changes cannot
coordinate same-UID authorization sessions safely without additional integration.

Legacy devices have no stored public-key proof. A caller-supplied existing device
ID cannot establish ownership of that installation. Preserve all legacy records
and counts; never silently bind a new key to an old ID. Migration needs a defined
step-up/recovery procedure for existing owners already at their device limit.

Next dependencies: verify B3 issuance on emulators, implement/test Keystore proof,
define legacy enrollment recovery, add real owner/session authorization and
renewal-only permission matrix, enforce every overlapping Rules/callable grant,
then integrate same-UID Flutter callbacks and renewal listener isolation. Required
native tests: callback ordering and process-death/persistence/logout races.

Deployment order requires separate approval and tests: compatible non-enforcing
backend support, compatible app/migration verification, then coordinated Rules and
callable enforcement. Do not relax Rules to roll back a client failure. Once
enforced, incompatible clients fail closed; restoring UID-only access is a security
rollback, not a safe availability fix. No existing device/user/data is deleted.

Session bearer-token theft, already downloaded/offline-cached data and existing
download-token URLs require explicit limitations/media policy. Rules cannot erase
downloaded content or make an existing public token URL private retroactively.
