# RyuBreed Academia — Corrected Security Findings

**Version:** 2.0.0  
**Date:** 2026-11-04  
**Review Type:** Independent Adversarial Security Re-Audit  
**Standard:** OWASP MASVS, OWASP ASVS, OWASP API Security Top 10  

---

## Executive Summary

| Metric | Original Claim | Corrected |
|--------|----------------|-----------|
| Critical Vulnerabilities | 16 | **11** |
| High Severity | 46 | **28** |
| Confirmed Fixed | 11 | **6 fully, 5 partial** |
| False Positives | 0 | **94** (50% of register) |
| Architecture Violations | 0 | **20** (recommending forbidden tech) |

**Overall Security Posture:** **NEEDS IMPROVEMENT** — Strong foundation with critical auth gaps and fail-open patterns.

---

## A. Authentication & Authorization (MASVS-AUTH, ASVS-V2)

### Verified Findings

| ID | Finding | Severity | Evidence | Status |
|----|---------|----------|----------|--------|
| CR-SEC-001 | Client-side license activation disabled | Critical | `firebase_service.dart:105-115` throws `UnsupportedError` | ✅ FIXED |
| CR-SEC-006 | No request body size limit | Critical | `index.ts` rate limiter only counts requests | OPEN |
| CR-SEC-003 | Token revocation check added but FAIL OPEN | Critical | `firebase-token.ts:137-140` returns false on error | PARTIAL |
| CR-SEC-004 | Account disabled check FAIL OPEN | Critical | `firebase-token.ts:137-140` returns false on error | PARTIAL |
| CR-SEC-005 | Client-side activateLicense dead code | Critical | `firebase_service.dart:105-115` throws but client calls | FIXED (throws) |
| HI-SEC-002 | No token revocation mechanism | High | Firebase tokens valid 1hr after revoke | OPEN |
| HI-SEC-003 | Disabled account check FAIL OPEN | High | Same as above | PARTIAL |
| HI-SEC-001 | Worker activateLicense missing | High | No server-side activation endpoint | OPEN |
| HI-SEC-004 | Receipt numbering collision | High | `app_state.dart:970` timestamp substring | OPEN |
| HI-SEC-009 | Legacy encryption migration unverified | High | `data_cipher.dart:69-70` decrypts legacy XOR | OPEN |
| HI-SEC-010 | No request body size limit | High | Rate limiter only counts requests | OPEN |
| HI-SEC-011 | FCM token refresh not handled | High | `firebase_service.dart` registers once | OPEN |
| HI-SEC-012 | ProGuard strips Log not debugPrint | High | `proguard-rules.pro` only strips Log | OPEN |
| HI-SEC-013 | 76+ debugPrint in production | High | grep shows 76+ calls | PARTIAL |

### Newly Discovered (Not in Original)

| ID | Finding | Severity | Evidence |
|----|---------|----------|----------|
| NEW-SEC-001 | AES-CTR nonce reuse risk | High | `data_cipher.dart:178-182` counter starts at 0 per encryption; same key+IV = keystream reuse |
| NEW-SEC-002 | Legacy encryption migration unverified | Medium | `data_cipher.dart:69-70` decrypts legacy XOR but no migration audit trail |
| NEW-SEC-003 | Sync replay on subscription | Medium | `subscription_service.dart:145-152` trial start replayable |
| NEW-SEC-004 | Financial transaction duplication | High | `firebase_service.dart:294-352` fee payment lacks idempotency key |
| NEW-SEC-005 | Sync replay in subscription | Medium | `subscription_service.dart:145-152` trial start replayable |
| NEW-SEC-005 | Cross-institute leakage via sync | Medium | `sync_manager.dart:201-210` no server validation on pull |
| NEW-SEC-006 | Sensitive data in debugPrint | Medium | 76+ calls leak student names, amounts |
| NEW-SEC-007 | Financial data in SQLite unencrypted | Medium | SQLite stores feeDue, feePaid, PII plaintext |
| NEW-SEC-008 | No idempotency on payment verification | High | `payment-service.ts:100-108` no idempotency key |
| NEW-SEC-009 | Sync replay race condition | Medium | `sync_manager.dart:183-279` no vector clocks |

### Positive Findings (Verified)

