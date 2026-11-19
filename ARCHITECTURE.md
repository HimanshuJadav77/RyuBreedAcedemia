# RYUBREED ACADEMIA — ARCHITECTURAL SPECIFICATION & BASELINE CONTRACT

**Document Version:** 1.2.0 (Phase 0.2 Final Baseline Reconciliation)  
**Effective Date:** 2026-11-07  
**Status:** Authoritative Architectural Baseline (Frozen for Phase 1 Autonomous Implementation)  
**Firebase Project:** `ryubreedacedemia` (Spark Free Tier — Zero Blaze Billing, Zero Cloud Functions)  
**Authoritative Register Reference:** `REPORT.txt` Canonical Defect Register ([REG-IMPL-01] through [REG-EXT-01])  
**Evidence Baseline:** Independent Implementation Audit Report (`REPORT.txt`)  

---

## 1. EXECUTIVE ARCHITECTURE OVERVIEW

RyuBreed Academia is an offline-first Institute Management System (IMS) engineered for coaching centers, academies, tuition classes, and private schools. The platform manages core academic and administrative workflows—including student enrollment, batch scheduling, daily roll-call attendance, fee receipts and dues, homework assignments, test grading, broadcast announcements, and timetable scheduling.

The system is partitioned across three decoupled software repositories:
1. **Flutter Client Application** (`D:\Projects\Flutter_Projects\RyuBreedAcedemia`): An offline-first cross-platform client (Android, iOS, Web, Windows) utilizing a local SQLite database engine with asynchronous bidirectional cloud synchronization.
2. **Cloudflare Worker** (`D:\Projects\Flutter_Projects\RyuBreedAdmin_Worker\cloudflare-worker`): A serverless V8 edge backend providing the **sole authoritative authority** for subscription lifecycle management, Razorpay payment processing, license document generation, and expiry cron processing.
3. **Node.js Admin Dashboard** (`D:\Projects\Flutter_Projects\RyuBreedAdmin_Worker\admin-dashboard`): An administrative web interface enabling system operators to manage institute tenancies, monitor revenue, grant trial extensions, and audit operational activity.

### 1.1 Critical Architectural Authority Principle
- **Cloudflare Worker Authority**: The Cloudflare Worker is the single authoritative component for subscription entitlements, trial allocations, payment verification, and license mirror generation (`/institutes/{id}/license/current`).
- **No Client License Mutation**: The Flutter client application is strictly prohibited from creating, updating, or forging license documents.
- **Admin Mutation Authority**: The Admin Dashboard MUST execute all subscription and licensing mutations exclusively through the Cloudflare Worker API.
- **Implementation Defect Note (CR-2)**: In the current codebase, `AdminController` contains fallback routines (`admin-controller.js:274-323, 331-398`) that write directly to Firestore using `firebase-admin` when the Worker is unreachable. **This fallback is classified as an architectural violation and implementation defect (CR-2).** In the approved target architecture, Worker unavailability must result in a fail-closed error returned to the admin operator; direct database fallback for mutations is prohibited.

```
+-------------------------------------------------------------------------------+
|                       SYSTEM ARCHITECTURE TOPOLOGY                            |
+-------------------------------------------------------------------------------+
|                                                                               |
|   +--------------------------+               +----------------------------+   |
|   |      FLUTTER CLIENT      |               |     ADMIN WEB DASHBOARD    |   |
|   |  (Institute Admin/Staff) |               |     (System Operator)      |   |
|   |                          |               |                            |   |
|   |  - SQLite (Local First)  |               |  - Express + EJS           |   |
|   |  - Flutter Riverpod      |               |  - Session Cookies + CSRF  |   |
|   |  - SyncManager Engine    |               |  - WorkerApiClient         |   |
|   +------------+-------------+               +--------------+-------------+   |
|                |                                            |                 |
|       HTTPS    | Bearer Token (Firebase Auth)               | HTTPS           |
|                |                                            | X-Admin-Api-Key |
|                v                                            v                 |
|   +-----------------------------------------------------------------------+   |
|   |                     CLOUDFLARE WORKER BACKEND                         |   |
|   |                 (ryubreed-subscription-api)                           |   |
|   |                                                                       |   |
|   |  - Authoritative Subscription Status & Trial Provisioning             |   |
|   |  - Razorpay Order Creation & Web Crypto HMAC Signature Verification   |   |
|   |  - Firestore REST Client (Google OAuth2 Service Account)              |   |
|   |  - Daily Scheduled Cron Trigger (Hourly Expiry & Reminders)           |   |
|   +-----------------------------------+-----------------------------------+   |
|                                       |                                       |
|                                       | Google OAuth2 / Service Account JWT   |
|                                       v                                       |
|   +-----------------------------------------------------------------------+   |
|   |                     GOOGLE CLOUD / FIREBASE SPARK                     |   |
|   |                                                                       |   |
|   |  - Firebase Auth: Multi-tenant user identity & token generation       |   |
|   |  - Cloud Firestore: Document database (Academic sync & License)      |   |
|   |  - Firebase Cloud Messaging (FCM): Push notification delivery         |   |
|   |  - ZERO Cloud Functions | ZERO Cloud Storage | ZERO Blaze Billing     |   |
|   +-----------------------------------------------------------------------+   |
|                                                                               |
+-------------------------------------------------------------------------------+
```

---

## 2. SYSTEM OBJECTIVES AND SCOPE

### 2.1 Core Objectives
- **Local-First Operational Independence**: All critical day-to-day administrative actions (taking attendance, recording fees, adding students) execute against local SQLite storage, eliminating user-perceived network latency and functioning during network outages.
- **Resilient Cloud Synchronization**: Background bidirectional synchronization between local SQLite and Cloud Firestore when internet connectivity is present and the institute possesses an active entitlement.
- **Server-Authoritative Licensing**: Subscription entitlements, trial allocations, and payment verifications are computed and written exclusively by the Cloudflare Worker.
- **Free-Tier Infrastructure Discipline**: The architecture is designed to operate within the free quotas of Firebase Spark and Cloudflare Workers (subject to provider quota limits of 50k reads/day, 20k writes/day, 100k Worker requests/day).
- **Rule-Based & Claim-Based Tenant Isolation**: Academic data is partitioned by Institute ID (`instituteId`). Cross-institute access (IDOR) is blocked by Firestore Security Rules and Worker token validation.

### 2.2 Operational Scope & Evidence-Based Verification Status
The verification status reflects source-level inspection and test suite execution as recorded in `REPORT.txt`:

