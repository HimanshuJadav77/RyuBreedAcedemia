# Ryubreed Academia — System Architecture & Engineering Standards

## 1. Architectural Philosophy & Overview
Ryubreed Academia is a **local-first, enterprise-grade education management mobile and web application** designed for coaching institutes, tuition centers, and academies. It is built using Flutter, Dart 3, SQLite (`sqflite`), and Riverpod (`flutter_riverpod`).

The architecture adheres to:
- **Clean Architecture Principles**: Strict separation between Presentation, Domain, Repository, and Data layers.
- **SOLID & DRY Standards**: Single Responsibility for classes, Open/Closed for extensible services, Dependency Inversion for data access, and centralized validation rules.
- **Local-First & Offline-First Persistence**: All CRUD workflows commit synchronously to local SQLite transactions, enabling instantaneous UI updates, offline functionality, and resilient background synchronization.
- **Unidirectional Data Flow**: User interactions mutate state via Riverpod `AsyncNotifier` controllers, which delegate to typed repository contracts and push immutable state updates back to listening UI widgets.

```
+-------------------------------------------------------------------------+
|                           PRESENTATION LAYER                            |
|  - Feature Screens (Students, Batches, Attendance, Fees, Academics)     |
|  - Bottom Sheets & Modals (StudentFormSheet, PaymentCollectionSheet)    |
|  - Shared Components (AppDock, AppHeader, AppCard, EmptyView)           |
+------------------------------------+------------------------------------+
                                     | Dispatches User Commands / Watches State
                                     v
+------------------------------------+------------------------------------+
|                        STATE MANAGEMENT LAYER                           |
|  - Riverpod AsyncNotifiers (StudentsNotifier, BatchesNotifier, etc.)   |
|  - Computed / Derived Providers (studentsCountProvider, totalFeeDue)    |
|  - Core AppStateNotifier (Institutional Profile, Active Plan Tier)      |
+------------------------------------+------------------------------------+
                                     | Injects & Calls
                                     v
+------------------------------------+------------------------------------+
|                         REPOSITORY LAYER                                |
|  - Contracts: IStudentRepository, IBatchRepository, IFeeRepository,    |
|               IStaffRepository, ISchedulingRepository, INoticeRepo      |
|  - Implementations: Typed queries, transaction management, error safety |
+------------------------------------+------------------------------------+
                                     | Reads / Writes
                                     v
+------------------------------------+------------------------------------+
|                   DATA & INFRASTRUCTURE LAYER                           |
|  - SQLiteService: Schema versioning, ordered migrations (v1 -> v5)     |
|  - Compound Indexes: (batch, rollNo), (studentId, paymentDate), etc.   |
|  - Background SyncManager: Firestore sync engine & conflict resolution  |
+-------------------------------------------------------------------------+
```

---

## 2. Layered Structure & Module Responsibilities

### 2.1 Domain Layer (`lib/models/`)
Contains pure Dart data models decoupled from state management, serialization, and presentation logic:
- `student_model.dart`: Canonical `StudentModel` with status evaluation (`isActive`, `isInactive`), attendance percentages, and fee dues.
- `batch_model.dart`: Classroom batch entity with capacity, enrollment counters, and scheduling metadata.
- `fee_model.dart`: `FeeStructureModel`, `FeePaymentModel`, and `FeePaymentStatus` enum.
- `attendance_model.dart`: `AttendanceRecordModel` with status tags (`Present`, `Absent`, `Late`, `Excused`).
- `staff_model.dart`: `StaffModel` representing instructors, administrators, and staff roles.
- `holiday_model.dart`: Institutional holidays and academic breaks.
- `academic_content_model.dart`: Study materials, chapters, lesson plans, and homework submissions.
- `notice_model.dart`: Institutional notices, circulars, and target audience metadata.
- `portal_user_model.dart`: User credentials, roles (`admin`, `teacher`, `student`, `parent`), and permissions.
- `subscription_model.dart` (`lib/core/subscription/`): Canonical subscription tier definition (`PlanTier.starter`, `core99`, `smart199`, `pro499`, `growth999`) and feature limitations (`PlanTierConfig`).