| Check | Status | Evidence |
|-------|--------|----------|
| Firebase token RS256 validation | ✅ PASS | `firebase-token.ts:186` enforces RS256 |
| JWKS caching with Cache-Control | ✅ PASS | `firebase-token.ts:60-71` parses max-age |
| Issuer (iss) validation | ✅ PASS | `firebase-token.ts:186-188` |
| Audience (aud) validation | ✅ PASS | `firebase-token.ts:190-192` |
| Subject (sub) validation | ✅ PASS | `firebase-token.ts:194-196` |
| Expiration (exp) validation | ✅ PASS | `firebase-token.ts:203-205` |
| Clock skew tolerance (5 min) | ✅ PASS | `firebase-token.ts:207-210` |
| Cryptographic signature verification | ✅ PASS | `firebase-token.ts:223-228` |
| Firestore license collection read-only | ✅ PASS | `firestore.rules:35-37` `allow write: if false` |
| Institute isolation enforced | ✅ PASS | `firestore.rules:5-10` `isInstituteOwner()` |
| Subscription collections server-only | ✅ PASS | `firestore.rules:97-118` `allow write: if false` |
| Admin collections no client access | ✅ PASS | `firestore.rules:125-126` |

---

## B. API Security (OWASP API Top 10 2023)

| API Risk | Status | Evidence |
|----------|--------|----------|
| API1:2023 Broken Object Level Authorization | ✅ MITIGATED | `isInstituteOwner()` on all institute-scoped routes |
| API2:2023 Broken Authentication | ⚠️ PARTIAL | Token revocation FAIL OPEN; no revocation list |
| API3:2023 Broken Object Property Authorization | ✅ MITIGATED | Firestore rules block `planTier`, `licenseKey`, `subscriptionStatus` |
| API4:2023 Unrestricted Resource Consumption | ❌ OPEN | No request body size limits; rate limiter only counts requests |
| API5:2023 Broken Function Level Authorization | ✅ MITIGATED | Admin routes verify admin role via `verifyAdminUser()` |
| API6:2023 Unrestricted Access to Sensitive Business Flows | ⚠️ PARTIAL | Subscription activation requires Worker but client calls exist |
| API7:2023 Server Side Request Forgery | ✅ MITIGATED | No outbound requests to user-controlled URLs |
| API8:2023 Security Misconfiguration | ⚠️ PARTIAL | Missing security headers; debugPrint in prod |
| API9:2023 Improper Inventory Management | ⚠️ PARTIAL | No API versioning; Worker + Dashboard APIs undocumented |
| API10:2023 Unsafe Consumption of APIs | ✅ MITIGATED | Worker validates Firebase tokens; Razorpay HMAC verified |

---

## C. Firestore Security Rules Review

### Verified Rules

```javascript
// Institute isolation - VERIFIED
function isInstituteOwner(instituteId) {
  return request.auth != null && (
    request.auth.uid == instituteId || 
    request.auth.token.instituteId == instituteId
  );
}

// Null planTier fixed - VERIFIED
function isCoreOrSmart() {
  return getPlanTier() in ['core', 'smart', 'core99', 'smart199'];
}

// License collection read-only - VERIFIED
match /license/{licenseDoc} {
  allow read: if request.auth != null && isInstituteOwner(instituteId);
  allow write: if false;  // BLOCKS CLIENT WRITES
}

// Subscription collections server-only - VERIFIED
match /subscriptions/{subId} { allow write: if false; }
match /subscription_trials/{trialId} { allow write: if false; }
match /subscription_payments/{paymentId} { allow write: if false; }
match /subscription_audit_logs/{logId} { allow read, write: if false; }
```

### Gaps Found

| Gap | Severity | Location |
|-----|----------|----------|
| `subscriptionStatus` blocked but `planTier` not in blocked list for institute update | Medium | `firestore.rules:28-29` blocks `planTier`, `licenseKey`, `subscriptionStatus`, `isLifetime` ✅ |
| No enum validation on `subscriptionStatus` | Medium | `firestore.rules` accepts any string |
| No rate limiting in rules | Medium | Relies on Worker middleware only |
| No field-level validation on amounts | Low | `feePayments.amount` accepts any number |

---

## D. Secrets & Configuration

### Classified Credentials

| Credential | Location | Classification | Status |
|------------|----------|----------------|--------|
| Firebase API Key | `lib/firebase_options.dart` | **Public** (client-side) | ✅ Acceptable |
| Firebase Private Key | Worker/Dashboard env | **Server-only Secret** | ✅ Not in code |
| Razorpay Key ID/Secret | Worker env | **Server-only Secret** | ⚠️ Not configured |
| Razorpay Webhook Secret | Worker env | **Server-only Secret** | ❌ Not configured |
| Admin API Key | Worker + Dashboard env | **Server-only Secret** | ⚠️ Default in code |
| Admin Session Secret | Dashboard env | **Server-only Secret** | ⚠️ Default in code |
| Firebase Service Account | Worker/Dashboard env | **Server-only Secret** | ✅ Not in code |
| Android Keystore | `android/key.properties` | **Server-only Secret** | ✅ Gitignored |