| Feature Domain | Offline Capable | Cloud Sync | Authority Component | Verification Classification | Source Reference |
|---|---|---|---|---|---|
| Student Directory & Enrollment | Yes | Yes | Local SQLite | **IMPLEMENTED AND VERIFIED (LOCAL / UNIT TESTS)** | `lib/repositories/student_repository.dart` |
| Batch & Course Management | Yes | Yes | Local SQLite | **IMPLEMENTED AND VERIFIED (LOCAL / UNIT TESTS)** | `lib/repositories/batch_repository.dart` |
| Student Attendance Tracking | Yes | Yes | Local SQLite | **IMPLEMENTED AND VERIFIED (LOCAL / UNIT TESTS)** | `lib/repositories/attendance_repository.dart` |
| Fee Management & Invoicing | Yes | Yes | Local SQLite | **IMPLEMENTED AND VERIFIED (LOCAL / UNIT TESTS)** | `lib/repositories/fee_repository.dart` |
| Academic Homework & Tests | Yes | Yes | Local SQLite | **IMPLEMENTED AND VERIFIED (LOCAL / UNIT TESTS)** | `lib/repositories/academic_repository.dart` |
| Notices & Broadcasts | Yes | Yes | Local SQLite | **IMPLEMENTED AND VERIFIED (LOCAL / UNIT TESTS)** | `lib/repositories/notice_repository.dart` |
| Timetables & Scheduling | Yes | Yes | Local SQLite | **IMPLEMENTED AND VERIFIED (LOCAL / UNIT TESTS)** | `lib/repositories/scheduling_repository.dart` |
| Staff Directory | Yes | Semi (Settings) | Local SQLite | **IMPLEMENTED AND VERIFIED (LOCAL / UNIT TESTS)** | `lib/repositories/staff_repository.dart` |
| Executive PDF Reporting | Yes | No (Client Gen)| Local Engine | **IMPLEMENTED AND VERIFIED (LOCAL / UNIT TESTS)** | `lib/services/pdf_service.dart` |
| Firestore Security Rules | N/A | Server | Cloud Firestore | **IMPLEMENTED; SYNTAX DRY-RUN VERIFIED; RUNTIME EMULATOR UNVERIFIED (CR-1)** | `firestore.rules` (354 lines) |
| Local Database JSON Backup/Restore | Yes | No | Local SQLite | **IMPLEMENTED AND VERIFIED (UNIT TESTS)** | `lib/services/backup_service.dart` |
| Cloud Bidirectional Sync & Restore | No | Yes | SyncManager / FS | **IMPLEMENTED; NOT RUNTIME E2E VERIFIED (CR-3)** | `lib/sync/sync_manager.dart` |
| Subscription Lifecycle & Trials | No (Online req) | Yes | Cloudflare Worker | **IMPLEMENTED (SOURCE); RUNTIME DEPENDENT ON WORKER (CR-5)** | `src/subscription/trial-service.ts` |
| Razorpay Payment Gateway | No (Online req) | Yes | Cloudflare Worker | **CODE COMPLETE; CREDENTIALS PENDING; NOT LIVE VERIFIED (CR-4)** | `src/subscription/payment-service.ts` |
| Admin Tenant Management | No (Online req) | Yes | Node.js Dashboard | **PARTIALLY IMPLEMENTED; DEFECT CR-2 PRESENT (FALLBACK BYPASS)** | `admin-dashboard/src/controllers/admin-controller.js` |

---

## 3. HIGH-LEVEL ARCHITECTURE DIAGRAMS (MERMAID)

### 3.1 Overall System Architecture
```mermaid
graph TD
    subgraph ClientLayer ["Client Presentation Layer"]
        FA["Flutter Application<br/>(Android / iOS / Web / Desktop)"]
        AD["Admin Web Dashboard<br/>(Node.js / Express / EJS)"]
    end

    subgraph EdgeLayer ["Edge Backend Layer"]
        CW["Cloudflare Worker<br/>(ryubreed-subscription-api)"]
        CRON["Cloudflare Cron Trigger<br/>(Hourly Scheduled Event)"]
    end

    subgraph FirebaseLayer ["Cloud Persistence & Identity (Firebase Spark)"]
        AUTH["Firebase Authentication<br/>(JWT Identity Provider)"]
        FS["Cloud Firestore<br/>(Document Database)"]
        FCM["Firebase Cloud Messaging<br/>(Push Notifications)"]
    end

    subgraph ExternalServices ["External Gateways"]
        RZP["Razorpay Payment Gateway<br/>(Orders & Webhooks)"]
    end

    FA -->|"1. Authenticate (Email/Password)"| AUTH
    FA -->|"2. Read/Write Sync (Direct SDK)"| FS
    FA -->|"3. License & Orders (Bearer JWT)"| CW
    FA -->|"4. Native Checkout (Mobile)"| RZP

    AD -->|"Verify Admin Token"| AUTH
    AD -->|"Server-to-Server Admin API (X-Admin-Api-Key)"| CW
    AD -.->|"Implementation Defect (CR-2 Fallback Bypass)<br/>Target: PROHIBITED"| FS

    CRON -->|"Trigger Expiry Checks"| CW
    CW -->|"OAuth2 Service Account REST"| FS
    CW -->|"OAuth2 Service Account REST"| FCM
    CW -->|"Create Orders & Verify"| RZP
    RZP -->|"Incoming Webhooks"| CW
```

### 3.2 Repository Communication Matrix
```mermaid
sequenceDiagram
    autonumber
    participant App as Flutter Client
    participant Auth as Firebase Auth
    participant Worker as Cloudflare Worker
    participant FS as Cloud Firestore
    participant Dash as Admin Dashboard

    Note over App,Auth: Client Authentication Flow
    App->>Auth: signInWithEmailAndPassword(email, pass)
    Auth-->>App: UserCredential + ID Token (JWT)

    Note over App,Worker: Subscription Verification Flow
    App->>Worker: GET /subscription/status (Bearer ID Token)
    Worker->>Worker: verifyFirebaseIdToken(token)
    Worker->>FS: GET /institutes/{id}/license/current
    FS-->>Worker: License Document
    Worker-->>App: { success: true, data: AuthoritativeStatus }

    Note over App,FS: Academic Sync Flow
    App->>FS: Batch Commit: /institutes/{id}/students/*
    Note over FS: Evaluates firestore.rules (Ownership + Grace Period / License)
    FS-->>App: 200 OK (Committed)

    Note over Dash,Worker: System Admin Flow (Target Architecture)
    Dash->>Worker: POST /admin/trials/grant (X-Admin-Api-Key)
    Worker->>FS: Batch Writes: /subscription_trials/{id}, /license/current
    FS-->>Worker: Success
    Worker-->>Dash: { success: true, data: TrialDetails }
    
    Note over Dash,FS: Defect CR-2 (Current Fallback Bypass)
    alt Worker Down (Current Code Defect)
        Dash-->>FS: Direct write via firebase-admin SDK (Bypasses Worker Audit & Idempotency)
    else Target Architecture
        Dash-->>Dash: Halt and display error: "Cloudflare Worker unavailable"
    end
```

