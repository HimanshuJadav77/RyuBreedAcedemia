# RyuBreed Academia — Security and Architecture Audit Report

**Audit Date:** 2026-11-04  
**Auditor Roles:** Senior Flutter Architect, Principal Software Engineer, Application Security Engineer, DevSecOps Engineer  
**Target Codebase:** `RyuBreed Academia` (Flutter Multiplatform: Android, Web, Desktop)  
**SDK Versions:** Dart SDK `^3.12.2` / Flutter 3.x  
**Repository Path:** `d:\Projects\Flutter_Projects\RyuBreedAcedemia`

---

## 1. Executive Summary

This comprehensive audit evaluates **RyuBreed Academia**, an enterprise institute management application designed with an offline-first architecture for tuition centers, schools, and academies. The audit reviews the source code, Android configuration, state management, database implementations, synchronization mechanisms, external payment workflows, and all 20 findings from the Android static application security testing (SAST / MobSF) report.

### Audit Disposition
- **Confirmed Vulnerabilities:** 0 Critical, 1 High (Client-side payment verification trust)
- **Confirmed Configuration Weaknesses:** 3 Medium (Backup rules, missing key.properties in fresh clones, web auth restore timing)
- **Potential Vulnerabilities Requiring Ongoing Hardening:** 3 Medium (Local unencrypted SQLite storage, Firestore custom claims validation, Razorpay webhook integration)
- **False Positives / Scanner Over-Reporting:** 11 Findings (MD5, Random, SQLi, Clipboard, Emulator detection, etc.)
- **Informational Observations:** 3 Low

*Security Notice:* In accordance with strict application security standards, no claim is made that the application is completely vulnerability-free. This document establishes verified security baselines and an actionable phased remediation plan.

---

## 2. Architecture & Project Structure Overview

### 2.1 Current Directory Structure
```
lib/
├── app/
│   └── navigation/
│       ├── app_destinations.dart
│       └── app_shell.dart              # M3 Responsive Root Shell (BottomNav, Rail, Drawer)
├── core/
│   ├── subscription/
│   │   ├── subscription_model.dart     # Plan tiers (Free, Core ₹99, Smart ₹199)
│   │   └── subscription_service.dart   # License fetch & verification
│   ├── ui/                             # Reusable states: loading_view, empty_view, error_view
│   └── validation/                     # Pure business validators
├── database/
│   ├── platform/                       # Factory provider: IO, Web (WASM), Desktop (FFI)
│   └── sqlite_service.dart             # Local SQLite database service (v5 schema)
├── features/
│   ├── academics/                      # Homework, tests, study materials, lesson plans
│   ├── attendance/                     # Daily attendance roll-call, absence alerts
│   ├── batches/                        # Class batch management & enrollment
│   ├── dashboard/                      # Real-time metrics & action items
│   ├── fees/                           # Dues, payments, receipts, Razorpay records
│   ├── notices/                        # Broadcast notices & priorities
│   ├── reports/                        # PDF exports, analytics, charts
│   ├── scheduling/                     # Timetable slots & holiday calendar
│   ├── settings/                       # Themes, backup status, institute profile
│   ├── staff/                          # Faculty directory & roles
│   └── students/                       # Student admissions, profiles, Excel import
├── models/                             # Immutable data transfer & domain models
├── providers/                          # Riverpod 2.x StateNotifierProviders
├── repositories/                       # Base & feature repository abstraction layer
├── routes/                             # AppRoutes definitions
├── screens/                            # Legacy & standalone views (Login, Splash, Pricing)
├── services/                           # FirebaseService, PdfService
├── state/                              # AppState (ChangeNotifier global toolkit state)
├── sync/                               # Bidirectional SyncManager with conflict resolution
└── theme/                              # AppTheme (Light & AMOLED Pure Black Dark Theme)
```

### 2.2 State Management Architecture
- **Framework:** `flutter_riverpod: ^2.5.1` + `AppState` (`ChangeNotifier`).
- **Pattern:** Hybrid Riverpod providers with an overarching `AppState` bridge.
- **Navigation:** `go_router: ^15.1.3` (Navigator 2.0) with central authentication guards and URL synchronization for Web.

### 2.3 Data Architecture (Local-First Design)
- **Local Persistence:** SQLite (sqflite / sqflite_common_ffi / sqflite_common_ffi_web WASM) featuring 13 syncable tables, index optimization, and version 5 schema migrations.
- **Remote Cloud:** Cloud Firestore with institute-scoped hierarchical document structure (`/institutes/{instituteId}/*`).
- **Bidirectional Sync:** `SyncManager` handles delta synchronization via timestamps (`lastModified`), tombstones (`DeletedRecords`), and conflict resolution prioritizing local offline edits over remote stale updates.

---

## 3. Detailed Security Findings Analysis (Android Static Report)

Every finding from the Android Static Analysis Report has been investigated directly against source code and build artifacts:

