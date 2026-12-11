# RyuBreed Academia 🎓

> **Enterprise-Grade, Local-First Coaching & Academy Management System**  
> Built with Flutter, Riverpod, and SQLite for high-performance offline resilience and cross-platform flexibility (Android, iOS, Web, Windows, macOS, Linux).

---

## 🌟 Key Features

### 👨‍🎓 Student Management & Enrollment
- **Multi-Student Admission**: Fast multi-card enrollment form for onboarding student batches in one atomic transaction.
- **Excel Spreadsheet Import**: Ingest student rosters from `.xlsx` files with automatic column alias normalization, 10-digit phone verification, duplicate roll detection, and validation reports.
- **Active / Inactive Lifecycle**: Filter active learners across all dashboards while preserving historical records for inactive students.
- **Detailed Profiles**: Track attendance percentages, fee balances, parent/guardian contact details, and academic performance.

### 🏫 Classroom Batches
- Real-time batch capacity bars and live enrollment statistics.
- Subject, teacher, schedule timing, and classroom assignments.
- Automatic student counter synchronization on enrollment, deletion, or batch transfers.

### 📋 Attendance & WhatsApp Absentee Queue
- Fast roll-call marking with status toggles (`Present`, `Absent`, `Late`, `Excused`).
- **Sequential WhatsApp Queue**: Automatically queues absent students with customized message templates and direct `whatsapp://` deep-linking.
- Mobile-responsive action layout with "Mark as Sent", "Re-open WhatsApp", and "Skip" capabilities.

### 💳 Fee Collection & Financial Ledgers
- Configurable fee structures per batch (Monthly, Quarterly, Annually, One-time).
- Safe collection flow with batch-first student selection and overflow-safe dropdowns.
- Pending dues ledger and payment history tracking.
- Digital receipt generation with printable PDF export.
- Integrated payment verification supporting offline cash/UPI and online Razorpay orders.

### 📚 Academics, Homework & Tests
- Assignment distribution with multiple file attachments/links.
- Submission tracking, grading, and completion toggles.
- Test score recording, class averages, and top performer recognition.

### 👩‍🏫 Staff & Scheduling
- Faculty directory with role-based permissions (`Admin`, `Teacher`, `Staff`).
- Weekly periodic timetable with day-wise slot scheduling.
- Institutional holiday calendar and academic break management.

### 📢 Notices & Announcements
- Multi-channel circulars with audience targeting (`All`, specific batch, or role).
- Important & Urgent broadcast badges with real-time read receipts.

### 🔐 Subscription & Multi-Tier Licensing
- Built-in multi-tier subscription engine:
  - **Starter (Free)**: Up to 25 students.
  - **Core (₹99/mo)**: Up to 100 students.
  - **Smart (₹199/mo)**: Up to 250 students.
  - **Pro (₹499/mo)**: Up to 600 students.
  - **Growth (₹999/mo)**: Unlimited students.
- Strict limit enforcement and upgrade flows.

---

## 🏗️ Architecture & Technical Design

RyuBreed Academia adheres to a **Local-First Clean Architecture** with **Feature-First modular organization** and **Unidirectional Data Flow**:

```
+-------------------------------------------------------------------------+
|                           PRESENTATION LAYER                            |
|  - Feature Screens (Students, Batches, Attendance, Fees, Academics)     |
|  - Bottom Sheets & Modals (StudentFormSheet, PaymentCollectionSheet)    |
|  - Shared Components (AppDock, AppHeader, AppCard, EmptyView)           |
+------------------------------------+------------------------------------+
                                     | Watches State / Dispatches Commands
                                     v
+------------------------------------+------------------------------------+
|                        STATE MANAGEMENT LAYER                           |
|  - Riverpod AsyncNotifiers (StudentsNotifier, BatchesNotifier, etc.)   |
|  - Computed / Filtered Providers (studentsCountProvider, totalFeeDue)   |
|  - AppState (Institutional Profile, Active Plan Tier)                   |
+------------------------------------+------------------------------------+
                                     | Injects Repository Interfaces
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
|  - SQLiteService: Schema versioning, migrations (v1 -> v5), indexes    |
|  - Background SyncManager: Firestore sync engine & conflict resolution  |
+-------------------------------------------------------------------------+
```

For detailed architectural specifications, see [ARCHITECTURE.md](file:///d:/RyuBreed/ryubreedacedemia/ARCHITECTURE.md).  
For the history of architectural decision records (ADRs 1–15), see [DECISIONS.md](file:///d:/RyuBreed/ryubreedacedemia/DECISIONS.md).

---

## 📁 Project Structure

```text
lib/
├── app/                  # Application bootstrap, navigation shell, and routing
├── core/
│   ├── subscription/     # PlanTier models and subscription services
│   ├── ui/               # Standard loading, empty, and error views
│   └── validation/       # Centralized form and input validators
├── database/             # SQLiteService, migrations, cross-platform factories
├── features/             # Feature-first modules (UI, forms, sheets, services)
│   ├── academics/
│   ├── attendance/
│   ├── batches/
│   ├── dashboard/
│   ├── fees/
│   ├── notices/
│   ├── reports/
│   ├── scheduling/
│   ├── settings/
│   ├── staff/
│   └── students/
├── models/               # Decoupled, pure Dart domain entities
├── providers/            # Riverpod AsyncNotifiers and computed providers
├── repositories/         # Abstract repository contracts and SQLite adapters
├── screens/              # Authentication and student/parent portals
├── services/             # Firebase, PDF generation, and external utilities
├── sync/                 # Local-to-cloud bidirectional synchronization engine
├── theme/                # Design system tokens, AppColors, and AppTheme
└── widgets/              # Reusable design system components (AppCard, etc.)
```