### 3.3 Data Ownership & Source of Truth Boundaries
```mermaid
graph LR
    subgraph SQLite_Authority ["SQLite Authority (Local-First)"]
        D1["Academic Records (Students, Batches)"]
        D2["Operational Records (Attendance, Fees)"]
        D3["Curriculum (Homework, Tests, Notices)"]
        D4["Local Modification Timestamps & Tombstones"]
    end

    subgraph Worker_Authority ["Cloudflare Worker Authority (Server-Authoritative)"]
        W1["Subscription Entitlement State"]
        W2["Trial Allocation & Duration Calculation"]
        W3["Razorpay Order Generation & Price Binding"]
        W4["HMAC Payment & Webhook Verification"]
        W5["License Document Creation (/license/current)"]
        W6["Subscription Audit Logs (/subscription_audit_logs)"]
    end

    subgraph Firestore_Authority ["Cloud Firestore Authority (Cloud Mirror & Sync Hub)"]
        F1["Remote Academic Sync Mirror"]
        F2["Multi-Tenant Isolation Boundary"]
        F3["Idempotency Caches & System Audit Logs"]
    end

    SQLite_Authority -->|"SyncManager Direct Push/Pull"| Firestore_Authority
    Worker_Authority -->|"Admin REST API Set/Update"| Firestore_Authority
```

### 3.4 Definitive Component Responsibilities & Data Ownership Matrix

| Functional Capability | Component Reading Firestore | Component Writing Firestore | Owner / Authoritative System | Rules & Invariants |
| :--- | :--- | :--- | :--- | :--- |
| **Academic Records**<br>(Students, Batches, Attendance, Fees, Homework, Tests, Notices) | **Flutter Client** (`SyncManager`, `BackupService`) and Student/Parent Portal | **Flutter Client** (`SyncManager`, `BackupService`) | **Flutter Local SQLite** is primary; **Cloud Firestore** is remote sync mirror | Scoped under `/institutes/{instituteId}/*`. Must be owned by authenticated caller (`request.auth.uid == instituteId`) with valid license or grace period. **Cloudflare Worker does NOT read or write academic records.** |
| **Subscription & License Documents**<br>(`/institutes/{id}/license/current`, `/subscriptions/*`, `/subscription_trials/*`) | **Flutter Client** (`SubscriptionService`), **Cloudflare Worker**, **Admin Dashboard** | **Cloudflare Worker** (`ryubreed-subscription-api`) EXCLUSIVELY | **Cloudflare Worker** | Flutter client write access is strictly denied (`allow write: if false`). Admin Dashboard fallback direct writes ([REG-IMPL-01]) are prohibited. |
| **Payment Orders & Verification**<br>(Razorpay HMAC-SHA256, Orders, Invoices) | **Cloudflare Worker** (verifies orders & idempotency) | **Cloudflare Worker** (`subscription_payments/*`) | **Cloudflare Worker** | Flutter native app initiates order via Worker and passes payment credentials to Razorpay SDK. Worker exclusively verifies HMAC signature and commits license. |
| **Audit Logs**<br>(`/subscription_audit_logs/*`) | **Admin Dashboard** (via Worker REST API or direct admin read) | **Cloudflare Worker** EXCLUSIVELY | **Cloudflare Worker** | Append-only system audit log. Client writes strictly denied (`allow write: if false`). Direct Admin Dashboard writes eliminated per [REG-IMPL-01]. |

---

## 4. ALL THREE REPOSITORY RESPONSIBILITIES

### 4.1 Flutter Application (`RyuBreedAcedemia`)
- **Primary Role**: The frontline user interface for institute directors, administrators, teachers, and staff.
- **Responsibilities**:
  - Manage all student, batch, attendance, fee, exam, and notice workflows.
  - Maintain a local relational SQLite database (`ryubreed_academia.db`) as the primary operational store.
  - Track modified and deleted entities using `syncStatus` flags and `DeletedRecords` tombstone tables.
  - Execute background bidirectional sync with Firestore via `SyncManager`.
  - Enforce role-based UI access and client-side feature gating via `SubscriptionFeatureGuard`.
  - Handle client-side PDF invoice generation (`PdfService`) and local database JSON backup/restore (`BackupService`).
  - **Restriction**: Must never create, update, or claim direct authority over `/license/current` or `/subscriptions/*`.

### 4.2 Cloudflare Worker (`cloudflare-worker`)
- **Primary Role**: The authoritative subscription, licensing, and payment backend.
- **Responsibilities**:
  - Cryptographically verify Firebase Auth ID tokens without heavy Google client libraries (`src/auth/firebase-token.ts`).
  - Enforce server-authoritative trial activation (`POST /subscription/start-trial`), preventing multiple trials per institute.
  - Interact with Cloud Firestore REST API using Google OAuth2 service account tokens.
  - Interface with Razorpay REST API: create orders with strict plan/price binding (`POST /subscription/create-order`).
  - Cryptographically verify Razorpay payment signatures using Web Crypto HMAC-SHA256 (`crypto.subtle`).
  - Ingest, verify, and process asynchronous Razorpay webhooks (`POST /subscription/webhook`).
  - Write and maintain server-authoritative license documents at `/institutes/{instituteId}/license/current`.
  - Execute hourly cron triggers (`scheduled`) to detect expired subscriptions and dispatch FCM notifications.
  - Provide authenticated administrative endpoints protected by `X-Admin-Api-Key` and Firebase Admin UID authorization.

### 4.3 Node.js Admin Dashboard (`admin-dashboard`)
- **Primary Role**: Administrative web portal for RyuBreed platform owners.
- **Responsibilities**:
  - Secure platform owner login via Firebase Authentication and server-side session management.
  - Render server-side administrative interfaces using Express and EJS templates.
  - Enforce CSRF token verification across all state-changing POST/PUT requests.
  - Communicate with Cloudflare Worker via `WorkerApiClient` using `X-Admin-Api-Key`.
  - Monitor aggregate business analytics (total revenue, active trials, paying institutes).
  - Perform customer lifecycle actions: grant administrative trials, manually extend subscriptions, revoke licenses, and modify dynamic plan pricing.
  - **Architectural Policy**: Must NOT bypass Worker authorization for mutations. The existing direct Firestore fallback (`admin-controller.js:274-323, 331-398`) must be removed or fail closed during remediation.

---

## 5. TECHNOLOGY STACK AND DEPENDENCIES

### 5.1 Flutter Client Ecosystem
- **Framework**: Flutter 3.x (Dart SDK `^3.12.2`)
- **State Management**: `flutter_riverpod: ^2.5.1`
- **Routing**: `go_router: ^15.1.3`
- **Local Database**:
  - Mobile/Desktop: `sqflite: ^2.4.5`, `sqflite_common_ffi: ^2.4.5`
  - Web: `sqflite_common_ffi_web: ^1.2.0` (WASM SQLite)
- **Firebase SDKs**:
  - `firebase_core: ^5.1.0`
  - `firebase_auth: ^7.0.1`
  - `cloud_firestore: ^7.1.0`
  - `firebase_messaging: ^17.0.1`
- **Payments**: `razorpay_flutter: ^1.4.7`
- **Document Processing**: `pdf: ^3.12.0`, `printing: ^5.14.3`, `excel: ^4.0.6`
- **UI & Animation**: `google_fonts: ^6.2.1`, `responsive_framework: ^1.5.1`, `flutter_animate: ^4.5.2`, `animate_do: ^5.1.0`, `fl_chart: ^1.3.0`
- **Security & Networking**: `crypto: ^3.0.8`, `http: ^1.6.0`, `connectivity_plus: ^7.3.2`, `shared_preferences: ^2.5.6`

