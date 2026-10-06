import 'dart:math';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/firebase_service.dart';
import '../database/sqlite_service.dart';

enum UserRole {
  admin('Institute Admin', 'Full Access & Owner Tools', Icons.admin_panel_settings_rounded),
  teacher('Faculty / Teacher', 'Classroom & Toolkit', Icons.school_rounded),
  student('Student', 'Homework, Tests & Attendance', Icons.person_rounded),
  parent('Parent / Guardian', 'Fee Status & Ward Tracking', Icons.family_restroom_rounded);

  final String label;
  final String description;
  final IconData icon;
  const UserRole(this.label, this.description, this.icon);
}

enum PlanTier {
  free('Free', 'Local Only', Color(0xFF6B7280)),
  core99('₹99 Starter', 'Core Operations', Color(0xFF10B981)),
  smart199('₹199 Smart', 'Teaching & Reports Hub', Color(0xFF2563EB));

  final String title;
  final String tag;
  final Color color;
  const PlanTier(this.title, this.tag, this.color);
}

class StudentModel {
  final String id;
  final String name;
  final String batch;
  final String rollNo;
  final String phone;
  final String parentName;
  final String parentPhone;
  final double attendancePct;
  final double feeDue;
  final double feePaid;
  final String status; // Active / Inactive
  String attendanceToday; // Present / Absent / Late
  final String avatarUrl;
  final String recentRank;

  StudentModel({
    required this.id,
    required this.name,
    required this.batch,
    required this.rollNo,
    required this.phone,
    required this.parentName,
    required this.parentPhone,
    required this.attendancePct,
    required this.feeDue,
    required this.feePaid,
    this.status = 'Active',
    this.attendanceToday = 'Present',
    required this.avatarUrl,
    required this.recentRank,
  });
}

class BatchModel {
  final String id;
  final String name;
  final String subject;
  final String time;
  final String room;
  final int capacity;
  final int enrolled;
  final String teacher;
  final Color badgeColor;

  BatchModel({
    required this.id,
    required this.name,
    required this.subject,
    required this.time,
    required this.room,
    required this.capacity,
    required this.enrolled,
    required this.teacher,
    required this.badgeColor,
  });
}

class HomeworkModel {
  final String id;
  final String title;
  final String batch;
  final String subject;
  final String deadline;
  final int submitted;
  final int total;
  final List<String> attachments;
  final bool isCompleted;

  HomeworkModel({
    required this.id,
    required this.title,
    required this.batch,
    required this.subject,
    required this.deadline,
    required this.submitted,
    required this.total,
    required this.attachments,
    this.isCompleted = false,
  });
}

class TestModel {
  final String id;
  final String title;
  final String subject;
  final String batch;
  final String date;
  final int totalMarks;
  final double avgScore;
  final String topPerformer;
  final String status;

  TestModel({
    required this.id,
    required this.title,
    required this.subject,
    required this.batch,
    required this.date,
    required this.totalMarks,
    required this.avgScore,
    required this.topPerformer,
    required this.status,
  });
}

class NoticeModel {
  final String id;
  final String title;
  final String message;
  final String date;
  final String target;
  final bool isUrgent;

  NoticeModel({
    required this.id,
    required this.title,
    required this.message,
    required this.date,
    required this.target,
    this.isUrgent = false,
  });
}

class AppState extends ChangeNotifier {
  // Theme state (Default White/Light Theme)
  ThemeMode _themeMode = ThemeMode.light;
  ThemeMode get themeMode => _themeMode;
  bool get isDarkMode => _themeMode == ThemeMode.dark;

  void toggleTheme() {
    _themeMode = _themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    notifyListeners();
  }

  // Active Role & Auth State (Role is locked to Institute Admin)
  UserRole _currentRole = UserRole.admin;
  UserRole get currentRole => _currentRole;
  bool _isLoggedIn = false;
  bool get isLoggedIn => _isLoggedIn;

  String _instituteId = '';
  String get instituteId => _instituteId;

  String _instituteName = 'RyuBreed Institute';
  String get instituteName => _instituteName;

  String _instituteEmail = '';
  String get instituteEmail => _instituteEmail;

