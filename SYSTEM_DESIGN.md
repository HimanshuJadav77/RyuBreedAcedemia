# RYUBREED ACADEMIA — TECHNICAL SYSTEM DESIGN SPECIFICATION

**Document Version:** 1.2.0 (Phase 0.2 Final Baseline Reconciliation)  
**Effective Date:** 2026-11-07  
**Status:** Authoritative Technical Design Specification (Frozen for Phase 1 Autonomous Implementation)  
**Associated Architecture Contract:** `ARCHITECTURE.md` (v1.2.0)  
**Authoritative Register Reference:** `REPORT.txt` Canonical Defect Register ([REG-IMPL-01] through [REG-EXT-01])  
**Evidence Baseline:** Independent Implementation Audit Report (`REPORT.txt`)  

---

## SECTION A: FLUTTER APPLICATION DESIGN

### 1. Entry Point and Initialization Sequence (`lib/main.dart`)
1. **Flutter Engine Binding**: `WidgetsFlutterBinding.ensureInitialized()` is executed synchronously.
2. **SQLite Factory Setup**: `SQLiteService.ensureFactoryInitialized()` assigns platform-specific database factories:
   - Native (Android, iOS, Windows): `sqflite` / `sqflite_common_ffi`
   - Web: `sqflite_common_ffi_web` (WASM SQLite)
3. **Database Integrity Check**: On app boot, `SQLiteService().checkIntegrity()` executes `PRAGMA integrity_check` to detect corrupted pages or invalid B-tree indexes before UI loads.
4. **Firebase Core Bootstrap**: `Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform)` initializes the `ryubreedacedemia` Firebase project.
5. **Firestore Offline Persistence**:
   - Native platforms: `FirebaseFirestore.instance.settings = Settings(persistenceEnabled: true)`
   - Web platform: Left disabled to prevent IndexedDB multi-tab lock contentions and hot-restart freezes.
6. **Error Boundary Setup**:
   - `FlutterError.onError`: Framework rendering exception handler.
   - `PlatformDispatcher.instance.onError`: Uncaught asynchronous/platform channel errors.
   - `runZonedGuarded`: Zone-level isolation.
7. **App Root**: Mounts `ProviderScope` wrapping `RyuBreedAcademiaApp`.

```mermaid
sequenceDiagram
    autonumber
    participant Main as main()
    participant SQLite as SQLiteService
    participant FB as Firebase Core
    participant FS as Cloud Firestore
    participant App as RyuBreedAcademiaApp

    Main->>SQLite: ensureFactoryInitialized()
    Main->>SQLite: checkIntegrity() (PRAGMA integrity_check)
    Main->>FB: initializeApp(DefaultFirebaseOptions)
    alt is Native Platform (Android/iOS/Desktop)
        Main->>FS: configure settings(persistenceEnabled: true)
    else is Web Platform
        Main->>FS: skip persistence (SQLite WASM is primary)
    end
    Main->>App: runApp(ProviderScope(RyuBreedAcademiaApp))
```

### 2. Routing and Navigation (`lib/routes/app_routes.dart` & `lib/main.dart`)
- **Router Implementation**: `GoRouter` v15.1.3 configured with `refreshListenable: appState`.
- **Top-Level Route Manifest**:
  - `/splash`: SplashScreen (mobile-only startup screen).
  - `/login`: LoginScreen (Email/Password, Register tab, Password Reset).
  - `/portal-login`: PortalLoginScreen (Student/Parent web portal entry).
  - `/parent-student-portal`: ParentStudentPortal (Read-only student dashboard).
  - Authenticated Shell Routes (wrapped inside `AppShell` with `NoTransitionPage`):
    - `/` (Index 0): Dashboard
    - `/students` (Index 1): Students
    - `/batches` (Index 2): Batches
    - `/attendance` (Index 3): Attendance
    - `/fees` (Index 4): Fees & Invoices
    - `/academics` (Index 5): Academics (Homework, Tests, Study Material)
    - `/notices` (Index 6): Notices & Announcements
    - `/reports` (Index 7): Executive Reports
    - `/staff` (Index 8): Staff Directory
    - `/scheduling` (Index 9): Timetables & Holidays
    - `/settings` (Index 10): Institute Settings, Backup & Restore
- **Navigation Guard (`_guardRedirect`)**:
  - Unauthenticated requests to protected shell routes -> Redirected to `/login`.
  - Authenticated user visiting `/login` or `/splash` -> Automatically redirected to `/`.

### 3. Feature and Module Organization
```
lib/
├── app/navigation/            # AppShell, Navigation Drawer & Bar, Screen Factory
├── core/
│   ├── security/              # AppLogger, DataCipher (AES-GCM + HMAC)
│   ├── subscription/          # SubscriptionService, ApiClient, FeatureGuard, Models
│   ├── ui/                    # EmptyView, ErrorView, LoadingView
│   └── validation/            # Field validators (email, phone, currency)
├── database/                  # SQLiteService and Platform Database Providers
├── features/                  # Domain Feature Modules (Presentation, Forms, Sheets)
├── models/                    # Immutable Domain Data Models (StudentModel, FeeModel, etc.)
├── providers/                 # Riverpod StateNotifiers and Providers
├── repositories/              # Local SQLite Repositories (BaseRepository abstraction)
├── routes/                    # AppRoutes definition and index converters
├── screens/                   # Top-level standalone screens (Login, Splash, PricingModal)
├── services/                  # Cross-cutting services (SyncManager, BackupService, PdfService)
├── state/                     # AppState (Global ChangeNotifier for session and theme)
├── theme/                     # AppTheme (Light Material 3 & AMOLED Dark theme)
└── widgets/                   # Shared Modern UI widgets (GlassContainer, StatCard)
```

### 4. Riverpod State Management and Data Flow
- **Data Flow Pattern**:
  1. Presentation widgets consume domain providers via `ref.watch(studentsProvider)`.
  2. User actions invoke provider methods (e.g., `ref.read(studentsProvider.notifier).addStudent(...)`).
  3. Notifiers delegate mutations to underlying Repositories (`StudentRepository`).
  4. Repositories execute SQL queries via `SQLiteService` with standard disk I/O latency.
  5. Notifier updates its immutable state (`state = AsyncValue.data(...)`), triggering clean widget rebuilds.
  6. Simultaneously, `SyncManager` is notified of dirty local records (`syncStatus = 0`).