### 5.2 Cloudflare Worker Ecosystem
- **Runtime**: Cloudflare Workers (V8 Edge isolates)
- **Language**: TypeScript (`^5.7.3`) compiled to ESM via custom `build.js` / esbuild
- **Types**: `@cloudflare/workers-types: ^4.20250224.0`
- **Cryptographic Libraries**: Web Crypto API standard (`crypto.subtle`)
- **Network**: Native Fetch API / REST HTTP calls
- **Testing**: Node.js test runner (`node --test tests/*.test.js`) — 34/34 passing

### 5.3 Node.js Admin Dashboard Ecosystem
- **Runtime**: Node.js (ES Modules, `node >= 18.0.0`)
- **Web Framework**: `express: ^4.21.2`
- **Template Engine**: `ejs: ^3.1.10`
- **Session & Security**: `express-session: ^1.18.1`, `cookie-parser: ^1.4.7`
- **Cloud Backend**: `firebase-admin: ^13.1.0`
- **Configuration**: `dotenv: ^16.4.7`
- **Testing**: `supertest: ^7.0.0`, `node --test tests/*.test.js` — 37/37 passing

---

## 6. ARCHITECTURAL PATTERNS AND PRINCIPLES

1. **Local-First / Offline-First (Offline by Default)**:
   The Flutter app operates with local SQLite as the primary operational store. Local operations run with standard local disk I/O latency without blocking on network roundtrips. Remote sync is an asynchronous secondary process.
2. **Layered Separation of Concerns (UI -> Provider -> Repository -> Database)**:
   UI Presentation widgets never query SQLite or Firestore directly. UI triggers Riverpod providers, which call domain repositories, which communicate with `SQLiteService` or `SyncManager`.
3. **Server-Authoritative Entitlements (Zero Trust Clients)**:
   The client application never writes its own subscription tier or license document. Clients request operations from the Cloudflare Worker, which acts as the sole writer of `/license/current`.
4. **Fail-Closed Security Posture**:
   If an authorization token is missing, expired, malformed, or if Razorpay payment gateway credentials are not configured, the system strictly denies access with explicit error codes (`PAYMENT_GATEWAY_NOT_CONFIGURED`, `UNAUTHORIZED`, `FORBIDDEN`).
5. **Deterministic Last-Write-Wins with Tombstones**:
   Concurrent edits between devices are reconciled using monotonic `lastModified` millisecond timestamps. Deleted records are tracked via tombstones in SQLite `DeletedRecords` and propagated to Firestore.
6. **Idempotent State Mutations**:
   All financial transactions, administrative trial grants, and plan activations require unique idempotency keys (`idempotencyKey`). Replays return cached responses without duplicate side effects.

---

## 7. FRONTEND ARCHITECTURE (FLUTTER)

### 7.1 Architecture Layers
```
+-------------------------------------------------------------------------------+
|                             FLUTTER CLIENT LAYERS                             |
+-------------------------------------------------------------------------------+
|  Presentation Layer: Screens, Form Sheets, Dialogs, Modern Widgets            |
|  (e.g., StudentsScreen, AttendanceScreen, PricingTierModal, GlassContainer)   |
+-------------------------------------------------------------------------------+
|  State Management Layer: Riverpod StateNotifiers & AppState                   |
|  (e.g., studentsProvider, batchesProvider, appStateProvider)                  |
+-------------------------------------------------------------------------------+
|  Domain & Repository Layer: Business Rules, Validators, Data Models           |
|  (e.g., StudentRepository, BatchRepository, StudentModel, FeeModel)           |
+-------------------------------------------------------------------------------+
|  Services Layer: Cross-cutting Technical Capabilities                         |
|  (e.g., SQLiteService, SyncManager, SubscriptionService, FirebaseService)     |
+-------------------------------------------------------------------------------+
|  Platform Infrastructure Layer: SQLite Engine, REST API, Platform Channels    |
|  (e.g., sqflite_common_ffi, http.Client, razorpay_flutter)                    |
+-------------------------------------------------------------------------------+
```

### 7.2 Navigation and Routing Architecture
- Managed centrally by `GoRouter` in `lib/main.dart` with route constants defined in `lib/routes/app_routes.dart`.
- Root shell is `AppShell` (`lib/app/navigation/app_shell.dart`), providing responsive Material 3 layout:
  - Mobile (<600dp): Bottom `NavigationBar`
  - Tablet/Desktop (>=600dp): Collapsible or persistent `NavigationDrawer`
- Routes:
  - Public/Auth: `/splash`, `/login`, `/portal-login`, `/forgot-password`
  - Authenticated App Shell: `/` (Dashboard), `/students`, `/batches`, `/attendance`, `/fees`, `/academics`, `/notices`, `/reports`, `/staff`, `/scheduling`, `/settings`
- Auth Guard (`_guardRedirect`): Automatically reroutes unauthenticated users to `/login`. Logged-in users hitting `/login` or `/splash` are redirected to `/`.

---

## 8. FLUTTER MODULE AND FEATURE BOUNDARIES

The application codebase is organized into clean domain modules under `lib/features/`:

| Feature Module | Presentation Path | Primary Responsibilities | Data Dependencies |
|---|---|---|---|
| **Dashboard** | `features/dashboard/presentation/` | High-level KPI cards, attendance summary charts, upcoming fee dues, quick actions | `AppState`, `Students`, `Batches`, `Attendance`, `Fees` |
| **Students** | `features/students/presentation/` | Directory, student profile, enrollment form sheet, Excel bulk import, batch assignment | `Students`, `Batches` |
| **Batches** | `features/batches/presentation/` | Class batch creation, capacity tracking, assigned teacher, schedule timing | `Batches`, `Students` |
| **Attendance** | `features/attendance/presentation/` | Daily roll-call, toggle Present/Absent/Late, absence notification triggers | `AttendanceRecords`, `Students`, `Batches` |
| **Fees** | `features/fees/presentation/` | Fee structure definitions, payment collection sheets, receipt generation, dues report | `FeeStructures`, `FeePayments`, `Students` |
| **Academics** | `features/academics/presentation/` | Homework assignments, student submissions, examination scheduling, mark entry | `Homework`, `Tests`, `HomeworkSubmissions` |
| **Notices** | `features/notices/presentation/` | Institute announcements, category filtering (urgent, general), broadcast dialog | `Notices` |
| **Reports** | `features/reports/presentation/` | Executive PDF report generation, financial summaries, attendance analytics | All Domain Repositories |
| **Staff** | `features/staff/presentation/` | Staff directory, role management (Teacher, Admin, Support), contact directory | `Settings:staff_directory_v1` |
| **Scheduling** | `features/scheduling/presentation/` | Weekly timetable slot management, academic holiday calendar | `Settings:timetable_slots_v1`, `Settings:holidays_v1` |
| **Settings** | `features/settings/presentation/` | Institute profile, cloud sync trigger, database JSON backup/restore, theme toggle | `AppState`, `SyncManager`, `BackupService` |

---

## 9. STATE MANAGEMENT ARCHITECTURE

