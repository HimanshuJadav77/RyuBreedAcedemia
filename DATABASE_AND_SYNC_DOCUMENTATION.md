# RyuBreed Academia — Database and Synchronization Documentation

**Document Version:** 1.0.0  
**Database Engine:** SQLite (v5 schema)  
**Cloud Synchronization:** Cloud Firestore (Institute-Scoped)  

---

## 1. Local Database Architecture (SQLite)

### 1.1 Multiplatform Engine Strategy
- **Android / iOS:** `sqflite` (Native C bindings)
- **Web:** `sqflite_common_ffi_web` (WASM in web worker, backed by IndexedDB)
- **Desktop (Windows/macOS/Linux):** `sqflite_common_ffi` (C dynamic library)

### 1.2 Database Schema (v5)

```sql
-- Core Settings Table
CREATE TABLE Settings (
  key TEXT PRIMARY KEY,
  value TEXT,
  lastUpdated INTEGER
);

-- Students Table
CREATE TABLE Students (
  id TEXT PRIMARY KEY,
  instituteId TEXT,
  studentId TEXT,
  name TEXT,
  batch TEXT,
  rollNo TEXT,
  phone TEXT,
  parentName TEXT,
  parentPhone TEXT,
  attendancePct REAL,
  feePaid REAL,
  feeDue REAL,
  enrollmentDate INTEGER,
  status TEXT DEFAULT 'active',
  syncStatus INTEGER DEFAULT 0,
  lastModified INTEGER
);

-- Batches Table
CREATE TABLE Batches (
  id TEXT PRIMARY KEY,
  instituteId TEXT,
  name TEXT,
  subject TEXT,
  teacher TEXT,
  time TEXT,
  room TEXT,
  capacity INTEGER,
  enrolled INTEGER DEFAULT 0,
  badgeColor INTEGER,
  syncStatus INTEGER DEFAULT 0,
  lastModified INTEGER
);

-- FeePayments Table
CREATE TABLE FeePayments (
  id TEXT PRIMARY KEY,
  instituteId TEXT,
  studentId TEXT,
  studentName TEXT,
  batch TEXT,
  amount REAL,
  paymentMethod TEXT,
  receiptNo TEXT,
  paymentDate INTEGER,
  notes TEXT,
  receiptUrl TEXT,
  status TEXT DEFAULT 'pending',
  gatewayTxnId TEXT,
  razorpayOrderId TEXT,
  razorpayPaymentId TEXT,
  syncStatus INTEGER DEFAULT 0,
  lastModified INTEGER
);

-- AttendanceRecords Table
CREATE TABLE AttendanceRecords (
  id TEXT PRIMARY KEY,
  instituteId TEXT,
  studentId TEXT,
  studentName TEXT,
  batch TEXT,
  date TEXT,
  status TEXT,
  markedBy TEXT,
  markedAt INTEGER,
  syncStatus INTEGER DEFAULT 0,
  lastModified INTEGER
);

-- Homework Table (with v5 attachments column)
CREATE TABLE Homework (
  id TEXT PRIMARY KEY,
  instituteId TEXT,
  title TEXT,
  batch TEXT,
  subject TEXT,
  dueDate INTEGER,
  description TEXT,
  attachments TEXT,
  createdAt INTEGER,
  syncStatus INTEGER DEFAULT 0,
  lastModified INTEGER
);

-- DeletedRecords (Tombstones for bidirectional sync)
CREATE TABLE DeletedRecords (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  tableName TEXT,
  recordId TEXT,
  instituteId TEXT,
  deletedAt INTEGER
);
```

### 1.3 Database Migration History
- **v1:** Initial schema (Students, Batches, Attendance, Fees, Homework, Notices, Tests, Timetable).
- **v2:** Added academic tables (HomeworkSubmissions, StudyMaterials, Chapters, LessonPlans).
- **v3:** Added online payment gateway fields to `FeePayments` (`status`, `gatewayTxnId`, `razorpayOrderId`, `razorpayPaymentId`).
- **v4:** Added `Notifications`, `SyncLogs`, and `DeletedRecords` tombstone table for robust offline sync.
- **v5:** Added `attachments` JSON column to `Homework` table.

---

## 2. Synchronization Engine (`SyncManager`)

### 2.1 Delta Synchronization Protocol
1. **Local Mutation:** Every INSERT/UPDATE locally sets:
   - `syncStatus = 0` (dirty / unsynced)
   - `lastModified = DateTime.now().millisecondsSinceEpoch`
2. **Push Phase:**
   - Queries `WHERE syncStatus = 0` across all syncable tables.
   - Pushes dirty rows to Firestore under `/institutes/{instituteId}/{collection}/{docId}`.
   - Upon successful cloud write, marks local row as `syncStatus = 1`.
3. **Pull Phase:**
   - Queries Firestore collection for documents modified after `lastSyncTime`.
   - Compares timestamps:
     - If local record has `syncStatus == 0` AND `local.lastModified > remote.lastModified`, the local edit is preserved.
     - Otherwise, the remote record updates SQLite and is marked `syncStatus = 1`.
4. **Tombstone Sync (Deletions):**
   - Deletions in SQLite are captured in `DeletedRecords`.
   - The sync manager pushes the deletion to Firestore, deletes the cloud document, and clears the local tombstone entry.