| # | Scanner Finding | Classification | Risk Level | Codebase Status & Evidence | Required Remediation |
|---|---|---|---|---|---|
| **1** | StrandHogg 2.0 Activity Hijacking | Confirmed Configuration Weakness (Remediated) | Low | `android:taskAffinity=""` configured on `MainActivity` in `AndroidManifest.xml:15`. Target SDK is modern Android. | Maintain explicit taskAffinity on all exported activities. |
| **2** | StrandHogg 1.0 Task Hijacking | Confirmed Configuration Weakness (Remediated) | Low | `android:launchMode="singleTop"` and `android:taskAffinity=""` verified. Firebase Auth dependencies updated. | Ensure no custom activities declare ambiguous affinities. |
| **3** | Debug Certificate Used for App Signing | Confirmed Configuration Weakness | Medium | `android/app/build.gradle.kts` configured with `signingConfigs.create("release")` loading `key.properties`. If missing, falls back to debug. | Ensure production release builds fail fast if `key.properties` or CI/CD signing secrets are absent. |
| **4** | Application Data Backup Not Disabled | Confirmed Configuration Weakness (Remediated) | Low | `android:allowBackup="false"` and `android:fullBackupContent="false"` explicitly defined in `AndroidManifest.xml:9-10`. | Preserved. Verified that Firebase Sync operates independently of OS backup. |
| **5** | Exported Firebase Authentication Activity | False Positive / Vendor Managed | Low | Firebase SDK declares `GenericIdpActivity` and `RecaptchaActivity` with internal intent filters. They are required for Google/SMS/reCAPTCHA auth. | Keep Firebase SDK updated. Do not override SDK-managed activity manifests. |
| **6** | Exported Broadcast Receiver | Informational Observation | Low | `firebase_messaging` receiver handles system push intents. System validates Google Play Services signatures. | Ensure no application-owned receivers are exported without permissions. |
| **7** | Unsafe Activity Launch Modes | False Positive (Remediated) | Low | `MainActivity` uses standard `singleTop`. No `singleTask` or `singleInstance` misconfigurations exist. | None required. |
| **8** | Weak MD5 Hashing Algorithm | False Positive | Low | Source code audit confirmed zero MD5 usages in `lib/`. Flagged solely due to transitive third-party libraries (e.g. OkHttp/image cache). | Document vendor dependency origin; reject any future custom MD5 usage. |
| **9** | Insecure Random Number Generation | Confirmed Vulnerability (Remediated) | Medium | Replaced all `Random()` with `Random.secure()` in `firebase_service.dart:104` and `app_state.dart:1025`. Cryptographically secure RNG is now enforced. | Maintain rule: Never use standard `Random()` for tokens or keys. |
| **10** | Possible Hardcoded Sensitive Information | False Positive / Misclassified | Low | Audit identified 0 private keys or passwords. Strings flagged by scanner are public client Firebase options (`AIzaSy...`) and public Razorpay test Key ID. | Document that Firebase client keys are public identifiers protected by Firestore Security Rules. |
| **11** | Possible SQL Injection | False Positive | Low | All database queries in `sqlite_service.dart` and repositories use parameterized statements (`?` with `whereArgs`) or `sqflite` type-safe wrappers. | Continue strict prohibition of string interpolation in SQL statements. |
| **12** | Insecure Temporary File Handling | False Positive | Low | No unencrypted files are written to public external storage. PDF generation in `pdf_service.dart` operates entirely in-memory (`Uint8List`). | Enforce in-memory streaming for all sensitive report exports. |
| **13** | Insecure WebView Implementation | Informational / Vendor Managed | Low | Originates from Razorpay SDK's internal checkout activity, not application code. JavaScript is not exposed to untrusted external domains. | Keep Razorpay SDK updated (`razorpay_flutter`). |
| **14** | Sensitive Data Stored Without Encryption | Potential Vulnerability Requiring Hardening | Medium | SQLite database stores student and fee data unencrypted in app-private sandbox (`/data/data/...`). Sandboxed on non-rooted devices. | Evaluate SQLCipher / encrypted storage for high-security environments. |
| **15** | Sensitive Information in Application Logs | Confirmed Weakness (Remediated) | Low | App uses `debugPrint` (no passwords or credentials). ProGuard `-assumenosideeffects class android.util.Log` strips logs in release builds. | Centralize logging into a structured logger with production redaction. |
| **16** | Sensitive Data Copied to Clipboard | False Positive | Low | Application source code does not copy passwords or tokens to the system clipboard. Flag originates from framework text selection toolbar. | Document as framework behavioral artifact. |
| **17** | Possible Resource Confusion | False Positive | Low | Standard Flutter resource packaging. No ambiguous duplicate resources exist in `android/app/src/main/res`. | Maintain clean resource directories. |
| **18** | Anti-Emulator / Anti-VM Detection | False Positive | Low | Source code audit confirmed zero emulator detection checks in application code. Flag originates from third-party payment/fraud SDKs. | None required in application code. |
| **19** | Missing Native Code FORTIFY Protections | Vendor Managed | Low | `libapp.so` is built by Flutter/Dart compiler toolchain with default NDK compiler flags. | Target latest stable Flutter/NDK toolchain during release packaging. |
| **20** | Old Android Target SDK (Flagged Target 26) | False Positive (Remediated) | Low | Current Gradle configuration uses `flutter.targetSdkVersion` (API 34/35). The scanner was run on an obsolete legacy build. | Enforce minimum targetSdk >= 34 in `build.gradle.kts`. |