- **Library**: `flutter_riverpod` (v2.5.1) paired with custom `AppState` (`ChangeNotifier`).
- **Core Global Providers**:
  - `appStateProvider`: Manages session identity (`instituteId`, `instituteName`, `activePlan`, `licenseKey`), pending sync counter, and active theme mode (`isDarkMode`).
  - Domain StateNotifiers:
    - `studentsProvider` (`StudentsNotifier`): Manages student list, searching, and filtering.
    - `batchesProvider` (`BatchesNotifier`): Manages class batches and enrolled counts.
    - `attendanceRecordsProvider`: Manages attendance logs for selected batch and date.
    - `feeStructuresProvider` / `feePaymentsProvider`: Manages fee collections and dues calculations.
    - `homeworksProvider` / `testsProvider` / `noticesProvider`: Manages academic assets.
- **State Invalidation Pattern**:
  When cloud data is restored or sync completes, providers are refreshed via `ref.invalidate(...)`, forcing an immediate reload from SQLite into reactive memory.

---

## 10. SQLITE LOCAL-FIRST ARCHITECTURE

### 10.1 Database Configuration
- **Database File**: `ryubreed_academia.db`
- **Schema Version**: 6
- **Pragmas**:
  - `PRAGMA foreign_keys = ON;` (Referential integrity enforcement)
  - `PRAGMA journal_mode = WAL;` (Write-Ahead Logging for non-blocking concurrent reads and writes)
  - `PRAGMA synchronous = NORMAL;` (Balance between disk durability and write throughput)
  - `PRAGMA cache_size = -32768;` (32MB in-memory page cache)

### 10.2 Table Inventory (16 Tables)
1. `Settings`: Key-value configuration storage (staff, timetable slots, holidays, licensing cache).
2. `Students`: Student demographic and academic profile data.
3. `Batches`: Class sections, subject definitions, and capacity constraints.
4. `Homework`: Homework assignments and deadlines.
5. `Tests`: Examination schedules and performance metrics.
6. `Notices`: Broadcast announcements and notice archives.
7. `FeeStructures`: Tuition fee schedule rules per batch.
8. `FeePayments`: Collected payments, receipt numbers, and payment methods.
9. `AttendanceRecords`: Student daily attendance logs.
10. `HomeworkSubmissions`: Student homework delivery and grading logs.
11. `StudyMaterials`: Digital study materials and resources.
12. `Chapters`: Course curriculum chapters and syllabus milestones.
13. `LessonPlans`: Daily teacher lesson objectives and activities.
14. `Notifications`: In-app and system notification history.
15. `DeletedRecords`: Deletion tombstones for synchronization tracking.
16. `SyncLogs`: Historical records of synchronization executions and diagnostics.

---

## 11. FIREBASE AUTHENTICATION ARCHITECTURE

- **Provider**: Firebase Authentication (Email / Password).
- **Institute Scoping**: The Firebase Auth User UID (`user.uid`) strictly serves as the unique `instituteId`.
- **Display Name**: The user's `displayName` stores the Institute Name.
- **Email Verification**: Triggered automatically upon registration (`user.sendEmailVerification()`).
- **Token Handling**:
  - Flutter app uses `user.getIdToken()` to pass short-lived JWTs to the Cloudflare Worker in the `Authorization: Bearer <token>` header.
  - The Cloudflare Worker validates the token cryptographically via `verifyFirebaseIdToken()` using Google public certificates, asserting `token.aud === FIREBASE_PROJECT_ID` and checking revocation against Firebase Auth REST.

---

## 12. CLOUD FIRESTORE ARCHITECTURE

### 12.1 Multi-Tenant Data Structure
All academic data is organized multi-tenant under root institute documents:
```
/institutes/{instituteId} (Root profile document)
   |
   +-- /license/current (Server-authoritative license mirror; client write DENIED)
   |
   +-- /settings/{doc} (e.g. settings/fcm for FCM push token synchronization)
   |
   +-- /subscription_orders/{orderId} (Server-recorded Razorpay order metadata)
   |
   +-- /processed_payments/{paymentId} (Server-recorded verified payment records)
   |
   +-- /students/{studentId} (Synced academic student records)
   +-- /batches/{batchId} (Synced batch records)
   +-- /feeStructures/{feeStructureId} (Synced fee structures)
   +-- /feePayments/{paymentId} (Synced payment records)
   +-- /attendanceRecords/{recordId} (Synced attendance logs)
   +-- /attendance/{attendanceId} (Synced batch attendance docs)
   +-- /fees/{feeId} (Synced fee receipt docs)
   +-- /homeworks/{homeworkId} (Synced homework assignments)
   +-- /tests/{testId} (Synced exam records)
   +-- /notices/{noticeId} (Synced notices)
   +-- /timetables/{timetableId} (Synced timetable entries)
   +-- /notifications/{notificationId} (Synced notifications)
   +-- /homeworkSubmissions/{submissionId} (Synced homework submissions)
   +-- /studyMaterials/{materialId} (Synced study resources)
   +-- /chapters/{chapterId} (Synced chapter tracking)
   +-- /lessonPlans/{planId} (Synced lesson plans)
   +-- /holidays/{holidayId} (Synced holiday entries)
```

### 12.2 Global Backend Collections (Worker & Admin Only)
- `/subscriptions/{subscriptionId}`: Authoritative subscription records.
- `/subscription_trials/{instituteId}`: Trial tracking records preventing duplicate trial usage.
- `/subscription_payments/{paymentId}`: Captured and verified payment records.
- `/subscription_audit_logs/{logId}`: Append-only system audit log.
- `/admin_users/{adminUid}`: Authorized platform administrators.
- `/subscription_idempotency/{key}`: Idempotency cache for payment activations.
- `/admin_idempotency/{key}`: Idempotency cache for admin mutations.

---

## 13. FIRESTORE SECURITY RULES & ENTITLEMENT POLICY

- **Version**: Rules Version 2 (`rules_version = '2';`).
- **Core Security Functions in `firestore.rules`**:
  1. `isInstituteOwner(instituteId)`: Requires caller to be authenticated and asserts `request.auth.uid == instituteId`.
  2. `isInitialGracePeriod(instituteId)`: Inspects root `/institutes/{instituteId}.createdAt`. Grants full sync access for 7 days (`createdAt <= request.time < createdAt + 7d`) immediately upon institute registration.
  3. `hasActiveLicenseDoc(instituteId)`: Checks `/institutes/{instituteId}/license/current`:
     ```javascript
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
     ```
  4. `canAccessInstituteSync(instituteId)`: `isInstituteOwner(instituteId) && (hasActiveLicenseDoc(instituteId) || isInitialGracePeriod(instituteId))`.
  5. Immutability Guards: Clients cannot modify restricted subscription fields on root institute profiles (`planTier`, `licenseKey`, `subscriptionStatus`, `isLifetime`, `trialUsed`, `activeSubscriptionId`).
  6. Client Write Denial: Direct client writes to `/license/*`, `/subscription_orders/*`, `/processed_payments/*`, `/subscriptions/*`, `/subscription_trials/*`, `/subscription_payments/*`, and audit logs are strictly denied (`allow write: if false;`).

