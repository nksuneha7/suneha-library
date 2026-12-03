# 📚 Suneha Library Management System

> **A Complete, Enterprise-Grade SaaS Platform for Study Library & Co-working Space Owners.**  
> Built with **Flutter (Material 3)**, **Firebase Suite (Auth, Firestore, Cloud Functions, Storage, Crashlytics)**, and **Google Play Billing v3**.

---

## 📑 Table of Contents
1. [Overview & Vision](#-overview--vision)
2. [Key Architecture & Core Pillars](#-key-architecture--core-pillars)
3. [Folder Structure](#-folder-structure)
4. [Authentication & Device Security System](#-authentication--device-security-system)
5. [Subscription & Play Billing Engine](#-subscription--play-billing-engine)
6. [Library Operations & Business Modules](#-library-operations--business-modules)
7. [Super Admin System](#-super-admin-system)
8. [Backend Cloud Functions](#-backend-cloud-functions)
9. [Security, Tamper-Proofing & Firestore Rules](#-security-tamper-proofing--firestore-rules)
10. [Build, Testing & Release Commands](#-build-testing--release-commands)

---

## 🌟 Overview & Vision

**Suneha Library** is designed specifically for commercial self-study libraries, reading rooms, and co-working spaces in India. Managing students across multiple shifts (Morning, Afternoon, Evening, Full Day, Night), tracking allocated seats, calculating pending fees with automated deadlines, printing GST/Non-GST thermal PDF receipts, and controlling expenses are unified into one single, offline-first yet cloud-synchronized mobile application.

---

## 🏛️ Key Architecture & Core Pillars

The application follows an **Inherited State + Modular Service Coordinator Architecture**:

```
                       App Launch (main.dart)
                                │
                                ▼
                       SplashScreen (Animated)
                                │
                                ▼
                        AuthGate (Pipeline)
                                │
        ┌───────────────────────┴───────────────────────┐
        ▼                                               ▼
[Super Admin Account]                           [Library Owner Account]
        │                                               │
SuperAdminBootstrap                       OwnerSetupCompletionGate
(Platform Admin Portal)                                 │
                                                  AppControlGate
                                                        │
                                              SubscriptionAccessGate
                                                        │
                                               DeviceRevocationGate
                                                        │
                                                 DeviceAccessGate
                                                        │
                                                        ▼
                                              MainNavigationScreen
                                               (Operating Engine)
```

---

## 📂 Folder Structure

```
suneha_library/
├── android/                         # Android native configuration, Gradle scripts & Proguard
├── assets/                          # App icons, branding illustrations, placeholder graphics
├── functions/                       # Firebase Cloud Functions (Node.js v2 backend)
│   ├── auto_username_functions.js   # Unique username generation & reservations
│   ├── device_functions.js          # Device registration, counts & remote revocation
│   ├── expense_functions.js         # Month-wise expense creation & entitlement verification
│   ├── first_free_trial_functions.js# Lifetime first-free trial provisioner
│   ├── index.js                     # Root Cloud Functions exporter
│   ├── phone_auth_functions.js      # Phone+Password normalized hash index & custom token auth
│   ├── play_billing_functions.js    # Google Play Billing Android Publisher API v3 verification
│   ├── play_billing_rtdn.js         # Real-Time Developer Notifications (RTDN Pub/Sub webhook)
│   ├── play_catalog_functions.js    # Play Console plans sync & catalog builder
│   ├── play_subscription_lifecycle.js # Subscription state machine & race-condition locking
│   └── room_functions.js            # Room seat grid creator with quota checks
├── lib/
│   ├── main.dart                    # App bootstrap, emulator hooks, Crashlytics, background listeners
│   ├── firebase_options.dart        # Platform-specific Firebase credentials
│   ├── models/                      # Business entity models (Students, Seats, Shifts, Fees, etc.)
│   ├── screens/                     # UI Views, Screens, and Flow Gates
│   │   ├── auth_gate.dart           # Master multi-gate routing engine
│   │   ├── login_screen.dart        # Multi-identifier login UI (Email/Phone/Username)
│   │   ├── main_navigation_screen.dart # Core Tab Controller (Dashboard, Seats, Students, Fees, Profile)
│   │   ├── create_library_screen.dart # 3-step library registration onboarding wizard
│   │   ├── device_access_gate.dart  # Device capacity quota gate
│   │   ├── device_revocation_gate.dart # Remote device termination detection gate
│   │   ├── subscription_access_gate.dart # Active vs Read-Only subscription provider
│   │   └── subscription/            # Plan comparison, Google Play checkout, coupon screens
│   ├── services/                    # Business logic coordinators, stores, and API clients
│   │   ├── auth_service.dart        # Master authentication controller
│   │   ├── canonical_entitlement.dart # Version 3 plan limits schema parser
│   │   ├── device_registration_service.dart # AndroidId capture & device synchronization
│   │   ├── firestore_service.dart   # Authoritative Firestore queries and live streams
│   │   ├── google_play_billing_service.dart # in_app_purchase client coordinator
│   │   ├── local_subscription_cache_service.dart # Tamper-proof monotonic runtime cache
│   │   ├── seat_assignment_service.dart # Multi-shift seat booking and collision locks
│   │   ├── shift_fee_service.dart   # Fee transaction management and calculations
│   │   ├── subscription_write_guard_service.dart # Prevents unverified offline queue writes
│   │   └── trusted_time_service.dart # Google server UTC time provider with stopwatch monotonic sync
│   ├── super_admin/                 # Independent Master Control Panel for App Admins
│   └── widgets/                     # Reusable Material UI components, dialogs, sheets, skeletons
└── firestore.rules                  # Strict server-side database access controls
```

---

## 🔐 Authentication & Device Security System

### 1. Supported Authentication Methods
* **Email & Password:** Standard Firebase Authentication with verified email tracking.
* **Phone Number & Password:**
  * Phone numbers are strictly normalized to Indian E.164 standard (`+91XXXXXXXXXX`).
  * Plaintext phone numbers are **never queried directly** in public documents. A SHA-256 hash `phoneHash(canonicalPhone)` is used against an internal `auth_phone_index`.
  * Rate-limited to max 8 attempts per 15-minute window (`auth_phone_login_rate_limits`).
  * Backend verifies the credential via Google Identity Toolkit and returns a **Firebase Custom Token** for password verification.
* **Google Sign-In:** One-tap OAuth login with auto-provisioning.

### 2. Device Fingerprinting & Limit Quota
* Every device is uniquely identified via `android_id` (fallback install UUID).
* **Device Limit Protection:** A library plan includes a fixed device limit (e.g., 1 device, 2 devices).
* When a new mobile attempts to sign in, `registerOwnerDevice` runs inside a Firestore Transaction. If `activeDevices >= planLimit`, the login is halted with **"Device limit reached"**.
* **Remote Device Revocation:** Owners can view all active phones in [Manage Login Devices Screen](file:///c:/Users/L.I.C.T/AndroidStudioProjects/suneha_library/lib/screens/manage_login_devices_screen.dart). If a device is deleted, `DeviceRevocationGate` detects this and triggers immediate sign-out on that phone: *"This device is no longer registered with your account."*

---

## 💳 Subscription & Play Billing Engine

### 1. Canonical Entitlement Schema (Version 3)
Instead of hardcoded boolean feature flags, every plan enforces granular limits via [canonical_entitlement.dart](file:///c:/Users/L.I.C.T/AndroidStudioProjects/suneha_library/lib/services/canonical_entitlement.dart):

| Entitlement Key | Description | Behavior |
| :--- | :--- | :--- |
| `activeStudents` | Maximum active students admitted in the library | Integer or `unlimited: true` |
| `rooms` | Maximum rooms that can be built | Integer or `unlimited: true` |
| `totalSeats` | Overall seat capacity ceiling | Integer or `unlimited: true` |
| `shifts` | Custom shifts allowed (Morning, Evening, etc.) | Integer or `unlimited: true` |
| `devices` | Allowed simultaneous mobile logins | Integer or `unlimited: true` |
| `expenseEntriesPerMonth` | Monthly expense entries permitted | Integer or `unlimited: true` |
| `feePaymentsPerMonth` | Monthly fee transactions permitted | Integer or `unlimited: true` |
| `maxSeatsPerRoom` | Safety ceiling for seats in a single room | Configurable (Default 200) |
| `maxSeatCreatePerOperation`| Max seats created in a single batch | Technical batch limit |

### 2. First Free Trial System
* Auto-activated during account setup via Cloud Function `initializeFirstFreeSubscription`.
* Creates an immutable lifetime marker at `users/{uid}/internal/first_free_trial`.
* Users cannot reset or re-claim a free trial even if app storage is cleared or app is reinstalled.

### 3. Server-Side Google Play Verification (IAP)
* Handled client-side via `in_app_purchase` in [google_play_billing_service.dart](file:///c:/Users/L.I.C.T/AndroidStudioProjects/suneha_library/lib/services/google_play_billing_service.dart).
* **Zero Client Trust:** The client app *never* grants a subscription directly upon payment success. It sends the Google Play `purchaseToken` to `verifyGooglePlaySubscription` Cloud Function.
* Backend calls Google's **Android Publisher API v3**, validates purchase state, detects renewals/upgrades, and writes the `entitlementSnapshot`.
* **Cloud Pub/Sub RTDN Webhook:** Real-Time Developer Notifications (`reconcileGooglePlaySubscriptionRtdn`) automatically syncs renewals, cancellations, grace periods, and expirations without requiring user app launches.

### 4. Read-Only Mode & Clock Spoofing Defense
* **Trusted Time Service:** Queries Google servers for real UTC time. Uses device monotonic stopwatch elapsed duration to advance time. **Changing device system clock cannot bypass subscription expiry.**
* **Expired State:** When expired, `SubscriptionAccessGate` sets `isReadOnly = true`. The owner can view historical student and fee data, but all database write/edit buttons are blocked, displaying a renewal banner.

---

## 🏢 Library Operations & Business Modules

### 1. Student Admission & Management
* Multi-shift enrollment: Full Day, 1st Half, 2nd Half, Night, or Custom Shift slots.
* Passport photo cropping & compression before uploading to Firebase Storage.
* Student ID generation with custom library prefixes (e.g., `SL-001`).
* Deleted students archive with full historical audit and restore capabilities.

### 2. Interactive Seat Matrix & Multi-Shift Booking
* Visual room grid displaying Real-Time Seat Status:
  * 🟢 **Vacant**
  * 🔴 **Occupied** (colored badge per shift)
  * 🟡 **Reserved / Demo**
  * ⚪ **Maintenance**
* Real-time seat swap and reassignment without losing fee transaction history.
* Concurrency protection against two admins booking the same seat simultaneously.

### 3. Automated Fee & Billing Engine
* Auto-calculates upcoming due dates based on custom billing cycles (Monthly, Quarterly, Semi-Annual, Annual).
* Due date tracking with automatic overdue status transitions.
* **Branded PDF Receipt Generator:** Generates professional A4 and 80mm/58mm thermal receipts with library logo, student photo, shift hours, seat number, payment mode (Cash/UPI/Net Banking), and QR codes.

### 4. Expense & Financial Analytics
* Track operational overheads: Electricity, Rent, Internet, Newspaper, Cleaning, Salaries.
* Daily, monthly, and annual revenue vs expense breakdown with Net Profit calculation.

---

## 👑 Super Admin System

Isolated inside `lib/super_admin/` for master platform administrators:
* **Plan Catalog Management:** Create, toggle, and edit subscription tiers (Starter, Growth, Enterprise).
* **Owner Directory:** View all registered libraries, active device counts, and verification status.
* **Kill-Switch (App Control):** Remotely disable, block, or mark specific library accounts under maintenance.
* **Crash Center:** Live view of Crashlytics error reports sanitized of all PII.

---

## ⚡ Backend Cloud Functions

All functions reside under `functions/` running on Node.js 18+ (2nd Gen HTTPS & Callables):

1. `loginOwnerWithPhonePassword`: Hashed lookup & secure custom token minting for phone auth.
2. `reserveOwnerPhoneLogin`: Normalizes and locks phone alias during signup.
3. `updateOwnerLoginPhone`: Secure phone update with collision checks.
4. `registerOwnerDevice`: Enforces plan device capacity inside a Firestore transaction.
5. `listOwnerDevices`: Returns all authorized devices with device names and last active times.
6. `removeOwnerDevice`: Frees a device slot on sign-out or remote management.
7. `validateOwnerDevice`: Used by `DeviceRevocationGate` to check live authorization.
8. `initializeFirstFreeSubscription`: Awards one-time trial and locks redemption marker.
9. `verifyGooglePlaySubscription`: Server-side token validation via Google Play API v3.
10. `reconcileGooglePlaySubscriptionRtdn`: Pub/Sub webhook for live subscription status sync.
11. `createGooglePlayPlanCatalog`: Populates Firestore plan schemas for in-app purchasing.
12. `createRoomWithSeats`: Generates seat matrices with entitlement quota enforcement.
13. `addSeatToRoom`: Adds individual seats with capacity validation.
14. `reserveStudentCreationSlot` & `releaseStudentCreationSlot`: Prevents race conditions during simultaneous admissions.
15. `createExpenseWithLimit`: Enforces monthly expense entry limits.
16. `syncStudentSearchIndex` & `ensureStudentSearchIndex`: Elastic-like keyword search indexing for students.
17. `ensureOwnerUsername`: Handles unique username assignment.

---

## 🛡️ Security, Tamper-Proofing & Firestore Rules

Server-side security is enforced via [firestore.rules](file:///c:/Users/L.I.C.T/AndroidStudioProjects/suneha_library/firestore.rules):
* **Owner Isolation:** Library owners can only read and write data under `users/{uid}/libraries/{libraryId}`.
* **Subscription Write Lock:**
  ```javascript
  function hasActiveSubscription(uid) {
    return existsAfter(/databases/$(database)/documents/users/$(uid)/subscription/current)
      && getAfter(/databases/$(database)/documents/users/$(uid)/subscription/current).data.status in ['active', 'trial']
      && getAfter(/databases/$(database)/documents/users/$(uid)/subscription/current).data.endDate > request.time;
  }
  ```
  Writes to students, seats, and fee transactions are blocked at the database level if the subscription is expired.
* **Protected Internal Collections:** `internal/` (first free trial marker, device registration lock) are denied to all client writes.
* **Super Admin Verification:** Access to `super_admins/` requires `role == 'super_admin'` and `isActive == true`.

---

## 🚀 Build, Testing & Release Commands

### 1. Local Firebase Emulator Testing
Connect Flutter app to local emulators:
```bash
flutter run --dart-define=USE_FIREBASE_EMULATORS=true --dart-define=FIREBASE_EMULATOR_HOST=10.0.2.2
```

### 2. Code Analysis & Diagnostics
```bash
flutter analyze
```

### 3. Production Release Build (Google Play Store AAB)
Build an Android App Bundle with code obfuscation and debug symbols export:
```bash
flutter build appbundle --release --obfuscate --split-debug-info=debug-info
```
* **Output Path:** `build/app/outputs/bundle/release/app-release.aab`
* **Debug Symbols:** Saved in `debug-info/` for Google Play Console crash de-obfuscation.

### 4. Deploying Cloud Functions
```bash
cd functions
npm install
firebase deploy --only functions
```

### 5. Deploying Firestore Rules & Indexes
```bash
firebase deploy --only firestore:rules,firestore:indexes
```

---

*Maintained by Suneha Library Development Team. Designed for performance, high security, and high reliability.*
