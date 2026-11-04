# RyuBreed Academia — Corrected Remediation Plan

**Version:** 2.0.0  
**Date:** 2026-11-04  
**Scope:** Codebase-remediable issues only (excludes external blockers)  
**Constraints:** Firebase Spark, No Functions, No Wrangler, Cloudflare Dashboard deploy  

---

## Remediation Prioritization Framework

| Priority | Criteria | Timeline |
|----------|----------|----------|
| **P0 - Critical** | Data integrity, auth security, DoS prevention | Immediate |
| **P1 - High** | Financial integrity, auth fail-open, payment flow | 1-2 weeks |
| **P2 - Medium** | Operational reliability, observability, data quality | 2-4 weeks |
| **P3 - Low** | Polish, documentation, minor improvements | 1-2 months |

---

## Phase 0: Immediate (Week 1) — Critical Fixes

### CR-DB-002/003: Currency Precision — Migrate to INTEGER Cents
**Effort:** 1 week | **Owner:** Dev | **Risk:** Financial data corruption

```dart
// Current (PROBLEMATIC):
feeDue REAL DEFAULT 0 CHECK (feeDue >= 0),
feePaid REAL DEFAULT 0 CHECK (feePaid >= 0),
amount REAL NOT NULL CHECK (amount > 0),

// Target:
feeDue INTEGER DEFAULT 0 CHECK (feeDue >= 0),  // Store cents
feePaid INTEGER DEFAULT 0 CHECK (feePaid >= 0),
amount INTEGER NOT NULL CHECK (amount > 0),
```

**Migration Strategy:**
1. Add new INTEGER columns (`feeDueCents`, `feePaidCents`, `amountCents`)
2. Backfill: `UPDATE FeePayments SET amountCents = CAST(amount * 100 AS INTEGER)`
3. Add triggers to keep REAL columns in sync during transition
4. Switch app to use INTEGER columns
5. Drop REAL columns after verification

**Acceptance Criteria:**
- [ ] All financial calculations use integer cents
- [ ] No precision loss in fee calculations
- [ ] Existing data migrated without loss
- [ ] 157 tests pass

---

### CR-SEC-003/004: FAIL CLOSED Revocation/Disabled Check
**Effort:** 2 days | **Owner:** Dev | **Risk:** Compromised accounts retain access

```typescript
// Current (FAIL OPEN):
async function checkUserRevocation(env: Env, uid: string): Promise<boolean> {
  try {
    const res = await fetch(...);
    if (!res.ok) return false;  // FAIL OPEN - DANGEROUS
    return user?.disabled === true;
  } catch (e) {
    return false;  // FAIL OPEN - DANGEROUS
  }
}

// Target (FAIL CLOSED):
async function checkUserRevocation(env: Env, uid: string): Promise<{disabled: boolean; error?: string}> {
  try {
    const res = await fetch(...);
    if (!res.ok) {
      // Log error, return error state - caller must handle
      return { disabled: true, error: `Revocation check failed: ${res.status}` };
    }
    return { disabled: user?.disabled === true, error: undefined };
  } catch (e) {
    // Log error, fail closed
    console.error(`Revocation check failed for ${uid}:`, e);
    return { disabled: true, error: e.message };
  }
}

// Caller must handle:
const { disabled, error } = await checkUserRevocation(env, uid);
if (error) {
  throw new UnauthorizedError('Authentication service unavailable. Please try again.');
}
if (disabled) {
  throw new UnauthorizedError('Account has been disabled. Please contact support.');
}
```

**Acceptance Criteria:**
- [ ] Network error → authentication denied (not granted)
- [ ] Firestore error → authentication denied
- [ ] Timeout → authentication denied
- [ ] 19 Worker tests pass + new error case tests

---

### CR-SEC-006: Request Body Size Limit
**Effort:** 1 day | **Owner:** Dev | **Risk:** DoS via large payloads

```typescript
// In index.ts, add before rate limiting:
const MAX_BODY_SIZE = 1024 * 1024; // 1MB

export default {
  async fetch(request: Request, env: Env, ctx: ExecutionContext) {
    const contentLength = request.headers.get('Content-Length');
    if (contentLength && parseInt(contentLength) > MAX_BODY_SIZE) {
      return new Response(JSON.stringify({
        success: false,
        error: { code: 'PAYLOAD_TOO_LARGE', message: 'Request body exceeds 1MB limit' }
      }), {
        status: 413,
        headers: { 'Content-Type': 'application/json' }
      });
    }
    // ... rest of handler
  }
}
```

**Acceptance Criteria:**
- [ ] Requests >1MB return 413
- [ ] Legitimate requests <1MB work normally
- [ ] Rate limiter still applies