### 13.1 Entitlement Policy & Defect Analysis
- **Active License**: `status == 'active'` with future timestamp `validUntil > request.time` -> Access Granted.
- **Trial License**: `status == 'trial'` with future timestamp `validUntil > request.time` -> Access Granted.
- **Expired License**: `status == 'expired'` or `validUntil <= request.time` -> Access Denied.
- **Revoked License**: `status == 'revoked'` -> Access Denied.
- **Lifetime License**: Server sets `isLifetime: true` with `validUntil: 2099-12-31`.
- **Policy Defect Regarding Missing/Malformed `validUntil`**:
  Notice lines 96-97 above: `!('validUntil' in get(...).data) || !(get(...).validUntil is timestamp)`.
  Currently, if `validUntil` is missing or not a timestamp, the rule evaluates to `true` (valid), bypassing expiry checks. While the Worker always writes valid timestamps in practice, this violates strict fail-closed security.
  **Target Intended Policy**: A missing or non-timestamp `validUntil` must evaluate to `false` (fail-closed), with a distinct exemption granted only when `isLifetime == true`.

---

## 14. CLOUDFLARE WORKER ARCHITECTURE

- **Deployment**: Edge Serverless function running on Cloudflare Workers (V8).
- **Entry Point**: `src/index.ts`.
- **Subsystems & Routes**:
  - `Public Routes`:
    - `GET /health`: Health check and Firestore REST connectivity status.
    - `GET /subscription/plans`: Public pricing plans (Core ₹99, Smart ₹199).
  - `Subscription Routes` (Institute Authenticated):
    - `GET /subscription/status`: Returns current verified plan and validity.
    - `POST /subscription/start-trial`: Atomically provisions 7-day trial.
    - `POST /subscription/refresh`: Refreshes and caches license status.
    - `POST /subscription/create-order`: Generates Razorpay payment order.
    - `POST /subscription/verify-payment`: Verifies HMAC signature and activates plan.
    - `POST /subscription/webhook`: Webhook listener for asynchronous payment events.
  - `Admin Routes` (`X-Admin-Api-Key` or Admin Auth Required):
    - `GET /admin/analytics`: Aggregate KPI metrics.
    - `GET /admin/institutes`: Institute listings and search.
    - `GET /admin/subscriptions`: Subscription listings with status filter.
    - `POST /admin/trials/grant`: Manually grant trial days.
    - `POST /admin/subscriptions/extend`: Extend active subscription.
    - `POST /admin/subscriptions/revoke`: Revoke institute license.
    - `GET /admin/plans` & `PUT /admin/plans`: Dynamic plan pricing management.
    - `GET /admin/audit-logs`: Audit trail inspection.
  - `Scheduled Cron Event`:
    - Hourly trigger running `ExpiryService.processDailyExpirations()` to transition expired subscriptions and send FCM reminders.

---

## 15. ADMIN DASHBOARD ARCHITECTURE

- **Framework**: Express.js server serving server-side rendered EJS views.
- **Authentication**: Firebase Auth Web SDK integration verifying ID tokens against Firebase Admin SDK.
- **Session Management**: `express-session` with secure cookies (`httpOnly: true`, `sameSite: 'strict'`, `secure: true` in production).
- **Protection**:
  - CSRF protection middleware on all state-changing forms.
  - Rate limiting middleware: 5 failed attempts locks out IP for 15 minutes.
  - Session regeneration (`req.session.regenerate`) upon login to prevent session fixation.
- **Worker Integration**: Routes proxy administrative actions to Cloudflare Worker via `WorkerApiClient` sending `X-Admin-Api-Key`.
- **Direct Database Fallback Defect (CR-2)**:
  `AdminController` currently falls back to direct `firebase-admin` batch operations when Worker fails. As stated in Section 1.1, this is an implementation defect. In the target architecture, this fallback must be replaced with strict error propagation to preserve Worker audit and idempotency.

---

## 16. SUBSCRIPTION AND LICENSING ARCHITECTURE

### 16.1 Plan Tiers
1. **Free / Unsubscribed**:
   - Access: Local-only operations in SQLite.
   - Cloud Sync: Blocked (`SyncStatus.offline`).
2. **Core Plan (`core99`)**:
   - Pricing: ₹99/month, ₹948/year.
   - Features: Basic Cloud Sync, Student Directory, Attendance, Fees, Notices, Timetable.
3. **Smart Plan (`smart199`)**:
   - Pricing: ₹199/month, ₹1908/year.
   - Features: Everything in Core + Automated PDF Invoices, Analytics, Study Materials, Syllabus Tracker, Priority Support.
4. **Trial Tier**:
   - Duration: 7 days.
   - Features: Full Smart Plan features enabled.
5. **Lifetime Access**:
   - Admin-granted tier valid until 2099-12-31.

### 16.2 Trial Provisioning Architecture & Current Limitations (CR-5)
- **Current Flow**:
  - `FirebaseService.registerInstitute` calls `unawaited(SubscriptionService.instance.startTrial(uid))` (lines 65-77).
  - While structured logging is present, the call is non-blocking. If the Cloudflare Worker is down or network drops, trial doc creation fails silently without surfacing an error to the registering user.
  - During the first 7 days, the institute is protected by `isInitialGracePeriod(instituteId)` in Firestore Rules. However, after day 7, if the license document was never written, cloud access is abruptly denied.
- **Target Architecture**:
  - Bounded retry mechanism with pending/success/failure provisioning status.
  - User-visible error notifications if backend trial provisioning fails.
  - Strict exclusion preventing the system administrator UID (`r8gGkQN9nbWcLjIdSJV7zuYYEFC2`) from consuming customer trial slots.

---

## 17. RAZORPAY PAYMENT ARCHITECTURE

### 17.1 Accurate Implementation Status
| Stage | Status | Notes |
|---|---|---|
| **1. Code Implemented** | **YES** | Implemented in `src/subscription/payment-service.ts` and `lib/screens/pricing_tier_modal.dart` |
| **2. Code Independently Tested** | **YES** | 34 automated unit tests in `cloudflare-worker` pass cleanly |
| **3. Credentials Configured** | **NO** | `RAZORPAY_KEY_ID`, `RAZORPAY_KEY_SECRET`, `RAZORPAY_WEBHOOK_SECRET` are unset |
| **4. Test-Mode Verified** | **NO** | No live sandbox transaction executed |
| **5. Live Verified** | **NO** | Live payments pending business registration and KYC |

**Current Classification**: CODE COMPLETE — PRODUCTION CREDENTIALS PENDING.

### 17.2 Fail-Closed Gateway Logic
- Evaluates `isConfigured()`: asserts non-empty `RAZORPAY_KEY_ID` and `RAZORPAY_KEY_SECRET`.
- When credentials are unset:
  - `createOrder`: Returns HTTP 200 with `{ success: false, configured: false, code: 'PAYMENT_GATEWAY_NOT_CONFIGURED', message: '...' }`.
  - `verifyPayment`: Rejects activation attempt with `PAYMENT_GATEWAY_NOT_CONFIGURED`.
  - Prohibits fake or simulated license activation in production code paths.