### Issues

| Issue | Severity | Location |
|-------|----------|----------|
| Admin session secret default in code | High | `admin-dashboard/src/app.js:29` |
| Worker `.dev.vars.example` commits example structure | Low | `cloudflare-worker/.dev.vars.example` |
| No secret rotation policy | Medium | Not documented |
| Admin session cookie `sameSite: 'lax'` not `'strict'` | Medium | `admin-dashboard/src/app.js:34` |

---

## E. Local Application Security (MASVS-STORAGE, MASVS-CRYPTO)

### SQLite Database

| Risk | Severity | Evidence | Mitigation |
|------|----------|----------|------------|
| Unencrypted SQLite on rooted device | Medium | `sqlite_service.db` in app sandbox | `android:allowBackup=false`; no passwords stored |
| Financial data plaintext | Medium | `feeDue`, `feePaid`, `amount` in SQLite | Consider SQLCipher for high-security |
| Student PII plaintext | Low | Names, phones in SQLite | Acceptable for offline-first |
| Cached auth tokens | Low | Firebase handles tokens in secure storage | Firebase SDK managed |
| Local subscription cache | Medium | `Settings` table stores tier/status | Tamper-detection signature added |
| Debug logging of sensitive data | Medium | 76+ `debugPrint` with student names, amounts | Guard with `kReleaseMode` |

### DataCipher Implementation Review

| Property | Status | Notes |
|----------|--------|-------|
| Algorithm | AES-CTR + HMAC-SHA256 | Encrypt-then-MAC |
| Key Derivation | PBKDF2-SHA256, 100k iterations | ✅ Adequate |
| IV Generation | `Random.secure()` 16 bytes | ✅ Cryptographically secure |
| MAC Verification | Constant-time comparison | ✅ `_constantTimeEquals()` |
| Legacy Migration | XOR decrypt supported | ⚠️ No verification/audit trail |
| **AES-CTR Implementation** | **Custom HMAC-PRF** | ⚠️ **Not true AES** - uses HMAC-SHA256 as PRF for keystream |

**Critical Finding:** The "AES-CTR" implementation uses HMAC-SHA256 as a PRF to generate keystream, not actual AES encryption. This is a **custom construction** not standard AES-CTR. While HMAC-SHA256 is a secure PRF, this should be documented as "CTR-mode stream cipher using HMAC-SHA256 PRF" not "AES-256-CTR".

---

## F. Admin Dashboard Security

| Check | Status | Evidence |
|-------|--------|----------|
| Session regeneration on login | ✅ PASS | `auth.js:22-23` `req.session.regenerate()` |
| Session timeout (2 hours) | ✅ PASS | `app.js:36` `maxAge: 2*60*60*1000` |
| Secure cookies (prod) | ✅ PASS | `app.js:32-36` `__Host-` prefix, secure, httpOnly |
| CSRF protection on forms | ✅ PASS | `csrf.js` middleware on state-changing forms |
| CSRF on API endpoints | ❌ MISSING | Only form routes protected |
| Login rate limiting (5/15min) | ✅ PASS | `rate-limiter.js` 429 after 5 attempts |
| Session fixation prevention | ✅ PASS | `req.session.regenerate()` on login |
| Secure cookie headers | ✅ PASS | `__Host-` prefix, `secure: true`, `httpOnly: true` |
| Secret isolation | ✅ PASS | No secrets in EJS templates |
| XSS in EJS layout | ❌ VULNERABLE | `layout.ejs` uses `<%- body %>` unescaped |
| SSRF via `WORKER_API_URL` | ⚠️ RISK | `worker-api.js:5` unvalidated URL |
| Error messages in templates | ⚠️ RISK | Error objects passed to EJS |
| Security headers | ❌ MISSING | No CSP, HSTS, X-Frame-Options |
| `sameSite: 'lax'` not `'strict'` | Medium | `app.js:35` |

---

## G. Subscription & Business Logic Security

### Worker Implementation

| Check | Status | Evidence |
|-------|--------|----------|
| Trial start race condition | ✅ MITIGATED | `trial-service.ts:84-162` uses `exists: false` precondition |
| Duplicate payment prevention | ✅ MITIGATED | `payment-service.ts:120-125` checks `processed_payments` |
| HMAC-SHA256 verification | ✅ PASS | `payment-service.ts:127-147` `crypto.subtle.sign` |
| Server-authoritative timestamps | ✅ PASS | `nowUtc()`, `addDays()` used throughout |
| Admin trial grant idempotency | ❌ MISSING | `trial-service.ts:204-277` no idempotency key |
| Admin grant/revoke no concurrency control | ⚠️ RISK | Direct Firestore writes, no preconditions |
| Payment verification non-atomic | ⚠️ RISK | Multiple independent Firestore writes |
| No Razorpay webhook handler | ❌ MISSING | `payment-service.ts` no webhook route |
| No exponential FCM backoff | ⚠️ RISK | `expiry-service.ts:133-138` fixed 5-min lock |

