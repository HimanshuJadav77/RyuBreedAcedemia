# Design Decisions

## 1. Asymmetric Card Design
- Introduced `AppCard` with a sharp top‑left corner and rounded other corners to give a distinctive visual identity.
- Implemented using a `GlassContainer` for a glass‑morphic effect (blur, subtle gradient). This aligns with the modern UI direction and keeps the card lightweight.
- Replaced existing empty and notice cards with `AppCard` to enforce a consistent look across the dashboard.

## 2. Side Navigation
- Added `SideNav` widget providing a slide‑in drawer. It respects `MediaQuery.disableAnimations` to honor reduced‑motion preferences.
- Integrated via a menu button in `AppHeader`. The drawer is shown with a transparent barrier to keep the underlying UI visible.

## 3. Theming & Fonts
- Switched to Google Fonts (`Spectral` for headings, `Inter` for body) for better typographic hierarchy.
- Updated `AppTheme` to use the new fonts and asymmetric `CardTheme` shape.

## 4. Opacity Helper
- Continued usage of the project‑specific `withValues(alpha:)` method (instead of `withOpacity`) for consistency with existing code.

## 5. Dependency Management
- Restored `connectivity_plus` in `pubspec.yaml` (was inadvertently removed) and kept `google_fonts`.

## 6. State & Architecture
- Kept Riverpod for state management, preserving the existing architecture while adding new UI components.
- Documentation (`ARCHITECTURE.md`) added to capture the layered approach.

## 7. SQLite Schema Migration (v4 -> v5)
- Added `attachments TEXT` column to `Homework` table with automated `ALTER TABLE Homework ADD COLUMN attachments TEXT;` in `_onUpgrade` and defensive column check in `_onOpen`.
- Safely maintains existing user databases without data loss or table recreation.

## 8. Fee Collection UX & Overflow Protection
- Reordered selection in `PaymentCollectionSheet`: requires choosing Classroom Batch first, which dynamically filters students to active members of that batch.
- Enforced `isExpanded: true` on all `DropdownButtonFormField` components to prevent `RenderFlex` horizontal overflow on compact viewports.

## 9. Attendance Queue Mobile Responsiveness
- Redesigned WhatsApp notification actions in `AbsenceNotificationSheet` to use a 2-tier responsive action layout (`Mark as Sent` as primary accent button; `Re-open WhatsApp` & `Skip` as secondary outline buttons).
- Converted metrics summary row to responsive `Wrap` layout to eliminate clipping on screens <400px width.

## 10. Multi-Student Enrollment & Excel Import
- Built `MultiStudentFormSheet` supporting multi-card entry, independent field validation, batch/roll uniqueness checking, and atomic transaction persistence via `StudentRepository.admitMultipleStudents()`.
- Implemented `StudentExcelService` and `StudentExcelImportSheet` with header alias normalization, leading-zero preservation, validation reporting, duplicate skipping policy, and sample workbook template generation.

## 11. Domain Model Decoupling & Extraction
- Extracted 11 modular domain models (`StudentModel`, `BatchModel`, `FeeModel`, `AttendanceRecordModel`, `StaffModel`, `HolidayModel`, `HomeworkModel`, `TestModel`, `NoticeModel`, `AcademicContentModel`, `PortalUserModel`) out of the monolithic 1,970-line `lib/state/app_state.dart` into dedicated files under `lib/models/`.
- Preserved 100% backward compatibility by re-exporting all models from `app_state.dart`, allowing existing consumer widgets and test suites to function without disruption.

## 12. Centralized Validation Architecture
- Consolidated ad-hoc regex and string sanitization logic into `lib/core/validation/validators.dart`.
- Established strict, testable validators for required fields, phone numbers (10-15 digits with non-digit stripping), RFC-compliant emails, positive fee amounts, and roll numbers.
- Verified behavior via 7 unit tests in `test/validators_test.dart`.

## 13. Repository Pattern & Dependency Inversion
- Introduced abstract contracts and concrete SQLite implementations for remaining infrastructure features:
  - `IStaffRepository` / `StaffRepository` (Settings serialized directory)
  - `ISchedulingRepository` / `SchedulingRepository` (Timetable slots and holidays)
  - `INoticeRepository` / `NoticeRepository` (Notices, targeted broadcasting, read receipts)
- Injected repository providers into `StaffNotifier`, `TimetableNotifier`, `HolidaysNotifier`, and `NoticesNotifier`, eliminating direct SQLite imports from presentation controllers.

## 14. Canonical Subscription Model
- Unified disparate `PlanTier` and `PlanTierConfig` definitions into `lib/core/subscription/subscription_model.dart`.
- Deprecated legacy enum alias `smart299` in favor of `smart199`, maintaining exhaustive switch handling across all tiers.

## 15. Database Compound Indexes & Query Optimization
- Enhanced `_createIndexes` in `SQLiteService`:
  - Added compound index `idx_students_batch_roll ON Students(batch, rollNo)` for instantaneous duplicate detection and enrollment filtering.
  - Added compound index `idx_fee_payments_student_date ON FeePayments(studentId, paymentDate)` for high-frequency fee history queries.
  - Added compound index `idx_attendance_batch_date ON AttendanceRecords(batch, date)` for daily attendance sheet lookups.
  - Replaced invalid `idx_notices_batch` with `idx_notices_target ON Notices(target)` and `idx_notices_institute ON Notices(instituteId)`.

---

These decisions collectively enforce clean architectural boundaries, eliminate code duplication, enhance testability, and optimize database read performance across the entire application.