### 2.2 Validation & Core Utilities (`lib/core/validation/`)
- `validators.dart`: Authoritative, independently testable validation rules:
  - `required(val, {fieldName})`: Non-empty check.
  - `normalizePhone(val)` & `isValidPhone(val)`: Normalizes non-digits, preserves leading zeroes, ensures 10-15 digits.
  - `phone(val, {isRequired, fieldName})`: Phone form field validator.
  - `email(val, {isRequired})`: RFC-compliant email validation.
  - `positiveAmount(val, {isRequired, fieldName})`: Financial number parsing & positive constraint.
  - `rollNumber(val, {isRequired})`: Student roll number length and character constraints.

### 2.3 Repository Layer (`lib/repositories/`)
Decouples state notifiers and UI widgets from direct database execution:
- `IStaffRepository` / `StaffRepository`: Manages faculty directory persistence via Settings table.
- `ISchedulingRepository` / `SchedulingRepository`: Persists weekly lecture timetables and holidays.
- `INoticeRepository` / `NoticeRepository`: Handles institutional notices, target broadcasting, and read receipts.
- `IStudentRepository` / `StudentRepository`: Manages student admissions, updates, and batch mutations.
- `IBatchRepository` / `BatchRepository`: Handles batch capacity and classroom allocations.

### 2.4 State Management Layer (`lib/providers/`)
Built with Riverpod for predictable, reactive, unidirectional data flow:
- `studentsProvider` (`StudentsNotifier`): Manages student collection, mutations, and batch count syncing.
- `batchesProvider` (`BatchesNotifier`): Manages batch list, capacity tracking, and student counts.
- `feePaymentsProvider` (`FeePaymentsNotifier`): Coordinates payment recording, receipt numbering, and dues calculations.
- `attendanceRecordsProvider` (`AttendanceRecordsNotifier`): Records daily attendance and manages absentee queues.
- `staffProvider` (`StaffNotifier`): Injects `staffRepositoryProvider`.
- `timetableProvider` & `holidaysProvider`: Injects `schedulingRepositoryProvider`.
- `noticesProvider` (`NoticesNotifier`): Injects `noticeRepositoryProvider`.

### 2.5 Data & Persistence Layer (`lib/database/`)
- `SQLiteService`:
  - Singleton database access with deferred initialization.
  - Versioned migrations (`_onUpgrade`) with incremental steps (v1 -> v5).
  - Defensive index creation (`_createIndexes`) in `_onOpen` ensuring high-speed index coverage across all tables:
    - `idx_students_batch_roll ON Students(batch, rollNo)`
    - `idx_fee_payments_student_date ON FeePayments(studentId, paymentDate)`
    - `idx_attendance_batch_date ON AttendanceRecords(batch, date)`
    - `idx_notices_target ON Notices(target)`

---

## 3. Design System & UI/UX Standards

### 3.1 Color & Typography Tokens
- Centralized in `lib/theme/app_theme.dart` and `lib/theme/app_colors.dart`.
- Uses Google Fonts: `Spectral` for editorial headings, `Inter` for functional data tables and UI labels.
- Theme switching supported seamlessly across Light and Dark palettes without hardcoded contrast breaks.

### 3.2 Asymmetric Card Design
- `AppCard` incorporates a distinctive brand signature (sharp top-left corner with 0px radius, 14px rounded on remaining corners) coupled with subtle glass-morphic blur.

### 3.3 Form & Input Architecture
- All `DropdownButtonFormField` widgets set `isExpanded: true` to prevent `RenderFlex` overflow on narrow viewports.
- Action sheets scroll internally (`SingleChildScrollView` with `bottom: MediaQuery.of(context).viewInsets.bottom`) to prevent keyboard obstruction.

---

## 4. Testing & Verification Gates
The project maintains a three-tier quality strategy:
1. **Unit Tests**: Domain models, subscription limits, validators (`test/validators_test.dart`), and Excel parsing algorithms.
2. **Widget Tests**: Screen rendering, form validation, dropdown selection, filter toggling, and button states.
3. **Integration & Regression Tests**: End-to-end multi-student enrollment, database migrations, absentee queue progression, and responsive layouts.