```mermaid
graph TD
    UI["Widget Presentation<br/>(e.g., StudentsScreen)"]
    NOTIFIER["Riverpod Notifier<br/>(StudentsNotifier)"]
    REPO["Domain Repository<br/>(StudentRepository)"]
    SQLITE["Local SQLite DB<br/>(Students Table)"]
    SYNC["SyncManager<br/>(Background Push)"]
    CLOUD["Cloud Firestore<br/>(/institutes/{id}/students)"]

    UI -->|"1. User taps Add Student"| NOTIFIER
    NOTIFIER -->|"2. Invoke repository.addStudent()"| REPO
    REPO -->|"3. INSERT INTO Students (syncStatus=0)"| SQLITE
    SQLITE -->|"4. Return inserted row"| REPO
    REPO -->|"5. Return StudentModel"| NOTIFIER
    NOTIFIER -->|"6. State update (AsyncData)"| UI
    NOTIFIER -.->|"7. Trigger background sync"| SYNC
    SYNC -->|"8. Push dirty chunk (400 records)"| CLOUD
    CLOUD -->|"9. Firestore 200 OK"| SYNC
    SYNC -->|"10. UPDATE Students SET syncStatus=1"| SQLITE
```

### 5. Repositories and Services Responsibilities
- `BaseRepository<T>`: Abstract CRUD interface defining standard query, insert, update, and delete methods.
- `StudentRepository`: Manages student queries, search by name/phone/roll, batch filtering, and roll-no collisions.
- `BatchRepository`: Manages course batches, calculates student enrollment counts dynamically.
- `AttendanceRepository`: Manages roll-call logs, computes daily attendance percentages.
- `FeeRepository`: Manages fee payment records, receipts, and student pending dues.
- `AcademicRepository`: Manages homework assignments, test marks, and study materials.
- `NoticeRepository`: Manages published announcements and target filters.
- `SchedulingRepository`: Manages timetable periods, assigned teachers, and academic calendar holidays.
- `DataCipher`: Provides client-side cryptographic encryption (AES-256-GCM + HMAC-SHA256) for sensitive student and financial notes before storing in SQLite.

### 6. SQLite Initialization, Schemas, and Relationships
- **Referential Integrity**: Supported via foreign keys bound to `Settings(key)` or parent entities with `ON DELETE CASCADE`.
- **Entity Relationships**:
  - `Batches` (1) <---> (N) `Students` (`batch` references `Batches.name`)
  - `Batches` (1) <---> (1) `FeeStructures` (`batchId` references `Batches.id`)
  - `Students` (1) <---> (N) `FeePayments` (`studentId` references `Students.id`)
  - `Students` (1) <---> (N) `AttendanceRecords` (`studentId` references `Students.id`)
  - `Homework` (1) <---> (N) `HomeworkSubmissions` (`homeworkId` references `Homework.id`)

### 7. CRUD Execution Flow & Offline Guarantees
- Every create, read, update, or delete operation writes to SQLite synchronously.
- Transactions (`db.transaction(...)`) are utilized for multi-entity writes (e.g., creating a student and recording initial admission fees).
- Offline operation is 100% first-class: the application never blocks the UI waiting for a network acknowledgment.

---

## SECTION B: FIREBASE INTEGRATION & SECURITY DESIGN

### 1. Authentication Lifecycle
- Handled in `lib/services/firebase_service.dart`.
- `registerInstitute()`:
  1. Creates user with `createUserWithEmailAndPassword()`.
  2. Writes root institute profile document to `/institutes/{uid}` with `createdAt: FieldValue.serverTimestamp()`.
  3. Dispatches verification email via `sendEmailVerification()`.
  4. Calls `SubscriptionService.instance.startTrial(uid)` asynchronously (lines 65-77).
- `signInInstitute()`: Authenticates credentials and synchronizes rotated FCM tokens via `updateFcmToken()`.
- Session token generation: `user.getIdToken()` supplies cryptographic JWTs for Cloudflare Worker authorization.

