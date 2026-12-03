# Crash reporting and Crash Center

Firebase Crashlytics is the authoritative source for Flutter, Dart, Android native crashes, ANRs, and platform-level diagnostics. The Firestore `crash_reports` collection is a best-effort mirror of safe errors that the running Flutter process can report. A native termination is not guaranteed to reach Firestore.

## Collected metadata

The mirror stores an authenticated owner UID, active library ID, random app-install ID, device manufacturer/model, Android release and SDK, platform, app version/build, build environment, latest route/screen/module/operation, fatal classification, sanitized error type/message/stack, source, fingerprint, and server timestamps. The Super Admin workflow adds status, note, resolver UID, and resolution time.

It must never collect email, password, OTP, auth or Firebase tokens, student identity, phone numbers, Aadhaar data, fee/payment amounts, precise location, contacts, IMEI, serial number, advertising ID, or arbitrary Firestore/runtime maps. The sanitizer is defense in depth; callers must supply only allowlisted non-personal context.

Both Crashlytics and the Firestore mirror receive the same sanitized exception message and stack trace. Raw exception objects and raw stack traces are not passed to reporting adapters. User-local Windows, macOS, and Linux home paths are redacted before forwarding.

## Identity and grouping

The device key is a random 128-bit app-install identifier persisted in application-support storage (web local storage on web). It is not a hardware identifier. The UI exposes only its final four characters. Fingerprints are SHA-256 hashes of normalized exception type, message category, top stack frames, route/module, and platform. Owner, library, device, and timestamps are excluded so the same defect groups across installations.

## Safe testing

`CrashReportingService.verifyNonFatalInDebug()` records a controlled non-fatal only in debug builds. `FirebaseCrashlyticsAdapter.verifyFatalInDebug()` is also debug-only but terminates the app; use it only on a non-production Firebase test app after explicit approval. Never add either action to release UI and never send an intentional fatal event to the production project.

For Android release/obfuscated builds, verify Crashlytics symbol/mapping upload in CI and upload Flutter split-debug symbols with the Firebase CLI when `--split-debug-info` is used. Confirm the first non-fatal in Firebase Console before release.

## Collection, logout, and retention

Crashlytics collection follows Firebase's project/platform setting. If opt-out is required, disable native automatic collection and call `setCrashlyticsCollectionEnabled(false)` according to the Firebase documentation. Auth changes update the owner key; logout clears user/library custom context so it cannot cross sessions.

Crash Center search intentionally filters only the currently loaded pages. Use the status and fatal filters before loading additional pages to keep Firestore reads bounded.

Adopt a reviewed retention period appropriate to operational debugging (for example, 90 days), and delete only through an approved administrative retention process. Current Firestore Rules intentionally deny client deletion.

## Deployment

Review `firestore.rules` and `firestore.indexes.json`, run authenticated emulator tests, then deploy them through the normal reviewed Firebase release process. This repository does not deploy production Rules automatically. The feature uses no Cloud Functions, BigQuery export, Analytics dependency, or Blaze-only service.