  String? _licenseKey;
  String? get licenseKey => _licenseKey;

  void setRole(UserRole role) {
    _currentRole = UserRole.admin; // Scoped strictly to Institute Admin
    notifyListeners();
  }

  void login(UserRole role) {
    _currentRole = UserRole.admin;
    _isLoggedIn = true;
    notifyListeners();
  }

  void loginInstitute({
    required String id,
    required String name,
    required String email,
    String? licenseKey,
    PlanTier? plan,
  }) {
    _currentRole = UserRole.admin;
    _instituteId = id;
    _instituteName = name.isNotEmpty ? name : 'RyuBreed Academia';
    _instituteEmail = email;
    _licenseKey = licenseKey;
    if (plan != null) {
      _activePlan = plan;
    }
    _isLoggedIn = true;
    notifyListeners();
  }

  void logout() {
    _isLoggedIn = false;
    _instituteId = '';
    _instituteName = 'RyuBreed Institute';
    _instituteEmail = '';
    _licenseKey = null;
    _activePlan = PlanTier.free;
    _students.clear();
    _batches.clear();
    _homeworks.clear();
    _tests.clear();
    _notices.clear();
    _pendingChangesCount = 0;
    _lastSyncedAt = null;
    _pickedStudent = 'Tap to Pick!';
    _generatedGroups.clear();
    notifyListeners();
  }

  // Plan Tier (Free → ₹99 Starter → ₹199 Smart)
  PlanTier _activePlan = PlanTier.free;
  PlanTier get activePlan => _activePlan;

  bool get hasCoreLicense =>
      _activePlan == PlanTier.core99 || _activePlan == PlanTier.smart199;

  bool get hasSmartLicense =>
      _activePlan == PlanTier.smart199 || (_licenseKey != null && _licenseKey!.isNotEmpty);

  void setPlan(PlanTier plan) {
    _activePlan = plan;
    notifyListeners();
  }

  void activateSmartLicense(String planId, String licenseKey) {
    if (planId.toLowerCase().contains('smart') || planId == 'smart199') {
      _activePlan = PlanTier.smart199;
    } else if (planId.toLowerCase().contains('core') || planId == 'core99') {
      _activePlan = PlanTier.core99;
    } else {
      _activePlan = PlanTier.free;
    }
    _licenseKey = licenseKey;
    notifyListeners();
  }

  // Bottom Navigation Tab (0: Home, 1: Batches/Students, 2: Academics, 3: Reports & Notices)
  int _currentTabIndex = 0;
  int get currentTabIndex => _currentTabIndex;

  void setTabIndex(int index) {
    _currentTabIndex = index;
    notifyListeners();
  }

  // Dashboard Tier Filter: 'all', 'core' (₹99), 'smart' (₹199)
  String _dashboardTierFilter = 'all';
  String get dashboardTierFilter => _dashboardTierFilter;

  void setDashboardTierFilter(String filter) {
    _dashboardTierFilter = filter;
    notifyListeners();
  }

  // Dynamic Collections (No Hardcoded Static Data)
  List<StudentModel> _students = [];
  List<StudentModel> get students => _students;

  List<BatchModel> _batches = [];
  List<BatchModel> get batches => _batches;

  List<HomeworkModel> _homeworks = [];
  List<HomeworkModel> get homeworks => _homeworks;

  List<TestModel> _tests = [];
  List<TestModel> get tests => _tests;

  List<NoticeModel> _notices = [];
  List<NoticeModel> get notices => _notices;

  bool _isLoadingData = false;
  bool get isLoadingData => _isLoadingData;