---

## Phase 1: High Priority (Week 2-3) — Security & Financial Integrity

### HI-SEC-001: Worker activateLicense Endpoint
**Effort:** 3 days | **Owner:** Dev

```typescript
// subscription-routes.ts
export async function handleActivateLicense(
  request: Request,
  env: Env,
  firestore: FirestoreClient,
  origin = '*'
): Promise<Response> {
  const { user, instituteId } = await authenticateRequest(request, env);
  const body = await request.json().catch(() => ({})) as Record<string, unknown>;
  
  const planId = assertRequiredString(body.planId, 'planId');
  const paymentId = assertRequiredString(body.paymentId, 'paymentId');
  const orderId = assertRequiredString(body.orderId, 'orderId');
  const signature = assertRequiredString(body.signature, 'signature');
  const idempotencyKey = assertRequiredString(body.idempotencyKey, 'idempotencyKey');

  // Check idempotency
  const existing = await firestore.getDocument(`subscription_idempotency/${idempotencyKey}`);
  if (existing) {
    return jsonResponse({ success: true, data: existing.result }, 200, origin);
  }

  const paymentService = new PaymentService(env, firestore);
  const verifyResult = await paymentService.verifyPayment({
    instituteId, planId, paymentId, orderId, signature, userUid: user.uid
  });

  if (verifyResult.success) {
    // Store idempotency result
    await firestore.setDocument(`subscription_idempotency/${idempotencyKey}`, {
      result: verifyResult,
      createdAt: new Date().toISOString()
    });
    return jsonResponse({ success: true, data: verifyResult }, 200, origin);
  }

  return jsonResponse({ success: false, error: verifyResult.error }, 400, origin);
}
```

**Acceptance Criteria:**
- [ ] Endpoint accepts idempotency key
- [ ] Duplicate calls with same key return cached result
- [ ] Verifies Razorpay HMAC before activation
- [ ] 19 Worker tests pass

---

### HI-SEC-002/003: FAIL CLOSED Revocation (Same as CR-SEC-003/004)

---

### HI-BACK-001: Razorpay Credentials Configuration
**Effort:** External | **Owner:** Ops/Finance | **Blocker:** Business registration required

**Action Items:**
- [ ] Business registers with Razorpay
- [ ] Generate Key ID + Key Secret in Razorpay Dashboard
- [ ] Add to Cloudflare Worker secrets: `RAZORPAY_KEY_ID`, `RAZORPAY_KEY_SECRET`
- [ ] Set `ENABLE_PAYMENT_ACTIVATION=true`
- [ ] Test end-to-end: create-order → checkout → verify-payment

---

### HI-SEC-004: Receipt Numbering Collision
**Effort:** 2 days | **Owner:** Dev

```dart
// Current (COLLISION RISK):
final receiptNo = 'REC-${DateTime.now().millisecondsSinceEpoch.toString().substring(5)}';

// Target: UUID-based
import 'dart:uuid';
final receiptNo = 'REC-${Uuid().v4().substring(0, 8).toUpperCase()}';
// Or atomic counter in SQLite:
final receiptNo = 'REC-${(await getNextReceiptNumber()).toString().padLeft(8, '0')}';
```

---

### HI-SEC-009: Legacy Encryption Migration Verification
**Effort:** 2 days | **Owner:** Dev

```dart
// data_cipher.dart - Add migration verification:
static Future<void> migrateLegacyEncryption(SQLiteService db) async {
  final tables = ['FeePayments', 'Students', 'Batches']; // tables with encrypted fields
  for (final table of tables) {
    final rows = await db.queryAll(table);
    for (final row of rows) {
      for (final field of encryptedFields[table] ?? []) {
        final value = row[field] as String?;
        if (value != null && value.startsWith('ENC:') && !value.startsWith('ENC:AES256CTR_HMAC:')) {
          // Legacy XOR format detected
          final decrypted = DataCipher.decrypt(value); // Uses legacy path
          if (decrypted != value) {
            // Re-encrypt with new algorithm
            final reEncrypted = DataCipher.encrypt(decrypted);
            await db.update(table, {field: reEncrypted}, 'id', row['id'] as String);
            // Log migration for audit
            await logMigration(table, row['id'] as String, field, 'XOR_to_AES_CTR_HMAC');
          }
        }
      }
    }
  }
}
```

---

### HI-SEC-010: No Idempotency on Payment Verification
**Effort:** 2 days | **Owner:** Dev