### 17.3 Cryptographic Verification & Constant-Time Byte Comparison ([REG-IMPL-02])
- **Current Implementation Defect**:
  In `payment-service.ts` line 166 and line 413, signature comparison uses standard JavaScript equality:
  `expectedSignature.toLowerCase() === signature.trim().toLowerCase()`
  This is NOT constant-time; standard string comparison terminates at the first mismatched character, creating an informational timing side-channel.
- **Cloudflare Workers Runtime Cryptographic Compatibility Specification**:
  Because Cloudflare Workers executes on the V8 `workerd` runtime rather than standard Node.js, code must NOT assume `node:crypto` or `crypto.timingSafeEqual` is available globally without Node compatibility flags.
  The constant-time comparison must be implemented using pure Web Crypto / ECMAScript byte comparison:
  1. **Strict Input Length Validation**:
     - HMAC-SHA256 hex signatures are strictly 64 hexadecimal characters (`/^[0-9a-fA-F]{64}$/`).
     - If `receivedSignature.trim().length !== 64`, or if it contains non-hex characters, the function must immediately fail closed without byte iteration.
  2. **Hexadecimal Decoding**:
     - Decode the received 64-character hex string into a 32-byte `Uint8Array`.
     - Decode character pairs using `parseInt(hex.slice(i, i + 2), 16)`. If any byte is `NaN`, fail closed.
  3. **Equal-Length Constant-Time XOR Accumulator**:
     - Both buffers (`expectedSignatureBuffer: ArrayBuffer` from `crypto.subtle.sign` and `receivedBytes: Uint8Array`) are guaranteed to be exactly 32 bytes.
     - Compare via an invariant bitwise XOR loop:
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
     - This loop executes in deterministic $O(1)$ constant time (exactly 32 iterations) with zero branching on byte mismatch, preventing timing side-channel leaks across any JavaScript runtime.
- **Webhook Verification**:
  - Validates `X-Razorpay-Signature` against HMAC-SHA256 of raw UTF-8 body using `RAZORPAY_WEBHOOK_SECRET` via the same constant-time byte comparison.
- **Anti-Tampering Price & Order Binding**:
  Worker queries `institutes/{id}/subscription_orders/{orderId}` before verification, validating `orderDoc.planId === requestedPlanId` and `orderDoc.amount === expectedPriceINR`.

---

## 18. BACKUP, RESTORE AND SYNCHRONIZATION ARCHITECTURE

The system implements three distinct and independent data mobility workflows:

### Workflow A: Local Database JSON Export (SQLite -> JSON File)
- **Entry Point**: `SettingsScreen._exportDatabaseBackup(state)` -> `BackupService.exportFullBackup()`.
- **Source**: Local SQLite database tables for the active `instituteId`.
- **Destination**: Formatted JSON file (`ryubreed_backup_v2`).
- **Validation**: Schema column verification via `PRAGMA table_info`.
- **Status**: **IMPLEMENTED AND VERIFIED (UNIT TESTS)**.

### Workflow B: Local Database JSON Import (JSON File -> SQLite)
- **Entry Point**: `SettingsScreen._handleImportDatabaseBackup(state)` -> `BackupService.importFullBackup()`.
- **Source**: Uploaded JSON backup map.
- **Destination**: Local SQLite database.
- **Transaction**: Wrapped in `db.transaction(...)` for complete rollback on failure.
- **Conflict Handling**: `ConflictAlgorithm.replace` with incoming rows tagged `syncStatus = 0`.
- **Status**: **IMPLEMENTED AND VERIFIED (UNIT TESTS)**.

### Workflow C: Cloud Synchronization & Full Cloud Restore (SQLite <-> Firestore)
- **Bidirectional Sync (`SyncManager.performSync`)**:
  - Push: Chunks dirty records (`syncStatus = 0`) in batches of 400. Updates SQLite to `syncStatus = 1` upon commit.
  - Pull: Fetches remote records modified since `last_sync_timestamp`. Reconciles conflicts via `lastModified`.
- **Full Cloud Restore (`SyncManager.pullInitialDataFromCloud`)**:
  - Bypasses delta timestamps to rebuild local SQLite from all 13 Firestore subcollections in dependency order (`Batches` before `Students`).
  - Calls `loadDataFromLocalSQLite()` and invalidates all Riverpod providers.
- **Status**: **IMPLEMENTED; NOT RUNTIME E2E VERIFIED (CR-3)** (No populated SQLite -> Firestore -> empty SQLite test executed with live cloud).

---

## 19. AUTHENTICATION AND AUTHORIZATION BOUNDARIES

```
+-------------------------------------------------------------------------------+
|                       AUTHENTICATION & AUTHORIZATION MAP                      |
+-------------------------------------------------------------------------------+
| Boundary 1: Customer Institute                                                |
| - Authenticated by: Firebase Auth Client SDK                                  |
| - Identity Claim: request.auth.uid                                            |
| - Permitted Firestore Scope: /institutes/{request.auth.uid}/**                |
| - Prohibited Scope: /admin_users/**, /subscription_audit_logs/**              |
+-------------------------------------------------------------------------------+
| Boundary 2: Platform System Administrator                                     |
| - Authenticated by: Firebase Admin SDK / Node.js Session Cookie               |
| - Identity Claim: UID matches ADMIN_ID or exists in /admin_users              |
| - Permitted Scope: Admin Dashboard UI, Worker /admin/* endpoints              |
| - Shared Key: X-Admin-Api-Key for Worker Server-to-Server communication       |
+-------------------------------------------------------------------------------+
| Boundary 3: Cloudflare Worker Edge Runtime                                    |
| - Authenticated by: Google OAuth2 Service Account JWT                         |
| - Firestore Scope: Global read/write access via Firestore REST API            |
| - Role: Authoritative writer for licensing, orders, and payments              |
+-------------------------------------------------------------------------------+
```

---

## 20. DATA OWNERSHIP AND SOURCE-OF-TRUTH MATRIX

| Domain / Entity | Authoritative Component | Secondary / Mirror | Conflict Mechanism |
|---|---|---|---|
| Academic Records (Students, Batches) | Local SQLite | Cloud Firestore | Monotonic `lastModified` |
| Operational Records (Attendance, Fees) | Local SQLite | Cloud Firestore | Monotonic `lastModified` |
| User Identity & Credentials | Firebase Authentication | None | Firebase Auth Provider |
| Subscription Entitlements | Cloudflare Worker | Firestore `/license/current` | Worker Calculation |
| Cloud License Document | Cloudflare Worker | Local SQLite Settings | Worker Overwrites Local |
| Razorpay Orders & Payments | Cloudflare Worker | Firestore Subcollections | Gateway Verification |
| Platform Analytics & Audit Logs | Cloud Firestore | Admin Dashboard Views | Append-Only Logs |

---

## 21. EXTERNAL SERVICE DEPENDENCIES

1. **Google Firebase**:
   - `Firebase Auth`: Identity provider for customer institutes and admins.
   - `Cloud Firestore`: Cloud document database for sync and licensing.
   - `Firebase Cloud Messaging`: Push notification delivery channel.
2. **Cloudflare**:
   - `Workers`: Edge serverless execution runtime for licensing backend.
   - `Cron Triggers`: Automated hourly expiry detection.