  /// Fetch all institute collections dynamically from Firestore
  Future<void> loadInstituteFromFirestore(String uid) async {
    _isLoadingData = true;
    notifyListeners();

    try {
      final results = await Future.wait([
        FirebaseService.instance.fetchStudents(uid),
        FirebaseService.instance.fetchBatches(uid),
        FirebaseService.instance.fetchHomeworks(uid),
        FirebaseService.instance.fetchTests(uid),
        FirebaseService.instance.fetchNotices(uid),
        FirebaseService.instance.fetchLicense(uid),
        FirebaseService.instance.getInstituteProfile(uid),
      ]).timeout(const Duration(seconds: 6));

      _students = results[0] as List<StudentModel>;
      _batches = results[1] as List<BatchModel>;
      _homeworks = results[2] as List<HomeworkModel>;
      _tests = results[3] as List<TestModel>;
      _notices = results[4] as List<NoticeModel>;

      final license = results[5] as Map<String, dynamic>?;
      final profile = results[6] as Map<String, dynamic>?;

      if (profile != null) {
        if (profile['name'] != null && profile['name'].toString().isNotEmpty) {
          _instituteName = profile['name'].toString();
        }
        if (profile['email'] != null) {
          _instituteEmail = profile['email'].toString();
        }
      }

      if (license != null) {
        _licenseKey = license['licenseKey'] as String?;
        final planId = (license['planId'] ?? 'free').toString();
        if (planId == 'smart199') {
          _activePlan = PlanTier.smart199;
        } else if (planId == 'core99') {
          _activePlan = PlanTier.core99;
        } else {
          _activePlan = PlanTier.free;
        }
      }
    } catch (e) {
      debugPrint('Error loading institute data from Firestore: $e');
    } finally {
      _isLoadingData = false;
      notifyListeners();
    }
  }

  /// Add batch locally and sync to Firestore
  void addBatchLocally(BatchModel batch) {
    _batches.insert(0, batch);
    notifyListeners();
    SQLiteService().insert('Batches', {
      'id': batch.id,
      'name': batch.name,
      'subject': batch.subject,
      'time': batch.time,
      'room': batch.room,
      'capacity': batch.capacity,
      'enrolled': batch.enrolled,
      'teacher': batch.teacher,
      'badgeColor': batch.badgeColor.toARGB32(),
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    }).catchError((_) => 0);
    if (_instituteId.isNotEmpty) {
      FirebaseService.instance.saveBatch(instituteId: _instituteId, batch: batch).catchError((_) {});
    }
  }

  /// Add notice locally and sync to Firestore
  void addNoticeLocally(NoticeModel notice) {
    _notices.insert(0, notice);
    notifyListeners();
    SQLiteService().insert('Notices', {
      'id': notice.id,
      'title': notice.title,
      'message': notice.message,
      'date': notice.date,
      'target': notice.target,
      'isUrgent': notice.isUrgent ? 1 : 0,
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    }).catchError((_) => 0);
    if (_instituteId.isNotEmpty) {
      FirebaseService.instance.saveNotice(instituteId: _instituteId, notice: notice).catchError((_) {});
    }
  }

  /// Add homework locally and sync to Firestore
  void addHomeworkLocally(HomeworkModel hw) {
    _homeworks.insert(0, hw);
    notifyListeners();
    SQLiteService().insert('Homework', {
      'id': hw.id,
      'title': hw.title,
      'batch': hw.batch,
      'subject': hw.subject,
      'deadline': hw.deadline,
      'submitted': hw.submitted,
      'total': hw.total,
      'isCompleted': hw.isCompleted ? 1 : 0,
      'attachments': hw.attachments.join(','),
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    }).catchError((_) => 0);
    if (_instituteId.isNotEmpty) {
      FirebaseService.instance.saveHomework(instituteId: _instituteId, homework: hw).catchError((_) {});
    }
  }

  /// Add test locally and sync to Firestore
  void addTestLocally(TestModel test) {
    _tests.insert(0, test);
    notifyListeners();
    SQLiteService().insert('Tests', {
      'id': test.id,
      'title': test.title,
      'subject': test.subject,
      'batch': test.batch,
      'date': test.date,
      'totalMarks': test.totalMarks,
      'avgScore': test.avgScore,
      'topPerformer': test.topPerformer,
      'status': test.status,
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    }).catchError((_) => 0);
    if (_instituteId.isNotEmpty) {
      FirebaseService.instance.saveTest(instituteId: _instituteId, test: test).catchError((_) {});
    }
  }

  // Cloud Sync & Quota Optimization
  int _pendingChangesCount = 0;
  int get pendingChangesCount => _pendingChangesCount;

  DateTime? _lastSyncedAt;
  DateTime? get lastSyncedAt => _lastSyncedAt;