```typescript
// payment-service.ts
async verifyPayment(params: { idempotencyKey: string; ... }) {
  // Check idempotency
  const existing = await this.firestore.getDocument(`subscription_idempotency/${params.idempotencyKey}`);
  if (existing) return existing.result;

  // ... verify HMAC ...

  // Store result with idempotency key
  await this.firestore.setDocument(`subscription_idempotency/${params.idempotencyKey}`, {
    result: verifyResult,
    createdAt: new Date().toISOString()
  });

  return verifyResult;
}
```

---

## Phase 2: Medium Priority (Week 3-6) — Operational Reliability

### MED-DB-001: Automated Backup/Restore
**Effort:** 1 week | **Owner:** Dev

```dart
// Settings screen - Add Export/Import feature:
Future<void> exportDatabase() async {
  final db = await SQLiteService().database;
  final tables = ['Students', 'Batches', 'FeePayments', 'FeeStructures', 
                  'AttendanceRecords', 'Homework', 'Tests', 'Notices', 
                  'HomeworkSubmissions', 'StudyMaterials', 'Chapters', 
                  'LessonPlans', 'Notifications', 'Settings', 'SyncLogs', 'DeletedRecords'];
  
  final export = <String, dynamic>{};
  for (final table of tables) {
    export[table] = await db.query(table);
  }
  
  final json = jsonEncode(export);
  // Share via platform file picker
}

Future<void> importDatabase(String json) async {
  final data = jsonDecode(json) as Map<String, dynamic>;
  final db = await SQLiteService().database;
  await db.transaction((txn) async {
    for (final entry in data.entries) {
      for (final row of entry.value) {
        await txn.insert(entry.key, row, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    }
  });
}
```

---

### MED-DB-002: Migration Data Loss Fix
**Effort:** 3 days | **Owner:** Dev

```dart
// sqlite_service.dart - Fix v4 migration:
if (oldVersion < 4) {
  // DO NOT use CREATE TABLE IF NOT EXISTS Settings
  // Settings already exists from v1 - use ALTER TABLE if needed
  // Only add columns that don't exist:
  try { await db.execute("ALTER TABLE FeePayments ADD COLUMN status TEXT DEFAULT 'pending'"); } catch (_) {}
  // ... other columns
  
  // Create new tables without IF NOT EXISTS:
  await db.execute('CREATE TABLE Notifications (...);');
  await db.execute('CREATE TABLE SyncLogs (...);');
  await db.execute('CREATE TABLE DeletedRecords (...);');
}
```

---

### MED-DB-004/005/006: Pagination Implementation
**Effort:** 1 week | **Owner:** Dev

```dart
// BaseRepository - Add pagination:
Future<List<T>> queryPage({
  int limit = 50,
  int offset = 0,
  String? where,
  List<dynamic>? whereArgs,
  String? orderBy,
}) async {
  final db = await database;
  final sql = 'SELECT * FROM $tableName ${where != null ? "WHERE $where" : ""} ${orderBy != null ? "ORDER BY $orderBy" : ""} LIMIT $limit OFFSET $offset';
  final results = await db.rawQuery(sql, whereArgs);
  return results.map((e) => _fromMap(e)).toList();
}

// Provider pagination:
final studentsProvider = AsyncNotifierProvider.autoDispose<PaginatedStudentsNotifier, PaginatedResult<StudentModel>>(...);
```

---

### MED-DB-007/008: Denormalized Data
**Effort:** 2 days | **Owner:** Dev

- `attachments` in Homework/Tests/Notices → JSON strings → normalize to separate tables or document
- `readBy` in Notices/Notifications → JSON map → normalize to `NoticeReads` table

---

### MED-SEC-001: Structured Logging
**Effort:** 2 days | **Owner:** Dev

```dart
// lib/core/logging/logger.dart
import 'package:logging/logging.dart';

class AppLogger {
  static final _logger = Logger('RyuBreed');
  
  static void init() {
    Logger.root.level = kReleaseMode ? Level.INFO : Level.ALL;
    Logger.root.onRecord.listen((record) {
      final msg = {
        'timestamp': record.time.toIso8601String(),
        'level': record.level.name,
        'logger': record.loggerName,
        'message': record.message,
        'error': record.error?.toString(),
        'stackTrace': record.stackTrace?.toString(),
      };
      if (kReleaseMode) {
        // Send to Sentry/DataDog
        // Sentry.addBreadcrumb(Breadcrumb(data: msg));
      } else {
        print(jsonEncode(msg));
      }
    });
  }
  
  static void info(String msg, [Map<String, dynamic>? data]) => _logger.info(msg, data);
  static void warning(String msg, [dynamic error, StackTrace? stack]) => _logger.warning(msg, error, stack);
  static void severe(String msg, [dynamic error, StackTrace? stack]) => _logger.severe(msg, error, stack);
}

// Replace all debugPrint with:
AppLogger.info('Sync started', {'instituteId': id});
AppLogger.warning('Sync conflict', {'localModified': local, 'remoteModified': remote});
AppLogger.severe('Sync failed', error, stackTrace);
```

