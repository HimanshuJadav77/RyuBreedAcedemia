# RyuBreed Academia — Architecture Documentation

**Document Version:** 1.0.0  
**Target Platform:** Flutter Multiplatform (Android, Web, Windows/Desktop)  
**Architecture Pattern:** Feature-First Clean Architecture + Riverpod State Management + Local-First SQLite Persistence  

---

## 1. System Overview & Core Architectural Principles

RyuBreed Academia is an enterprise academic and institute management suite built for offline resilience, high operational speed, and cloud synchronization. The system adheres to:

1. **SOLID Principles:**
   - **Single Responsibility Principle (SRP):** Each repository, notifier, and widget owns a single domain boundary. Database queries are isolated from widgets, validation is decoupled from controllers, and routing logic is centralized.
   - **Open/Closed Principle (OCP):** New academic modules (e.g., examinations, attendance modes) extend base repository contracts without modifying core synchronization or persistence engines.
   - **Liskov Substitution Principle (LSP):** Base repository interfaces (`BaseRepository<T>`) define consistent CRUD contracts implemented predictably by feature repositories.
   - **Interface Segregation Principle (ISP):** Small, focused interfaces are used for platform database factory providers and feature data sources.
   - **Dependency Inversion Principle (DIP):** Presentation layers depend on abstract Riverpod providers rather than direct concrete SQLite or Firestore singletons.

2. **Local-First Synchronization Architecture:**
   - The primary source of truth during interactive usage is the **local SQLite database**.
   - Offline actions are committed locally with zero network latency.
   - Remote changes from Cloud Firestore are synchronized bidirectionally through `SyncManager` using timestamp delta queries and tombstone records (`DeletedRecords`).

3. **Multiplatform Database Strategy:**
   - **Android / iOS:** Native C-based SQLite via `sqflite`.
   - **Web:** SQLite compiled to WebAssembly (WASM) via `sqflite_common_ffi_web` backed by browser IndexedDB.
   - **Windows / Linux / macOS:** SQLite FFI dynamic libraries via `sqflite_common_ffi`.

---

## 2. Directory & Component Structure

```
lib/
├── app/
│   └── navigation/
│       ├── app_destinations.dart       # Navigation destination metadata
│       └── app_shell.dart              # Responsive Shell: NavigationBar, NavigationRail, NavigationDrawer
├── core/
│   ├── subscription/
│   │   ├── subscription_model.dart     # Subscription tier domain models & limits
│   │   └── subscription_service.dart   # Server-side license validation logic
│   ├── ui/
│   │   ├── empty_view.dart             # Standardized empty state widget
│   │   ├── error_view.dart             # Standardized error state widget with retry
│   │   └── loading_view.dart           # Standardized loading state widget
│   └── validation/
│       └── validators.dart             # Pure Dart form and business validators
├── database/
│   ├── platform/                       # Platform-specific database factory bootstrap
│   │   ├── database_factory_io.dart
│   │   ├── database_factory_web.dart
│   │   └── database_factory_provider.dart
│   └── sqlite_service.dart             # Database lifecycle, migrations v1->v5, indexing
├── features/
│   ├── academics/                      # Homework, Tests, Study Materials, Lesson Plans
│   ├── attendance/                     # Roll-call, Absence notification queue
│   ├── batches/                        # Batch scheduling & student count tracking
│   ├── dashboard/                      # Real-time metrics & action items
│   ├── fees/                           # Dues tracking, payments, PDF receipts, Razorpay
│   ├── notices/                        # Urgent announcements & broadcast feed
│   ├── reports/                        # PDF exports & academic summaries
│   ├── scheduling/                     # Timetable slots, holidays
│   ├── settings/                       # Themes, cloud sync triggers, institute profile
│   ├── staff/                          # Staff directory & quota management
│   └── students/                       # Student admissions, profile management, Excel import
├── models/                             # Immutable data models with fromMap/toMap serialization
├── providers/                          # Riverpod 2.x StateNotifierProviders
├── repositories/                       # Concrete repository implementations with ACID transactions
├── routes/
│   └── app_routes.dart                 # Centralized route strings & index bi-directional mapping
├── screens/                            # High-level entry views (Login, Splash, Pricing Tier Modal)
├── services/
│   ├── firebase_service.dart           # Firebase Auth, Firestore queries, and Cloud Messaging
│   └── pdf_service.dart                # In-memory branded PDF generation (Fee receipts, Roll lists)
├── state/
│   └── app_state.dart                  # Global ChangeNotifier session bridge
├── sync/
│   └── sync_manager.dart               # Bidirectional delta sync with conflict resolution
└── theme/
    └── app_theme.dart                  # Material 3 light theme & pure AMOLED black dark theme
```

---

## 3. Dependency Direction & Layer Boundaries

```
┌────────────────────────────────────────────────────────┐
│                   PRESENTATION LAYER                   │
│   (Screens, Sheets, ModernWidgets, AppShell, Router)   │
└───────────────────────────┬────────────────────────────┘
                            │ Watches & Calls
                            ▼
┌────────────────────────────────────────────────────────┐
│                   APPLICATION / STATE                  │
│       (Riverpod Providers, Notifiers, AppState)        │
└───────────────────────────┬────────────────────────────┘
                            │ Invocations & Subscriptions
                            ▼
┌────────────────────────────────────────────────────────┐
│                     DOMAIN LAYER                       │
│     (Immutable Models, Pure Validators, Entities)      │
└───────────────────────────▲────────────────────────────┘
                            │ Implements & Returns
┌───────────────────────────┴────────────────────────────┐
│                      DATA LAYER                        │
│   (Repositories, SQLiteService, SyncManager, Firebase) │
└────────────────────────────────────────────────────────┘
```

### Boundary Invariants:
1. **No Presentation Database Access:** Presentation widgets never directly construct or query `Database` or `FirebaseFirestore`. All database interactions flow through repository classes.
2. **ACID Transactions in Repositories:** Multi-table operations (e.g. admitting a student while incrementing batch enrollment) use `db.transaction((txn) async { ... })` inside repository methods.
3. **No Unencrypted Client Secrets:** Client bundles contain only public identifiers (Firebase client options and Razorpay test Key ID). Production payment signature validation and license activations must be validated by trusted server logic.

---

## 4. Routing and Authentication Architecture

The application uses **GoRouter (Navigator 2.0)** configured via `MaterialApp.router` in `lib/main.dart`:

- **Declarative Auth Guard (`_guardRedirect`):** Evaluates on every navigation event.
  - If unauthenticated, access to all protected feature routes (`/students`, `/fees`, `/academics`, `/reports`, etc.) is blocked, redirecting to `/login`.
  - If authenticated and navigating to `/login`, the application displays an **Active Account Card** showing current credentials with options to continue to dashboard or switch accounts.
- **URL Synchronization:** Navigation events from BottomNavigationBar, NavigationRail, and NavigationDrawer update the browser URL bar instantly using `_navigateToIndex()`.
- **Zero Transition Overhead:** Shell routes use `NoTransitionPage` to eliminate duplicate page pushes and prevent Hero tag collisions.