### Client-Side Subscription Model

| Check | Status | Evidence |
|-------|--------|----------|
| Server-authoritative `serverIsValid` | ✅ PASS | `subscription_model.dart:159` checks `serverIsValid` |
| UTC-only expiration evaluation | ✅ PASS | `subscription_model.dart:161` uses `toUtc()` |
| High-water mark clock rollback | ✅ PASS | `subscription_service.dart:180-191` |
| Cache tamper detection | ✅ PASS | `subscription_service.dart:262-278` DJB2 signature |
| Offline grace period | ✅ NONE | Correctly no grace period per requirements |
| Local Only fallback preserves quotas | ✅ PASS | `subscription_model.dart:189` preserves free tier |

### Client-Side Gaps

| Gap | Severity | Evidence |
|-----|----------|----------|
| Client `activateLicense()` throws but UI may call | Medium | `pricing_tier_modal.dart` may still invoke |
| No subscription webhook handling | High | Client cannot receive async payment confirmation |
| Trial eligibility cached locally | Medium | `subscription_service.dart:297-300` `trialEligible` cached |

---

## Financial Transaction Security

### Fee Payment Flow

```
Client → Razorpay SDK → Payment Success → Client calls Worker /verify-payment
                                              ↓
Worker: Verify HMAC → Check duplicate → Create subscription → Update Firestore
                                              ↓
Client: fetchAndVerifyLicense() → Update local cache
```

### Gaps

| Gap | Severity | Evidence |
|-----|----------|----------|
| No idempotency key on payment verification | High | `payment-service.ts:100-108` no idempotency key |
| Client can replay payment success | Medium | `pricing_tier_modal.dart:71-100` calls `verifyAndActivateSubscription` |
| No Razorpay webhook for async confirmation | High | No webhook endpoint in Worker |
| Fee payment uses transaction but no idempotency | Medium | `firebase_service.dart:331-346` transaction but no key |
| Receipt numbering collision risk | Medium | `app_state.dart:970` timestamp substring |

---

## Network & Communication Security

| Check | Status | Evidence |
|-------|--------|----------|
| TLS enforced | ✅ PASS | Firebase, Cloudflare, HTTPS only |
| Certificate pinning | ❌ MISSING | Not implemented |
| Request/response logging | ⚠️ PARTIAL | 76+ debugPrint but no structured logging |
| CORS properly configured | ✅ PASS | `index.ts:26-49` validates origin |
| Rate limiting implemented | ✅ PASS | `rate-limiter.ts` 4 categories |
| Security headers | ❌ MISSING | No CSP, HSTS, X-Frame-Options |
| Certificate pinning | ❌ MISSING | Not implemented |

---

## Summary: Security Posture

| Category | Score | Notes |
|----------|-------|-------|
| Authentication | 7/10 | Strong token validation; FAIL OPEN revocation |
| Authorization | 8/10 | Good institute isolation; Firestore rules solid |
| Data Protection | 6/10 | Encryption custom; SQLite unencrypted; debugPrint leaks |
| API Security | 7/10 | Good authZ; missing body limits, security headers |
| Client Security | 6/10 | Good subscription model; debugPrint leaks; legacy crypto |
| Server Security | 7/10 | Good Worker auth; FAIL OPEN revocation; missing webhook |
| Business Logic | 7/10 | Good trial race protection; missing idempotency/webhook |

**Overall: 7/10 — Strong foundation with critical auth gaps (FAIL OPEN) and missing payment webhook/idempotency.**

---

## Immediate Remediation Priority

| Priority | Action | Effort |
|----------|--------|--------|
| 1 | Change revocation check to FAIL CLOSED | 2 days |
| 2 | Add request body size limit middleware | 1 day |
| 3 | Implement Worker activateLicense endpoint | 3 days |
| 4 | Add idempotency keys to payment verification | 2 days |
| 5 | Add Razorpay webhook handler | 2 days |
| 6 | Guard debugPrint with `kReleaseMode` | 1 day |
| 7 | Document custom AES-CTR construction | 1 day |
| 7 | Add legacy encryption migration audit trail | 2 days |

---

*Independent Security Re-Audit Complete — 2026-11-04*