3. **Razorpay**:
   - Payment gateway for INR credit card, UPI, debit card, and net banking processing.

---

## 22. FIREBASE SPARK BILLING CONSTRAINTS

The architecture operates strictly within the **Firebase Spark Free Tier**:
- **Cloud Functions**: ZERO deployed (all backend computation executes on Cloudflare Workers).
- **Cloud Storage**: ZERO buckets used for media/data (PDFs generated on-device).
- **Firestore Operations**:
  - Reads: 50,000 / day (optimized via delta timestamps).
  - Writes: 20,000 / day (optimized via batching 400 operations per commit).
  - Storage: <1 GiB free tier allowance.
- **Cost**: ₹0.00 / month within free quota limits. Exceeding free limits results in operation denial or requires migration planning.

---

## 23. DEPLOYMENT BOUNDARIES

```
+-------------------------------------------------------------------------------+
|                             DEPLOYMENT BOUNDARIES                             |
+-------------------------------------------------------------------------------+
| 1. Flutter Client:                                                            |
|    - Android: Google Play Store (App Bundle) / Direct APK                     |
|    - Web: Firebase Hosting (`build/web` via `firebase.json`)                  |
|    - Desktop: Windows Executable                                              |
+-------------------------------------------------------------------------------+
| 2. Cloudflare Worker:                                                         |
|    - Deployed via Wrangler CLI (`wrangler deploy`)                            |
|    - Bound Secrets: `wrangler secret put <KEY>`                               |
+-------------------------------------------------------------------------------+
| 3. Node.js Admin Dashboard:                                                   |
|    - Deployed as Node.js web service on Render / Railway / Cloud Run          |
|    - Configuration: Standard environment variables                            |
+-------------------------------------------------------------------------------+
```

---

## 24. NON-NEGOTIABLE ARCHITECTURAL DECISIONS

1. **SQLite Local-First Architecture Must Remain**: No refactoring to direct cloud-only CRUD is allowed. Offline capability is fundamental.
2. **Cloudflare Worker Remains the Authoritative License Authority**: The Flutter client must NEVER write directly to `/license/current` or `/subscriptions/*`.
3. **Firebase Spark Plan Exclusivity**: Zero Cloud Functions and zero Blaze billing dependencies may be introduced.
4. **Fail-Closed Financial Processing**: Payment endpoints must fail closed when credentials are unset. No mock or dummy subscription activations are permitted in production code paths.
5. **Multi-Tenant Scoping by Institute UID**: Academic data must always be scoped under `/institutes/{instituteId}/*`.

---

## 25. PROHIBITED ARCHITECTURAL CHANGES

- **PROHIBITED**: Migrating SQLite to Hive, Isar, or SharedPreferences for academic data.
- **PROHIBITED**: Upgrading Firebase project to Blaze plan or creating Cloud Functions.
- **PROHIBITED**: Allowing client-side writes to Firestore `/license/current`.
- **PROHIBITED**: Removing `isInitialGracePeriod(instituteId)` from `firestore.rules`.
- **PROHIBITED**: Hardcoding live payment credentials in code or repository files.
- **PROHIBITED**: Altering the 400-document batch chunking limit in `SyncManager`.
- **PROHIBITED**: Allowing the Admin Dashboard to write directly to Firestore bypassing Cloudflare Worker authorization.

---

## 26. ARCHITECTURAL CHANGE-CONTROL PROCESS

Any future code change that alters a documented architectural decision must adhere to this strict protocol:
1. **Explicit Identification**: The proposed architectural deviation must be explicitly identified in writing.
2. **Technical Justification**: Source evidence showing why the current design is inadequate or broken must be provided.
3. **Impact Analysis**: The change must document impacts across Flutter, Worker, and Admin Dashboard.
4. **Migration & Compatibility Plan**: A backwards-compatible data migration runbook must be detailed.
5. **Formal Approval**: Explicit approval from the Principal Architect must be received BEFORE code implementation begins.
6. **No Silent Changes**: Silent alterations to database schemas, Firestore paths, sync policies, or billing plans will result in rejection.

---

## 27. CANONICAL DEFECT AND GAP REGISTER (PHASE 0.2 FROZEN BASELINE)

All defects, verification gaps, and blockers are canonically registered in `REPORT.txt`. Every implementation task in Phase 1 maps strictly to these canonical identifiers:

1. **[REG-IMPL-01] (Legacy CR-2) Admin Fallback Mutation Bypass**:
   - Severity: CRITICAL | Category: Implementation Defect
   - Target: Remove direct `firebase-admin` batch write fallbacks in `admin-controller.js:274-323, 331-398, 404-460, 463-497`; fail closed with HTTP 503 if Worker is unreachable.
2. **[REG-IMPL-02] (Legacy CR-4 Crypto) Razorpay Constant-Time Byte Comparison**:
   - Severity: HIGH | Category: Implementation Defect
   - Target: Replace standard string equality `===` in `payment-service.ts:166, 413` with input length check (64 hex chars), hex decoding to 32-byte `Uint8Array`, and invariant XOR byte comparison loop compatible with Cloudflare Workers runtime.
3. **[REG-IMPL-03] (Legacy CR-5) Registration Trial Provisioning Resiliency**:
   - Severity: HIGH | Category: Implementation Defect
   - Target: Replace fire-and-forget `startTrial` in `firebase_service.dart:65-77` with persistent SQLite pending flag (`pending_trial_provisioning = 1`), automatic retry on sync, and UI retry action.
4. **[REG-IMPL-04] (Legacy CR-6 Rules) Firestore Rules `validUntil` Fail-Closed Hardening**:
   - Severity: HIGH | Category: Implementation Defect
   - Target: Harden `firestore.rules:96-100` so missing or non-timestamp `validUntil` evaluates to `false` (fail-closed), permitting exemption only when `isLifetime == true`.
5. **[REG-VERIF-01] (Legacy CR-1) Firestore Rules Emulator Runtime Validation**:
   - Severity: CRITICAL | Category: Missing Verification
   - Target: Start local Firestore emulator on `127.0.0.1:8080` and execute all 16 test suites in `test/firestore_rules_emulator.test.mjs` to 100% pass rate.
6. **[REG-VERIF-02] (Legacy CR-3) Cloud Sync and Full Cloud Restore E2E Verification**:
   - Severity: HIGH | Category: Missing Verification
   - Target: Execute automated end-to-end integration test validating SQLite populated data -> Firestore sync -> SQLite wipe -> Full Cloud Restore with 100% referential integrity across 13 tables.
7. **[REG-EXT-01] (Legacy External Blocker) Razorpay Live Credentials & Sandbox Verification**:
   - Severity: HIGH (Production Blocker; Non-blocking for offline code development) | Category: External Blocker
   - Target: Inject live/test `RAZORPAY_KEY_ID`, `RAZORPAY_KEY_SECRET`, and `RAZORPAY_WEBHOOK_SECRET` via `wrangler secret put` once merchant KYC is approved. Gateway operates fail-closed in the interim.

---
**ARCHITECTURAL SPECIFICATION FROZEN AND AUTHORITATIVE — PHASE 0.2 VALIDATED**