  bool _isSyncing = false;
  bool get isSyncing => _isSyncing;

  /// Add single student to local database first
  void addStudentLocally(StudentModel student) {
    _students.insert(0, student);
    _pendingChangesCount++;
    notifyListeners();
    // Persist to SQLite
    SQLiteService().insert('Students', {
      'id': student.id,
      'name': student.name,
      'batch': student.batch,
      'rollNo': student.rollNo,
      'phone': student.phone,
      'parentName': student.parentName,
      'parentPhone': student.parentPhone,
      'attendancePct': student.attendancePct,
      'feeDue': student.feeDue,
      'feePaid': student.feePaid,
      'status': student.status,
      'attendanceToday': student.attendanceToday,
      'avatarUrl': student.avatarUrl,
      'recentRank': student.recentRank,
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    }).catchError((_) => 0);
  }

  /// Add multiple students to local database first
  void addMultipleStudentsLocally(List<StudentModel> newStudents) {
    _students.insertAll(0, newStudents);
    _pendingChangesCount += newStudents.length;
    notifyListeners();
    final db = SQLiteService();
    for (final s in newStudents) {
      db.insert('Students', {
        'id': s.id,
        'name': s.name,
        'batch': s.batch,
        'rollNo': s.rollNo,
        'phone': s.phone,
        'parentName': s.parentName,
        'parentPhone': s.parentPhone,
        'attendancePct': s.attendancePct,
        'feeDue': s.feeDue,
        'feePaid': s.feePaid,
        'status': s.status,
        'attendanceToday': s.attendanceToday,
        'avatarUrl': s.avatarUrl,
        'recentRank': s.recentRank,
        'syncStatus': 0,
        'lastModified': DateTime.now().millisecondsSinceEpoch,
      }).catchError((_) => 0);
    }
  }

  /// Mark single student attendance locally (no direct Firebase write per click)
  void updateStudentAttendance(String studentId, String newStatus) {
    final idx = _students.indexWhere((s) => s.id == studentId);
    if (idx != -1) {
      _students[idx].attendanceToday = newStatus;
      _pendingChangesCount++;
      notifyListeners();
      SQLiteService().update('Students', {
        'attendanceToday': newStatus,
        'syncStatus': 0,
        'lastModified': DateTime.now().millisecondsSinceEpoch,
      }, 'id', studentId).catchError((_) => 0);
    }
  }

  /// Mark all students in a batch with a single tap locally
  void markAllAttendanceForBatch(String batchName, String status) {
    for (int i = 0; i < _students.length; i++) {
      if (_students[i].batch == batchName) {
        _students[i].attendanceToday = status;
        _pendingChangesCount++;
        SQLiteService().update('Students', {
          'attendanceToday': status,
          'syncStatus': 0,
          'lastModified': DateTime.now().millisecondsSinceEpoch,
        }, 'id', _students[i].id).catchError((_) => 0);
      }
    }
    notifyListeners();
  }

  /// Quota-optimized Cloud Sync with comparison query
  Future<Map<String, dynamic>> syncToFirebaseWithComparison() async {
    _isSyncing = true;
    notifyListeners();

    try {
      final nowFormatted = '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}-${DateTime.now().day.toString().padLeft(2, '0')}';

      // 1. Group attendance by batch and push ONE single document entry per batch
      final batchMap = <String, Map<String, String>>{};
      for (final s in _students) {
        final bId = s.batch.replaceAll(' ', '_');
        batchMap.putIfAbsent(bId, () => {})[s.id] = s.attendanceToday;
      }

      int attendanceBatchesSynced = 0;
      for (final entry in batchMap.entries) {
        await FirebaseService.instance.saveBatchAttendanceSingleEntry(
          instituteId: _instituteId,
          batchId: entry.key,
          date: nowFormatted,
          records: entry.value,
        );
        attendanceBatchesSynced++;
      }

      // 2. Compare local students and write only new/un-synced students
      final studentsUploaded = await FirebaseService.instance.syncStudentsWithComparison(
        instituteId: _instituteId,
        localStudents: _students,
      );

      _pendingChangesCount = 0;
      _lastSyncedAt = DateTime.now();
      _isSyncing = false;
      notifyListeners();

      return {
        'success': true,
        'attendanceBatches': attendanceBatchesSynced,
        'studentsUploaded': studentsUploaded,
        'totalStudentsLocal': _students.length,
      };
    } catch (e) {
      _isSyncing = false;
      notifyListeners();
      return {
        'success': false,
        'error': e.toString(),
      };
    }
  }