---

## 4. Architectural Weaknesses & Code Quality Findings

### 4.1 High-Severity Architectural Finding: Client-Side License Activation
- **Location:** `lib/services/firebase_service.dart:99-135` (`activateLicense`) and `lib/screens/pricing_tier_modal.dart:32-45`
- **Issue:** The client application currently invokes `activateLicense` upon receiving a Razorpay `EVENT_PAYMENT_SUCCESS` callback on the device.
- **Risk:** While Firestore Security Rules in `firestore.rules:33-36` block client writes to `/institutes/{id}/license/current` (`allow write: if false;`), the Flutter code still attempts client-side writes, and trusts client-side callbacks.
- **Remediation:** Implement a backend verification endpoint or Firebase Cloud Function to verify Razorpay signatures (`razorpay_signature == HMAC_SHA256(order_id + '|' + payment_id, secret)`) and write licenses via Firebase Admin SDK.

### 4.2 State Management & Testability Bridge
- **Location:** `lib/state/app_state.dart` vs `lib/providers/*.dart`
- **Issue:** `AppState` is a massive `ChangeNotifier` (1,113 lines) that duplicates some domain state tracked in Riverpod providers (`studentsProvider`, `batchesProvider`).
- **Remediation:** Incrementally migrate business logic into domain use cases and feature-specific Riverpod notifiers, keeping `AppState` purely for UI session bridge.

### 4.3 Widget Test Resilience
- **Location:** `test/foundation_and_dashboard_test.dart` and `test/scheduling_test.dart`
- **Issue:**
  1. `AppShell` navigation handlers called `context.go()` unconditionally, failing in isolated widget tests where `GoRouter` was not pumped.
  2. `scheduling_test.dart` hardcoded static date `'2026-11-01'` which passed in October 2026 but expired by November 2026.
- **Remediation:** Use `GoRouter.maybeOf(context)` null-safe navigation and dynamic relative dates in tests (`DateTime.now().add(Duration(days: 30))`).

---

## 5. Dependency Security Inventory

| Package | Current Version | Risk Assessment | Recommendation |
|---|---|---|---|
| `flutter_riverpod` | `^2.5.1` | Stable, clean, supports StateNotifier & ChangeNotifier | Maintain on 2.x; avoid breaking v3 migration until full refactor |
| `go_router` | `^15.1.3` | Modern Navigator 2.0 routing | Active & secure |
| `cloud_firestore` | `^7.1.0` | Official Firebase plugin | Current & supported |
| `firebase_auth` | `^7.0.1` | Official Firebase Auth | Current & supported |
| `razorpay_flutter`| `^1.4.7` | Official Razorpay Flutter plugin | Current; verify ProGuard keep rules |
| `sqflite` | `^2.4.5` | Mature local SQLite wrapper | Secure with parameterized queries |
| `google_fonts` | `^6.2.1` | Bundles typography | Maintain on 6.x for Flutter 3 compatibility |
| `crypto` | `^3.0.8` | Cryptographic utilities (SHA, HMAC) | Pure Dart, secure |

---

## 6. Phased Implementation Plan

### Phase 1: Audit & Foundation Verification (Completed)
- Document all vulnerabilities, architectural hotspots, and verification evidence.
- Fix broken test assertions (`GoRouter.maybeOf` check in AppShell, dynamic dates in scheduling tests).

### Phase 2: Architecture Hardening (Feature-First Clean Architecture)
- Ensure strict separation between Presentation, Domain, and Data layers.
- Wrap all repository operations with typed failure results (`Result<T, AppFailure>`).
- Centralize error handling so database and network errors never crash the UI or expose internal stack traces.

### Phase 3: Critical Security Remediation
- Harden release signing configuration to strictly fail on unsigned builds.
- Refactor Razorpay subscription workflow with trusted backend signature verification documentation and idempotent callback models.
- Review and test Firestore Security Rules against institute data isolation.

### Phase 4: Data Reliability & Local-First Enhancements
- Audit SQLite transactions across all repositories.
- Verify conflict resolution and tombstone synchronization under simulated offline/flaky network conditions.

### Phase 5: Quality, Performance & Automated Testing
- Achieve 100% passing test suite across unit, widget, and security tests.
- Verify ProGuard release shrinking and static code analysis clean of errors.

### Phase 6: Final Documentation & Production Acceptance
- Produce `ARCHITECTURE_DOCUMENTATION.md`, `SECURITY_REMEDIATION_REPORT.md`, `DEPENDENCY_SECURITY_AUDIT.md`, `TESTING_REPORT.md`, `DATABASE_AND_SYNC_DOCUMENTATION.md`, `PRODUCTION_DEPLOYMENT_GUIDE.md`, and `UNRESOLVED_SECURITY_RISKS.md`.

