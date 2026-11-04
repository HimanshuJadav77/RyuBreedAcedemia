# RyuBreed Academia — Unresolved Security Risks & Threat Disclosures

**Document Version:** 1.0.0  
**Compliance Standard:** Principle of Transparent Risk Disclosure  
**Status:** In Accordance with Security Standards (Never claim 100% vulnerability-free)  

---

## 1. Executive Statement

No complex distributed software system is completely invulnerable. In compliance with security engineering best practices, this document identifies residual risks, environmental constraints, third-party library limitations, and recommended out-of-band operational controls.

---

## 2. Identified Residual Risks & Compensating Controls

### Risk 1: Client-Side Razorpay Payment Callback Trust
- **Severity:** Medium
- **Context:** The mobile checkout opens Razorpay SDK. Upon receiving `EVENT_PAYMENT_SUCCESS`, the client app initiates cloud sync.
- **Threat Vector:** A compromised device or modified APK could spoof an `EVENT_PAYMENT_SUCCESS` event to trigger license activation or mark a fee as paid in local storage.
- **Compensating Controls:**
  1. Firestore Security Rules (`firestore.rules:33-36`) strictly forbid client writes to `/institutes/{id}/license/current` (`allow write: if false;`), blocking forged cloud license activations.
  2. For enterprise deployments, a backend webhook with cryptographic HMAC SHA-256 signature verification must confirm payment receipt before server-side license creation.

### Risk 2: Unencrypted Local SQLite Database on Rooted Devices
- **Severity:** Low-Medium
- **Context:** `academia.db` is stored unencrypted in `/data/data/com.example.ryubreedacedemia/databases/`.
- **Threat Vector:** Physical possession of a rooted Android device allows direct extraction of local SQLite student and fee tables.
- **Compensating Controls:**
  1. `android:allowBackup="false"` prevents USB adb backups and cloud backups.
  2. Android Linux sandbox isolates the database from other non-root applications.
  3. No passwords, private keys, or credentials are saved in SQLite.
  4. Passwords and authentication tokens are handled exclusively by Firebase Auth backed by Android KeyStore.

### Risk 3: Scanner Heuristic Over-Reporting on Third-Party SDKs
- **Severity:** Low (Informational)
- **Context:** Generic SAST tools (such as MobSF) flag third-party bytecode for MD5, WebView implementations, and emulator detection checks.
- **Analysis:**
  - Audit confirmed 0 MD5 usages in application source code `lib/`.
  - Zero emulator checks exist in application code.
  - Razorpay SDK manages its own WebView for PCI-DSS compliant checkout.
- **Action:** Retain dependency audit log in `DEPENDENCY_SECURITY_AUDIT.md`.

---

## 3. Operational Security Recommendations

1. **Regular Dependency Audits:** Execute `flutter pub outdated` monthly.
2. **Release Keystore Rotation:** Rotate release signing keys every 2-3 years, and maintain secure offline air-gapped backups of `ryubreed_release.jks`.
3. **Continuous Static Analysis:** Run `flutter analyze` and automated tests in CI/CD before any deployment tag.