---

### MED-SEC-002/003/004/005/006/007/008/009/010/011/012/013/014
**Effort:** 2 weeks | **Owner:** Dev

| Issue | Fix |
|-------|-----|
| Admin CSRF on API | Add CSRF middleware to all POST/PUT/DELETE routes in `admin.js` |
| Cross-institute testing | Add Firebase Emulator test suite |
| Session secret default | Remove default; require `SESSION_SECRET` env |
| Request body size limit | See CR-SEC-006 |
| Stack traces in errors | Sanitize in `errors.ts` production |
| API versioning | Add `/v1/` prefix to all routes |
| Cron hourly misses intra-hour | Add sub-hour expiry check in `expiry-service.ts` |
| Admin grant/revoke idempotency | Add idempotency keys to admin routes |
| FCM exponential backoff | Implement in `expiry-service.ts:sendNotificationIfPending` |
| XSS in EJS | Replace `<%- body %>` with `<%= body %>` or sanitize |
| In-memory rate limiter | Use Redis or Cloudflare KV |
| Single CSRF token | Rotate per request |
| Admin bypasses Worker | Route admin mutations via Worker API |

---

## Phase 3: Low Priority (Month 2+) — Polish & Documentation

### LOW-001: Hardcoded Colors
Move all hardcoded colors to `app_theme.dart` theme extensions.

### LOW-002: Unused Validators
Remove or use validators in `validators.dart`.

### LOW-003: Health Checks
Add dependency checks to `/health` endpoints (Firestore, Worker, Dashboard).

### LOW-004: API Documentation
Generate OpenAPI spec from Worker routes.

### LOW-005/006: Naming & Schema Docs
Standardize naming; generate ERD from schema.

### LOW-007: Performance Monitoring
Add Firebase Performance or custom metrics.

### LOW-008: Reduce Motion
Respect `MediaQuery.of(context).disableAnimations` in animations.

---

## External Blockers (Cannot Fix in Codebase)

| Blocker | Issue | Resolution |
|---------|-------|------------|
| Razorpay Credentials | PRD-BACK-CRIT-001 | Business registration + Worker secrets |
| CI/CD Pipeline | PRD-DEVOPS-CRIT-001 | GitHub Actions workflows |
| Firebase Projects | PRD-DEVOPS-CRIT-003 | Create dev/staging/prod projects |
| Firebase Blaze Plan | PRD-DEVOPS-CRIT-004 | Upgrade + budget alerts |
| Observability | PRD-DEVOPS-CRIT-006 | Sentry + UptimeRobot |
| Firestore Backup | PRD-DEVOPS-CRIT-007 | PITR + daily exports (requires Blaze) |
| Staging Environment | PRD-QA-CRIT-001/002/003 | Staging Worker/Dashboard/Firebase |

---

## Implementation Tracking

| Phase | Issues | Target Date | Status |
|-------|--------|-------------|--------|
| Phase 0 (Critical) | 3 | Week 1 | 🔄 In Progress |
| Phase 1 (High) | 8 | Week 2-3 | ⏳ Pending |
| Phase 2 (Medium) | 14 | Week 3-6 | ⏳ Pending |
| Phase 3 (Low) | 8 | Month 2+ | ⏳ Pending |
| **Total Codebase Issues** | **33** | | |

---

## Acceptance Criteria Summary

| Phase | Criteria |
|-------|----------|
| Phase 0 | Currency INTEGER; FAIL CLOSED revocation; 1MB body limit; 157 tests pass |
| Phase 1 | Worker activateLicense; Razorpay configured; Receipt UUID; Idempotency keys; 19 Worker tests pass |
| Phase 2 | Export/Import works; Migrations clean; Pagination on 4 providers; Structured logging; 157 tests pass |
| Phase 3 | Colors centralized; Health checks; OpenAPI spec; ERD generated; 157 tests pass |

---

## Risk Register

| Risk | Likelihood | Impact | Mitigation |
|------|------------|--------|------------|
| Currency migration data loss | Medium | High | Transactional backfill + verification |
| FAIL CLOSED breaks legitimate users | Low | High | Circuit breaker + alerting |
| Razorpay credentials delay | High | Blocker | Parallel dev with mock |
| Migration v4 data loss | Medium | High | Test on production-like data first |
| Load testing reveals new bottlenecks | Medium | Medium | Profile before/after each phase |

---

*Remediation Plan Complete — 2026-11-04*