### 2. Firestore Document Paths and Schemas
| Path Pattern | Purpose | Client Read | Client Write | Server Write | Authority / Writer |
|---|---|---|---|---|---|
| `/institutes/{id}` | Root Profile | Owner | Owner (Restricted) | Worker / Admin | Worker updates subscription fields; Owner updates profile |
| `/institutes/{id}/license/current` | License Mirror | Owner | DENIED (`allow write: if false`) | Cloudflare Worker | **Cloudflare Worker EXCLUSIVELY** |
| `/institutes/{id}/settings/fcm` | FCM Push Token | Owner | Owner | Cloudflare Worker | Flutter client syncs token; Worker pushes FCM |
| `/institutes/{id}/subscription_orders/{orderId}` | Razorpay Order | Owner | DENIED (`allow write: if false`) | Cloudflare Worker | **Cloudflare Worker EXCLUSIVELY** |
| `/institutes/{id}/processed_payments/{payId}` | Captured Payment | Owner | DENIED (`allow write: if false`) | Cloudflare Worker | **Cloudflare Worker EXCLUSIVELY** |
| `/institutes/{id}/students/{studentId}` | Academic Student | SyncManager / Portal | SyncManager (`batch.set`) | **NONE** | **Flutter Client (`SyncManager`) Direct** |
| `/institutes/{id}/batches/{batchId}` | Academic Batch | SyncManager / Portal | SyncManager (`batch.set`) | **NONE** | **Flutter Client (`SyncManager`) Direct** |
| `/institutes/{id}/feeStructures/{fsId}` | Fee Structure | SyncManager / Portal | SyncManager (`batch.set`) | **NONE** | **Flutter Client (`SyncManager`) Direct** |
| `/institutes/{id}/feePayments/{payId}` | Fee Payment | SyncManager / Portal | SyncManager (`batch.set`) | **NONE** | **Flutter Client (`SyncManager`) Direct** |
| `/institutes/{id}/attendanceRecords/{recId}` | Attendance Log | SyncManager / Portal | SyncManager (`batch.set`) | **NONE** | **Flutter Client (`SyncManager`) Direct** |
| `/institutes/{id}/attendance/{attId}` | Batch Roll Doc | SyncManager / Portal | SyncManager (`batch.set`) | **NONE** | **Flutter Client (`SyncManager`) Direct** |
| `/institutes/{id}/fees/{feeId}` | Fee Receipt Doc | SyncManager / Portal | SyncManager (`batch.set`) | **NONE** | **Flutter Client (`SyncManager`) Direct** |
| `/institutes/{id}/homeworks/{hwId}` | Homework Item | SyncManager / Portal | SyncManager (`batch.set`) | **NONE** | **Flutter Client (`SyncManager`) Direct** |
| `/institutes/{id}/tests/{testId}` | Test / Exam | SyncManager / Portal | SyncManager (`batch.set`) | **NONE** | **Flutter Client (`SyncManager`) Direct** |
| `/institutes/{id}/notices/{noticeId}` | Notice Item | SyncManager / Portal | SyncManager (`batch.set`) | **NONE** | **Flutter Client (`SyncManager`) Direct** |
| `/institutes/{id}/timetables/{ttId}` | Timetable Entry | SyncManager / Portal | SyncManager (`batch.set`) | **NONE** | **Flutter Client (`SyncManager`) Direct** |
| `/institutes/{id}/notifications/{notifId}` | Notification | SyncManager / Portal | SyncManager (`batch.set`) | **NONE** | **Flutter Client (`SyncManager`) Direct** |
| `/institutes/{id}/homeworkSubmissions/{subId}` | Homework Sub | SyncManager / Portal | SyncManager (`batch.set`) | **NONE** | **Flutter Client (`SyncManager`) Direct** |
| `/institutes/{id}/studyMaterials/{matId}` | Study Material | SyncManager / Portal | SyncManager (`batch.set`) | **NONE** | **Flutter Client (`SyncManager`) Direct** |
| `/institutes/{id}/chapters/{chapId}` | Chapter Item | SyncManager / Portal | SyncManager (`batch.set`) | **NONE** | **Flutter Client (`SyncManager`) Direct** |
| `/institutes/{id}/lessonPlans/{lpId}` | Lesson Plan | SyncManager / Portal | SyncManager (`batch.set`) | **NONE** | **Flutter Client (`SyncManager`) Direct** |
| `/institutes/{id}/holidays/{holId}` | Holiday Item | SyncManager / Portal | SyncManager (`batch.set`) | **NONE** | **Flutter Client (`SyncManager`) Direct** |

> [!IMPORTANT]
> **Academic Data Authority Invariant:**
> Cloudflare Worker does NOT read, write, or manage academic records (students, batches, attendance, fees, homework, etc.).
> Academic records are written and read directly by the Flutter client (`SyncManager` and `BackupService`) using the Firebase Firestore SDK,
> protected by Firestore Security Rules (`request.auth.uid == instituteId` with active subscription or 7-day grace period).

### 3. Server-Authoritative License Document Schema (`/license/current`)
```json
{
  "licenseKey": "LIC-TRIAL-A1B2C3D4-2026",
  "planId": "smart199",
  "status": "active",
  "isTrial": true,
  "isLifetime": false,
  "paymentId": "pay_live_sample123",
  "activatedAt": "2026-11-07T12:00:00.000Z",
  "validUntil": "2026-11-14T12:00:00.000Z",
  "updatedAt": "2026-11-07T12:00:00.000Z"
}
```

### 4. Firestore Security Rules Logic & `validUntil` Defect Analysis
- Strict authorization rule `canAccessInstituteSync(instituteId)` in `firestore.rules`:
  ```javascript
  function canAccessInstituteSync(instituteId) {
    return isInstituteOwner(instituteId) && hasActiveSubscription(instituteId);
  }

  function hasActiveSubscription(instituteId) {
    return hasActiveLicenseDoc(instituteId) || isInitialGracePeriod(instituteId);
  }

  function hasActiveLicenseDoc(instituteId) {
    let licenseDocPath = /databases/$(database)/documents/institutes/$(instituteId)/license/current;
    return exists(licenseDocPath) &&
      get(licenseDocPath).data.status in ['active', 'trial'] &&
      (
        !('validUntil' in get(licenseDocPath).data) ||
        !(get(licenseDocPath).data.validUntil is timestamp) ||
        get(licenseDocPath).data.validUntil > request.time
      );
  }

  function isInitialGracePeriod(instituteId) {
    let instituteDocPath = /databases/$(database)/documents/institutes/$(instituteId);
    return exists(instituteDocPath) &&
      'createdAt' in get(instituteDocPath).data &&
      get(instituteDocPath).data.createdAt is timestamp &&
      get(instituteDocPath).data.createdAt <= request.time &&
      request.time < get(instituteDocPath).data.createdAt + duration.value(7, 'd');
  }
  ```
- **Critical Policy Defect (CR-6)**:
  Lines 96-97 above allow documents without a `validUntil` field (`!('validUntil' in ...)`) or where `validUntil` is not a timestamp to evaluate to `true` (valid). This is an **implementation defect** that violates fail-closed security.
  **Target Intended Policy**: If `validUntil` is absent or malformed, the rule must strictly evaluate to `false` (fail-closed), unless an explicit server field `isLifetime == true` is present.

---

## SECTION C: SYNCHRONIZATION ENGINE DESIGN (`lib/sync/sync_manager.dart`)