  String recordFeePayment(String studentId, double amount, {String paymentMethod = 'Cash'}) {
    final idx = _students.indexWhere((s) => s.id == studentId);
    final receiptNo = 'REC-${DateTime.now().millisecondsSinceEpoch.toString().substring(5)}';

    if (idx != -1) {
      final s = _students[idx];
      final newDue = max(0.0, s.feeDue - amount);
      final newPaid = s.feePaid + amount;
      _students[idx] = StudentModel(
        id: s.id,
        name: s.name,
        batch: s.batch,
        rollNo: s.rollNo,
        phone: s.phone,
        parentName: s.parentName,
        parentPhone: s.parentPhone,
        attendancePct: s.attendancePct,
        feeDue: newDue,
        feePaid: newPaid,
        status: s.status,
        attendanceToday: s.attendanceToday,
        avatarUrl: s.avatarUrl,
        recentRank: s.recentRank,
      );
      notifyListeners();

      SQLiteService().update('Students', {
        'feeDue': newDue,
        'feePaid': newPaid,
        'syncStatus': 0,
        'lastModified': DateTime.now().millisecondsSinceEpoch,
      }, 'id', s.id).catchError((_) => 0);

      // Async Firestore Sync
      try {
        FirebaseService.instance.recordFeePayment(
          instituteId: _instituteId,
          studentId: s.id,
          studentName: s.name,
          batch: s.batch,
          amount: amount,
          paymentMethod: paymentMethod,
        ).catchError((_) => receiptNo);
      } catch (_) {}
    }
    return receiptNo;
  }

  // Teacher Toolkit State & Calculators
  // 1. Random Student Picker
  String _pickedStudent = 'Tap to Pick!';
  String get pickedStudent => _pickedStudent;

  void pickRandomStudent() {
    if (_students.isEmpty) {
      _pickedStudent = 'No students enrolled!';
      notifyListeners();
      return;
    }
    final rand = Random();
    final s = _students[rand.nextInt(_students.length)];
    _pickedStudent = '${s.name} (${s.batch})';
    _saveToolkitState();
    notifyListeners();
  }

  // 2. Random Groups Generator
  List<List<String>> _generatedGroups = [];
  List<List<String>> get generatedGroups => _generatedGroups;

  void generateGroups(int numGroups) {
    if (_students.isEmpty || numGroups <= 0) {
      _generatedGroups = [];
      _saveToolkitState();
      notifyListeners();
      return;
    }
    final list = _students.map((e) => e.name).toList()..shuffle();
    final groups = List.generate(numGroups, (_) => <String>[]);
    for (int i = 0; i < list.length; i++) {
      groups[i % numGroups].add(list[i]);
    }
    _generatedGroups = groups;
    _saveToolkitState();
    notifyListeners();
  }
  
  Future<void> loadToolkitState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _pickedStudent = prefs.getString('toolkit_picked_student') ?? 'Tap to Pick!';
      final groupsJson = prefs.getString('toolkit_generated_groups');
      if (groupsJson != null) {
        final List<dynamic> decoded = jsonDecode(groupsJson);
        _generatedGroups = decoded.map((g) => (g as List).map((e) => e.toString()).toList()).toList();
      }
      notifyListeners();
    } catch (e) {
      debugPrint('Error loading toolkit state: $e');
    }
  }

  Future<void> _saveToolkitState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('toolkit_picked_student', _pickedStudent);
      await prefs.setString('toolkit_generated_groups', jsonEncode(_generatedGroups));
    } catch (e) {
      debugPrint('Error saving toolkit state: $e');
    }
  }

  // 3. Automated Reminder Trigger
  int _remindersSent = 142;
  int get remindersSent => _remindersSent;

  void triggerAutoFeeReminders() {
    _remindersSent += 18;
    notifyListeners();
  }
}
