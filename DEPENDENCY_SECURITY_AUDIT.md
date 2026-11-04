# RyuBreed Academia — Dependency Security Audit

**Audit Date:** 2026-11-04  
**Tooling:** Dart Dependency Validator, Pub Security Advisories, Static Analysis  

---

## 1. Direct Dependency Inventory

| Package | Version | License | Maintenance Status | Security Notes / Risk Level |
|---|---|---|---|---|
| `flutter` | `sdk: flutter` | BSD-3-Clause | Active (Google) | Core Framework. Safe. |
| `cupertino_icons` | `^2.0.0` | MIT | Active (Flutter Team) | Asset font. Safe. |
| `razorpay_flutter`| `^1.4.7` | Apache-2.0 | Active (Razorpay) | Payment SDK. Client callbacks must not be sole proof of payment. |
| `firebase_core` | `^5.1.0` | BSD-3-Clause | Active (Firebase) | Official core Firebase plugin. Safe. |
| `firebase_auth` | `^7.0.1` | BSD-3-Clause | Active (Firebase) | Official Auth plugin. Secure credential management. Safe. |
| `cloud_firestore` | `^7.1.0` | BSD-3-Clause | Active (Firebase) | Official Firestore plugin. Secured via `firestore.rules`. Safe. |
| `firebase_messaging`| `^17.0.1`| BSD-3-Clause | Active (Firebase) | Official FCM plugin. Safe. |
| `http` | `^1.6.0` | BSD-3-Clause | Active (Dart Team) | HTTP client. TLS/HTTPS enforced. Safe. |
| `pdf` | `^3.12.0` | Apache-2.0 | Active (DavBfr) | Pure Dart PDF generator. Operates in memory. Safe. |
| `printing` | `^5.14.3` | Apache-2.0 | Active (DavBfr) | Native printing & PDF preview bridge. Safe. |
| `shared_preferences`| `^2.5.6`| BSD-3-Clause | Active (Flutter Team) | Key-value storage. Stores only UI preferences. Safe. |
| `intl` | `^0.20.3` | BSD-3-Clause | Active (Dart Team) | Internationalization & date formatting. Safe. |
| `flutter_riverpod` | `^2.5.1` | MIT | Active (Remi Rousselet)| State management. Maintained on 2.5.1 for full compatibility. Safe. |
| `sqflite` | `^2.4.5` | BSD-2-Clause | Active (Tekartik) | Native mobile SQLite binding. Uses parameterized queries. Safe. |
| `sqflite_common_ffi`| `^2.4.5`| BSD-2-Clause | Active (Tekartik) | Desktop SQLite FFI driver. Safe. |
| `sqflite_common_ffi_web`| `^1.2.0`| BSD-2-Clause | Active (Tekartik) | Web SQLite WASM driver. Safe. |
| `path_provider` | `^2.1.6` | BSD-3-Clause | Active (Flutter Team) | Resolves platform paths. Safe. |
| `path` | `^1.9.0` | BSD-3-Clause | Active (Dart Team) | Path manipulation. Safe. |
| `connectivity_plus`| `^7.3.2` | BSD-3-Clause | Active (Flutter Community)| Network connectivity listener for offline sync. Safe. |
| `google_fonts` | `^6.2.1` | Apache-2.0 | Active (Flutter Team) | Typography. Version pinned to 6.2.1 for TextTheme stability. Safe. |
| `url_launcher` | `^6.3.3` | BSD-3-Clause | Active (Flutter Team) | Safe external browser/URL launcher. Safe. |
| `fl_chart` | `^1.3.0` | MIT | Active (Iman Khoshabi) | Analytics charting. Safe. |
| `crypto` | `^3.0.8` | BSD-3-Clause | Active (Dart Team) | Standard Dart cryptographic hashing. Safe. |
| `flutter_animate` | `^4.5.2` | MIT | Active (gskinner) | Declarative UI animations. Safe. |
| `animate_do` | `^5.1.0` | MIT | Active (Fernando Herrera)| Animation helpers. Safe. |
| `responsive_framework`| `^1.5.1`| Apache-2.0 | Active (Codelessly) | Multiplatform breakpoints. Safe. |
| `go_router` | `^15.1.3` | BSD-3-Clause | Active (Flutter Team) | Declarative Navigator 2.0 URL routing. Safe. |
| `excel` | `^4.0.6` | MIT | Active (Bipinvir) | Student roster batch import. Safe. |
| `file_selector` | `^1.1.0` | BSD-3-Clause | Active (Flutter Team) | Native OS file picker dialogs. Safe. |

---

## 2. Version Pinning & Upgrade Policy

1. **`flutter_riverpod`:** Pinned to `^2.5.1`. Riverpod 3.0 broke backwards compatibility by removing `StateNotifierProvider` and `ChangeNotifierProvider`, which would break 113 references across this codebase. Migration to Riverpod 3 should only be planned after a complete architecture refactor.
2. **`google_fonts`:** Pinned to `^6.2.1`. Google Fonts 9.x introduced breaking changes to `TextTheme` parameter signatures.
3. **Android Build Tooling:**
   - Android Gradle Plugin: `9.0.1`
   - Gradle Wrapper: `9.1.0`
   - Kotlin: `2.3.20`
   - Java Target: `JDK 17`

---

## 3. Unresolved Third-Party Dependency Risks

1. **Razorpay Flutter SDK:**
   - The plugin contains internal WebView and fraud detection logic that triggers informational heuristic flags in generic static scanners (e.g. MobSF WebView and anti-emulator checks).
   - *Mitigation:* Ensure Razorpay SDK is updated to the latest minor version (`^1.4.7`) and enforce backend order verification.