### 1. Dual-Phase Bidirectional Engine
- **Phase 1: Local-to-Cloud Push**:
  - Queries local SQLite tables where `syncStatus = 0`.
  - Splits dirty rows into chunks of 400 (under Firestore's 500-op limit).
  - Generates Firestore `WriteBatch`.
  - Sets each document at `/institutes/{instituteId}/{collection}/{docId}`, stripping `syncStatus` and setting `lastModified`.
  - Commits batch; upon 200 OK, executes `markAsSynced(table, pk, docId)` setting `syncStatus = 1`.
  - Processes `DeletedRecords`: sets `{ isDeleted: true, deletedAt, lastModified }` in Firestore, then deletes rows from SQLite `DeletedRecords`.
- **Phase 2: Cloud-to-Local Pull**:
  - Fetches `last_sync_timestamp_$instituteId` from local settings.
  - Queries each subcollection where `lastModified > lastSyncTs`.
  - Sanitizes data via `_sanitizeRemoteData()` (converting Firestore `Timestamp` objects to epoch millisecond integers).
  - Evaluates tombstone deletions: if `isDeleted == true`, checks whether local edit is newer. If local edit is older, removes row from SQLite; if local edit is newer, keeps local edit.
  - Calls `SQLiteService.insertOrUpdateFromRemote(table, data, pk)` with `syncStatus = 1`.
- **Phase 3: State Commitment**:
  - Updates `last_successful_sync_date_$instituteId` (YYYY-MM-DD).
  - Updates `last_sync_timestamp_$instituteId` (epoch milliseconds).
  - Records execution summary in `SyncLogs`.

```mermaid
graph TD
    START([Trigger Sync]) --> AUTH_CHECK{Authenticated?}
    AUTH_CHECK -- No --> EXIT_OFFLINE([Return SyncStatus.offline])
    AUTH_CHECK -- Yes --> ENTITLED_CHECK{Subscription/Grace Active?}
    ENTITLED_CHECK -- No --> EXIT_DISABLED([Return SyncStatus.offline - Unlicensed])
    ENTITLED_CHECK -- Yes --> PUSH_PHASE[Phase 1: Push Dirty SQLite Rows in 400-item Chunks]
    PUSH_PHASE --> TOMBSTONE_PHASE[Push Tombstone Deletions from DeletedRecords]
    TOMBSTONE_PHASE --> PULL_PHASE[Phase 2: Pull Remote Docs where lastModified > lastSyncTs]
    PULL_PHASE --> SANITIZE[Sanitize Timestamps to Epoch Milliseconds]
    SANITIZE --> CONFLICT_CHECK{Local Edit Newer than Remote Delete?}
    CONFLICT_CHECK -- Yes --> PRESERVE_LOCAL[Preserve Local Edit]
    CONFLICT_CHECK -- No --> COMMIT_SQLITE[Commit Remote Changes with syncStatus=1]
    PRESERVE_LOCAL --> COMMIT_SQLITE
    COMMIT_SQLITE --> RECORD_STATE[Phase 3: Update last_sync_timestamp in Settings]
    RECORD_STATE --> FINISH([Return SyncStatus.success])
```

### 2. Conflict Resolution Rules
- **Rule 1 (Monotonic Timestamp Priority)**: If local and remote documents have both changed, the document with higher `lastModified` timestamp wins.
- **Rule 2 (Local Edit vs Remote Deletion)**: If remote document has `isDeleted: true` at timestamp $T_{\text{del}}$, but local document has `syncStatus = 0` with `lastModified` $T_{\text{local}} > T_{\text{del}}$, the local edit survives and will be pushed on the next sync cycle.
- **Rule 3 (Zero Echo Sync)**: Ingested remote records are saved with `syncStatus = 1`. The push engine never uploads records pulled from the cloud.

---

## SECTION D: BACKUP, RESTORE AND SYNC WORKFLOWS

The RyuBreed Academia architecture strictly establishes three separate, non-overlapping data mobility workflows:

### WORKFLOW 1: LOCAL DATABASE JSON BACKUP (SQLite -> JSON File)
- **1. Entry Point**: `SettingsScreen._exportDatabaseBackup(state)` -> `BackupService.exportFullBackup()`.
- **2. Source of Data**: Local SQLite database tables (`Students`, `Batches`, `FeeStructures`, etc.) and designated `Settings` keys.
- **3. Destination**: Structured in-memory JSON map / downloadable JSON file (`ryubreed_backup_v2`).
- **4. Execution Method**: Synchronous sequential table queries filtered by current `instituteId`.
- **5. Transaction Behavior**: Read-only operations; no database locks held.
- **6. Data Validation**: Asserts non-empty table responses and wraps with metadata versioning (`format: ryubreed_backup_v2`, `version: 2`).
- **7. Record ID Preservation**: Exact SQLite primary keys (`id`) are serialized verbatim into JSON.
- **8. Foreign-Key Relationships**: Naturally preserved via ID references between exported arrays.
- **9. Conflict Behavior**: N/A (read-only export).
- **10. Error Handling**: Individual table query failures are caught, logged via `AppLogger`, and recorded with `0` records without aborting remaining tables.
- **11. Recovery Behavior**: Returns partial export if individual table reads fail.
- **12. Verification Status**: **IMPLEMENTED AND VERIFIED (UNIT TESTS)** (`test/settings_test.dart`).

### WORKFLOW 2: LOCAL DATABASE JSON RESTORE (JSON File -> SQLite)
- **1. Entry Point**: `SettingsScreen._handleImportDatabaseBackup(state)` -> `BackupService.importFullBackup(backupData, instituteId)`.
- **2. Source of Data**: Imported JSON map (`backupData['data']`).
- **3. Destination**: Local SQLite database tables.
- **4. Execution Method**: Atomic transaction loop inside `db.transaction((txn) async { ... })`.
- **5. Transaction Behavior**: Full atomic transaction rollback via `txn` if any unhandled error occurs.
- **6. Data Validation**: Dynamic column filtering via `PRAGMA table_info($table)` ensures unknown JSON keys cannot cause SQL syntax errors or schema injection.
- **7. Record ID Preservation**: Original primary keys (`id`) preserved. Active user's `instituteId` is rebound to prevent cross-account collisions.
- **8. Foreign-Key Relationships**: Tables imported in dependency order (`Batches` before `Students`, `FeeStructures` before `FeePayments`).
- **9. Conflict Behavior**: `ConflictAlgorithm.replace` used on `txn.insert` to upsert records. Imported rows are tagged `syncStatus = 0` so changes propagate to Firestore when online.
- **10. Error Handling**: Catches malformed JSON formats (missing `data` key) and aborts early; database errors trigger transaction rollback.
- **11. Recovery Behavior**: On transaction rollback, the pre-import SQLite state remains completely untouched.
- **12. Verification Status**: **IMPLEMENTED AND VERIFIED (UNIT TESTS)** (`test/settings_test.dart`).

### WORKFLOW 3: CLOUD SYNCHRONIZATION AND FULL CLOUD RESTORE (SQLite <-> Firestore)
- **1. Entry Point**:
  - Routine Sync: Background scheduler / `SettingsScreen._handleSyncNow(state)` -> `SyncManager.performSync()`.
  - Full Restore: `SettingsScreen._handleRestoreCloudData(state)` -> `SyncManager.pullInitialDataFromCloud()`.
- **2. Source of Data**:
  - Sync Push: Local SQLite rows with `syncStatus = 0`.
  - Sync Pull: Firestore subcollections `/institutes/{instituteId}/{collection}` where `lastModified > lastSyncTs`.
  - Full Restore: Complete set of documents across all 13 Firestore subcollections under `/institutes/{instituteId}/*`.
- **3. Destination**:
  - Sync Push: Cloud Firestore.
  - Sync Pull / Full Restore: Local SQLite database tables.
- **4. Execution Method**:
  - Push: Firestore `WriteBatch` chunks of 400 operations.
  - Pull / Restore: Asynchronous document queries iterated sequentially.
- **5. Transaction Behavior**:
  - Push: Atomic per 400-document Firestore batch.
  - Pull / Restore: Row-by-row atomic `insertOrUpdateFromRemote` with `syncStatus = 1`.
- **6. Data Validation**: `_sanitizeRemoteData()` converts Firestore `Timestamp` objects into epoch millisecond integers before SQLite insertion.
- **7. Record ID Preservation**: Document IDs preserved via `data[pk] = doc.id`.
- **8. Foreign-Key Relationships**: Full restore queries collections in strict dependency order (`Batches` -> `Students` -> `FeeStructures` -> `FeePayments` -> `Homework` -> `HomeworkSubmissions`).
- **9. Conflict Behavior**:
  - Routine Sync: Monotonic Last-Write-Wins based on `lastModified`. Local unsynced edits newer than remote tombstones survive.
  - Full Restore: Existing rows updated; new rows inserted. In-memory Riverpod providers refreshed via `ref.invalidate(...)`.
- **10. Error Handling**:
  - Permission denials tracked via `permissionDeniedCount`. Returns explicit user error if all subcollections are denied.
  - Individual document parsing failures logged without aborting entire collection pull.
- **11. Recovery Behavior**: If network fails during pull, partial commits remain clean in SQLite (`syncStatus = 1`); sync resumes on next connection.
- **12. Verification Status**: **IMPLEMENTED (SOURCE CONFIRMED); NOT RUNTIME E2E VERIFIED (CR-3)**. (No populated SQLite -> Firestore -> empty SQLite test executed with live cloud).

---

## SECTION E: SUBSCRIPTION AND LICENSING BACKEND DESIGN

### 1. Subscription Lifecycle
- **Initial Registration**: Institute registers -> 7-Day Initial Grace Period active in `firestore.rules`.
- **Automatic Trial Creation**: Worker writes `/subscription_trials/{instituteId}` and creates `/institutes/{instituteId}/license/current` with `status: 'active'`, `isTrial: true`, duration 7 days.
- **Paid Purchase**: User completes Razorpay checkout -> Worker verifies HMAC signature -> Updates `/license/current` with `status: 'active'`, `isTrial: false`, valid for 30 or 365 days.
- **Expiration**: Worker hourly cron detects `validUntil < now` -> Updates `/license/current` to `status: 'expired'`. Firestore Security Rules automatically deny cloud sync.

### 2. Trial Provisioning Architecture & Current Limitations (CR-5)
- **Current Asynchronous Implementation**:
  In `FirebaseService.registerInstitute`, trial provisioning is initiated asynchronously:
  ```dart
  // Automatically provision backend trial license mirror doc
  try {
    unawaited(
      SubscriptionService.instance.startTrial(uid).then((success) {
        if (!success) {
          AppLogger.warning('Initial trial provisioning notice: backend trial start returned false for institute $uid');
        }
      }).catchError((e) {
        AppLogger.warning('Initial trial provisioning error for institute $uid', e);
      }),
    );
  } catch (e) {
    AppLogger.warning('Failed to schedule trial provisioning', e);
  }
  ```
- **Identified Failure Mode (CR-5)**:
  Because this call is `unawaited`, registration succeeds even if the Worker backend is down or network connectivity fails. While the 7-day initial grace period protects the user during the first week, after 7 days, cloud access is abruptly terminated because `/license/current` was never written. The failure is not surfaced to the user.
- **Target Intended Architecture**:
  - Synchronous or bounded-retry trial provisioning with user-facing status indicators.
  - Explicit retry button in Settings if backend license creation failed during registration.
  - Strict exclusion preventing the system administrator UID (`r8gGkQN9nbWcLjIdSJV7zuYYEFC2`) from consuming customer trial allocations.

### 3. Subscription Status Response Contract (`GET /subscription/status`)
```json
{
  "success": true,
  "data": {
    "instituteId": "r8gGkQN9nbWcLjIdSJV7zuYYEFC2",
    "planId": "smart199",
    "planName": "Smart Plan (₹199)",
    "status": "active",
    "isValid": true,
    "isTrial": false,
    "isLifetime": false,
    "validUntil": "2027-11-07T12:00:00.000Z",
    "licenseKey": "LIC-PAID-SMART199-123456",
    "features": {
      "cloudSync": true,
      "pdfInvoices": true,
      "studentLimit": 1000,
      "batchLimit": 50,
      "analytics": true,
      "prioritySupport": true
    }
  }
}
```

---

## SECTION F: RAZORPAY PAYMENT GATEWAY INTEGRATION DESIGN

### 1. Implementation Status Matrix
| Verification Stage | Status | Supporting Evidence |
|---|---|---|
| **1. Code Implemented** | **YES** | `src/subscription/payment-service.ts`, `lib/screens/pricing_tier_modal.dart` |
| **2. Code Independently Tested** | **YES** | 34 automated unit tests in `cloudflare-worker` pass with mock signatures |
| **3. Credentials Configured** | **NO** | `RAZORPAY_KEY_ID`, `RAZORPAY_KEY_SECRET` unset in Cloudflare Worker secrets |
| **4. Test-Mode Verified** | **NO** | No live sandbox transaction executed |
| **5. Live Verified** | **NO** | Live payments pending business registration and merchant activation |

**Classification**: CODE COMPLETE — PRODUCTION CREDENTIALS PENDING.

### 2. Fail-Closed Gateway Logic
- Handled in `cloudflare-worker/src/subscription/payment-service.ts`.
- Evaluates `isConfigured()`: asserts non-empty `RAZORPAY_KEY_ID` and `RAZORPAY_KEY_SECRET`.
- When credentials are unset:
  - `createOrder`: Returns HTTP 200 with `{ success: false, configured: false, code: 'PAYMENT_GATEWAY_NOT_CONFIGURED', message: '...' }`.
  - `verifyPayment`: Rejects activation attempt with `PAYMENT_GATEWAY_NOT_CONFIGURED`.
  - Prohibits fake or simulated license activation in production code paths.

### 3. Cryptographic Verification & Constant-Time Byte Comparison ([REG-IMPL-02])
- **Payment Signature Verification Specification**:
  ```typescript
  // 1. Generate expected HMAC-SHA256 signature buffer via Web Crypto API (32 bytes)
  const payload = `${orderId}|${paymentId}`;
  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(env.RAZORPAY_KEY_SECRET),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign']
  );
  const signatureBuffer = await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(payload));
  ```
- **Cloudflare Workers Runtime Cryptographic Compatibility**:
  Cloudflare Workers runs in a specialized V8 edge sandbox (`workerd`) where Node.js native globals such as `node:crypto` or `crypto.timingSafeEqual` are NOT guaranteed to be available without polyfills or compatibility flags.
  To guarantee complete runtime compatibility and zero external dependencies, the comparison is specified using an invariant bitwise XOR accumulation loop:
  1. **Input Length Validation**:
     Assert that `signature` is non-empty and has an exact trimmed length of 64 hexadecimal characters: `/^[0-9a-fA-F]{64}$/`. If length !== 64 or non-hex characters exist, immediately reject with `INVALID_SIGNATURE` (fail-closed).
  2. **Hexadecimal Decoding**:
     Convert the received 64-character hex signature into a 32-byte `Uint8Array`.
     ```typescript
     function hexToBytes(hex: string): Uint8Array | null {
       if (hex.length !== 64) return null;
       const bytes = new Uint8Array(32);
       for (let i = 0; i < 64; i += 2) {
         const byte = parseInt(hex.slice(i, i + 2), 16);
         if (Number.isNaN(byte)) return null;
         bytes[i / 2] = byte;
       }
       return bytes;
     }
     ```
  3. **Equal-Length Constant-Time XOR Accumulator**:
     Wrap `signatureBuffer` in `new Uint8Array(signatureBuffer)` (guaranteed 32 bytes). Compare against `receivedBytes` (32 bytes):
     ```typescript
     function timingSafeEqualBytes(a: Uint8Array, b: Uint8Array): boolean {
       if (a.byteLength !== b.byteLength) return false;
       let diff = 0;
       for (let i = 0; i < a.byteLength; i++) {
         diff |= a[i] ^ b[i];
       }
       return diff === 0;
     }
     ```
     This loop executes in deterministic $O(1)$ constant time (exactly 32 iterations) with zero conditional branching on byte value, eliminating timing side-channel leakage across all Cloudflare Workers runtime versions.
- **Webhook Verification**:
  - Validates `X-Razorpay-Signature` against HMAC-SHA256 of raw UTF-8 body using `RAZORPAY_WEBHOOK_SECRET` via the exact same `timingSafeEqualBytes` specification.
- **Anti-Tampering Price & Order Binding**:
  Worker queries `institutes/{instituteId}/subscription_orders/{orderId}` before verification, asserting `orderDoc.planId === requestedPlanId` and `orderDoc.amount === expectedPlanPriceINR`.
- **Idempotency & Concurrency Safety**:
  Atomic `commitBatchWrites` enforces existence precondition `{ exists: false }` on `subscription_payments/${paymentId}`.
- **External Credentials Dependency ([REG-EXT-01])**:
  While the implementation is 100% complete and fail-closed, live transactions require business merchant onboarding and key injection via `wrangler secret put RAZORPAY_KEY_ID RAZORPAY_KEY_SECRET RAZORPAY_WEBHOOK_SECRET`.

---

## SECTION G: CLOUDFLARE WORKER BACKEND ARCHITECTURE

### 1. Execution Model
- Runs on Cloudflare Workers V8 engine using TypeScript.
- Uses `FirestoreClient` (`src/firebase/firestore.ts`) executing direct REST calls to Google Firestore APIs (`https://firestore.googleapis.com/v1/...`).
- Authenticates using Google OAuth2 access tokens generated via Web Crypto RS256 signing of Google Service Account JWT assertions (`src/firebase/oauth.ts`).

### 2. Request Processing Pipeline
1. **CORS Evaluation**: `OPTIONS` preflight checks `ALLOWED_ORIGINS` / `PUBLIC_APP_ORIGIN`. Mobile clients without `Origin` headers are permitted.
2. **Payload Size Guard**: 1MB maximum body limit enforced chunk-by-chunk via streaming byte reader (`parseJsonBody`).
3. **Rate Limiting**: Custom token bucket rate limiter in Worker KV / Memory (`createRateLimiter`).
4. **Token Authentication**: `verifyFirebaseIdToken()` decodes and validates Firebase Auth JWT.
5. **Route Dispatching**: Invokes route handlers in `src/routes/`.
6. **Error Boundary**: Standardized JSON error response formatting via `errorResponse()`.

---

## SECTION H: NODE.JS ADMIN DASHBOARD ARCHITECTURE

### 1. Controller & Service Pipeline
- **Authentication**: `auth.js` middleware validates session `req.session.adminUser`. Unauthenticated requests redirect to `/auth/login`.
- **CSRF Defense**: `csrf.js` generates unique per-session CSRF tokens, verified on all mutating POST routes.
- **Worker API Integration**: `WorkerApiClient` (`src/services/worker-api.js`) issues server-to-server HTTP calls with `X-Admin-Api-Key`.
- **Direct Database Fallback Defect (CR-2)**:
  `admin-controller.js` currently includes fallback methods executing atomic batch writes via `firebase-admin` if the Worker endpoint is unavailable. **This is an implementation defect violating the Worker authority boundary.** In the target architecture, Worker unavailability must result in an explicit error returned to the admin operator.

---

## SECTION I: DATA CONTRACTS AND SCHEMAS

### 1. SQLite Table Definitions Summary
- `Students` (PK: `id`, UK: `[instituteId, studentId]`, FK: `instituteId -> Settings(key)`)
- `Batches` (PK: `id`, UK: `[instituteId, name]`, FK: `instituteId -> Settings(key)`)
- `FeeStructures` (PK: `id`, UK: `[instituteId, batchId]`, FK: `instituteId -> Settings(key)`)
- `FeePayments` (PK: `id`, UK: `[instituteId, receiptNo]`, FK: `studentId -> Students(id)`)
- `AttendanceRecords` (PK: `id`, UK: `[instituteId, studentId, date]`, FK: `studentId -> Students(id)`)
- `Homework` (PK: `id`, FK: `instituteId -> Settings(key)`)
- `HomeworkSubmissions` (PK: `id`, UK: `[instituteId, homeworkId, studentId]`, FK: `homeworkId -> Homework(id)`)
- `Tests` (PK: `id`, FK: `instituteId -> Settings(key)`)
- `Notices` (PK: `id`, FK: `instituteId -> Settings(key)`)
- `StudyMaterials` (PK: `id`, FK: `instituteId -> Settings(key)`)
- `Chapters` (PK: `id`, FK: `instituteId -> Settings(key)`)
- `LessonPlans` (PK: `id`, FK: `instituteId -> Settings(key)`)
- `Notifications` (PK: `id`, FK: `instituteId -> Settings(key)`)
- `DeletedRecords` (PK: `id`, FK: `instituteId -> Settings(key)`)
- `SyncLogs` (PK: `id`)
- `Settings` (PK: `key`)

### 2. Status Enumerations
- `SubscriptionStatus`: `'active' | 'trial' | 'expired' | 'revoked'`
- `PlanTier`: `'core99' | 'smart199' | 'lifetime' | 'free'`
- `SyncStatus` (in SQLite): `0` (Unsynced / Dirty), `1` (Synced / Clean)
- `AttendanceStatus`: `'Present' | 'Absent' | 'Late' | 'Excused'`
- `FeePaymentStatus`: `'pending' | 'completed' | 'failed' | 'refunded'`
- `TestStatus`: `'scheduled' | 'completed' | 'cancelled'`

---

## SECTION J: TESTING ARCHITECTURE

### 1. Test Suite Coverage Summary (267 Tests Executed)
- **Flutter Unit & Widget Tests** (196 Tests): Located in `test/`, validating UI components, responsive layout, Riverpod providers, SQLite mutations, and encryption roundtrips. (196/196 Passed).
- **Flutter Static Analysis**: `flutter analyze` -> 0 issues found across all source files.
- **Cloudflare Worker Tests** (34 Tests): Located in `cloudflare-worker/tests/`, validating Web Crypto HMAC signatures, payment idempotency, trial limits, and expiry cron processing. (34/34 Passed).
- **Node.js Admin Dashboard Tests** (37 Tests): Located in `admin-dashboard/tests/`, validating CSRF rejection, rate limiting, session regeneration, and token verification. (37/37 Passed).

### 2. Unexecuted / Missing Tests (Audit Findings)
- **Firestore Security Rules Emulator Tests** (`test/firestore_rules_emulator.test.mjs` - 16 tests): **NOT EXECUTED** during audit due to emulator unavailable (`ECONNREFUSED 127.0.0.1:8080`). (CR-1).
- **End-to-End Backup/Restore Test**: No populated SQLite -> Firestore -> empty SQLite test has been executed with live cloud data (CR-3).
- **Live Payment Transactions**: No live transactions executed due to pending credentials (CR-4).

---

## SECTION K: SYSTEM SEQUENCE DIAGRAMS (MERMAID)

### 1. Customer Registration and 7-Day Trial Provisioning (With Current Asynchronous Call)
```mermaid
sequenceDiagram
    autonumber
    actor Customer as Institute Admin
    participant App as Flutter Client
    participant Auth as Firebase Auth
    participant FS as Cloud Firestore
    participant Worker as Cloudflare Worker

    Customer->>App: Submits Registration Form
    App->>Auth: createUserWithEmailAndPassword(email, pass)
    Auth-->>App: UserCredential (uid)
    App->>FS: doc('institutes/' + uid).set({ createdAt: serverTimestamp(), name, email })
    Note over FS: 7-Day Initial Grace Period Active in firestore.rules
    App->>Auth: sendEmailVerification()
    
    Note over App,Worker: Asynchronous Trial Call (Current Code: unawaited)
    App-)Worker: POST /subscription/start-trial (Bearer ID Token)
    alt Worker Available
        Worker->>FS: Commit Batch: /subscription_trials/{uid}, /institutes/{uid}/license/current
        FS-->>Worker: 200 OK Committed
        Worker--)App: { success: true, trialEndsAt: "+7d", status: "trial" }
    else Worker Unreachable (Defect CR-5)
        Note over App: Fails silently; error logged to console; not surfaced to user
    end
    App->>Customer: Display Dashboard (Protected by 7-Day Grace Period)
```

### 2. Login and Subscription Entitlement Verification
```mermaid
sequenceDiagram
    autonumber
    actor User as Institute Admin
    participant App as Flutter Client
    participant Auth as Firebase Auth
    participant SQLite as SQLite Settings
    participant Worker as Cloudflare Worker

    User->>App: Enters Email & Password
    App->>Auth: signInWithEmailAndPassword(email, pass)
    Auth-->>App: UserCredential (uid, ID Token)
    App->>Worker: GET /subscription/status (Bearer ID Token)
    alt Worker Reachable
        Worker-->>App: { success: true, data: { status: "active", planId: "smart199", validUntil: "..." } }
        App->>SQLite: Cache verified subscription state & high-water timestamp
    else Worker Offline / Network Timeout
        App->>SQLite: Load cached subscription state from Settings table
        App->>App: Verify cryptographic cache signature and clock monotonicity
    end
    App->>User: Route to Dashboard with Entitled Plan Features
```

### 3. Local SQLite CRUD and Cloud Synchronization
```mermaid
sequenceDiagram
    autonumber
    actor Staff as Teacher / Admin
    participant App as Flutter Client UI
    participant Repo as Domain Repository
    participant SQLite as SQLite Database
    participant Sync as SyncManager
    participant FS as Cloud Firestore

    Staff->>App: Marks Attendance / Collects Fee
    App->>Repo: recordAttendance(AttendanceModel)
    Repo->>SQLite: INSERT INTO AttendanceRecords (syncStatus = 0, lastModified = now)
    SQLite-->>Repo: Insert Success
    Repo-->>App: UI Updates Instantly (Local Disk I/O)
    
    Note over App,Sync: Background Synchronization
    App->>Sync: performSync(instituteId)
    Sync->>SQLite: SELECT * FROM AttendanceRecords WHERE syncStatus = 0
    SQLite-->>Sync: Returns dirty rows
    Sync->>FS: batch.set(/institutes/{id}/attendanceRecords/{docId}, data)
    Note over FS: Evaluates firestore.rules (Ownership + Grace Period / License)
    FS-->>Sync: 200 OK Committed
    Sync->>SQLite: UPDATE AttendanceRecords SET syncStatus = 1 WHERE id IN (...)
    Sync-->>App: Sync Complete Notification
```

### 4. Cloud Backup and Full Restore Execution
```mermaid
sequenceDiagram
    autonumber
    actor Admin as Institute Admin
    participant UI as SettingsScreen
    participant Sync as SyncManager
    participant FS as Cloud Firestore
    participant SQLite as SQLite Database
    participant Riverpod as Riverpod Providers

    Admin->>UI: Taps "Restore" (Restore Cloud Data)
    UI->>Sync: pullInitialDataFromCloud(instituteId)
    loop For each of 13 Collections in Dependency Order (Batches -> Students -> Fees...)
        Sync->>FS: collection('institutes/' + id + '/' + col).get()
        FS-->>Sync: QuerySnapshot (Documents)
        loop For each Document
            Sync->>Sync: Sanitize Timestamps to Epoch Milliseconds
            Sync->>SQLite: insertOrUpdateFromRemote(table, doc, pk)
        end
    end
    Sync->>SQLite: Update last_sync_timestamp and last_successful_sync_date
    Sync-->>UI: SyncResult(success, pulledCount: N)
    UI->>Riverpod: ref.invalidate(studentsProvider, batchesProvider, feesProvider...)
    Riverpod->>SQLite: Reload data into in-memory state
    UI->>Admin: Display Success Snackbar; Restored Records Appear Immediately
```

### 5. Razorpay Payment and License Activation Flow
```mermaid
sequenceDiagram
    autonumber
    actor Customer as Institute Admin
    participant App as Flutter Pricing Modal
    participant Worker as Cloudflare Worker
    participant RZP as Razorpay Gateway
    participant FS as Cloud Firestore

    Customer->>App: Selects Smart Plan (₹199) & Clicks Checkout
    App->>Worker: POST /subscription/create-order { planId: "smart199", isAnnual: false }
    alt Razorpay Unconfigured (Fail-Closed)
        Worker-->>App: { success: false, code: "PAYMENT_GATEWAY_NOT_CONFIGURED" }
        App->>Customer: Display "Payment gateway pending configuration"
    else Razorpay Configured
        Worker->>RZP: POST /v1/orders (amount: 19900 paise, currency: INR)
        RZP-->>Worker: { id: "order_123", amount: 19900 }
        Worker->>FS: set(/institutes/{id}/subscription_orders/order_123)
        Worker-->>App: { success: true, orderId: "order_123", keyId: "rzp_live_..." }
        App->>RZP: Razorpay.open(options)
        Customer->>RZP: Authorizes UPI / Card Payment
        RZP-->>App: onPaymentSuccess(paymentId, orderId, signature)
        App->>Worker: POST /subscription/verify-payment { paymentId, orderId, signature }
        Note over Worker: Computes HMAC-SHA256 (Current: string equality ===; Target: constant-time [REG-IMPL-02])
        Worker->>FS: Verify Stored Order Price Binding (amount == 199)
        Worker->>FS: Atomic Commit: /subscription_payments/{payId}, /license/current (status: "active")
        FS-->>Worker: 200 OK Committed
        Worker-->>App: { success: true, licenseKey: "LIC-PAID-SMART199", status: "active" }
        App->>Customer: Display Success Dialog & Activate Features
    end
```

### 6. Admin Dashboard Subscription Management Flow (Current Defect vs Target)
```mermaid
sequenceDiagram
    autonumber
    actor SysAdmin as Platform Operator
    participant UI as Admin Dashboard (EJS)
    participant Ctrl as AdminController
    participant Client as WorkerApiClient
    participant Worker as Cloudflare Worker
    participant FS as Cloud Firestore

    SysAdmin->>UI: Submits "Grant Trial" or "Extend Subscription" Form
    UI->>Ctrl: POST /trials/grant { instituteId, durationDays, _csrf }
    Note over Ctrl: Validates CSRF Token & Admin Session
    Ctrl->>Client: grantTrial(instituteId, days, reason)
    Client->>Worker: POST /admin/trials/grant (X-Admin-Api-Key)
    alt Worker Available (Approved Path)
        Worker->>FS: Atomic Commit: /subscription_trials/{id}, /license/current, /subscription_audit_logs/{id}
        FS-->>Worker: 200 OK Committed
        Worker-->>Client: { success: true, data: { ... } }
        Client-->>Ctrl: Success Response
        Ctrl->>UI: Redirect with success snackbar
    else Worker Down: Current Code Defect [REG-IMPL-01]
        Note over Ctrl,FS: Direct write via firebase-admin SDK (Bypasses Worker Audit & Idempotency)
        Ctrl->>FS: batch.commit() directly to Firestore
        Ctrl->>UI: Redirect with success (Violates Authority Boundary)
    else Worker Down: Target Architecture
        Ctrl-->>UI: Return HTTP 503 "Cloudflare Worker Backend Unavailable. Mutation aborted."
    end
```

---
**TECHNICAL SYSTEM DESIGN SPECIFICATION FROZEN AND AUTHORITATIVE — PHASE 0.2 VALIDATED**
