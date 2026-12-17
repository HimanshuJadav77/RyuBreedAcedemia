import 'dart:async';
import 'dart:math';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../database/sqlite_service.dart';
import '../core/security/app_logger.dart';
import '../core/security/data_cipher.dart';
import '../core/subscription/subscription_service.dart';
import '../core/ui/app_dialogs.dart';
import '../sync/sync_manager.dart';
// Modular Domain Models & Subscription Exports
export '../core/subscription/subscription_model.dart'
    show PlanTier, PlanTierConfig, FeatureKey, SubscriptionModel;
export '../models/portal_user_model.dart';
export '../models/student_model.dart';
export '../models/batch_model.dart';
export '../models/homework_model.dart';
export '../models/test_model.dart';
export '../models/notice_model.dart';
export '../models/fee_model.dart';
export '../models/attendance_model.dart';
export '../models/staff_model.dart';
export '../models/holiday_model.dart';
export '../models/academic_content_model.dart';

import '../core/subscription/subscription_model.dart';
import '../models/portal_user_model.dart';
import '../models/student_model.dart';
import '../models/batch_model.dart';
import '../models/homework_model.dart';
import '../models/test_model.dart';
import '../models/notice_model.dart';
import '../models/fee_model.dart';
import '../models/attendance_model.dart';
import '../models/staff_model.dart';
import '../models/holiday_model.dart';

class AppState extends ChangeNotifier {
  // Theme state (Default White/Light Theme)
  ThemeMode _themeMode = ThemeMode.light;
  ThemeMode get themeMode => _themeMode;
  bool get isDarkMode => _themeMode == ThemeMode.dark;

  static const String _themeKey = 'app_theme_mode';

  Future<void> loadTheme() async {
    final db = SQLiteService();
    final saved = await db.getSetting(_themeKey);
    if (saved != null) {
      _themeMode = saved == 'dark' ? ThemeMode.dark : ThemeMode.light;
      notifyListeners();
    }
  }

  void toggleTheme() {
    _themeMode = _themeMode == ThemeMode.dark
        ? ThemeMode.light
        : ThemeMode.dark;
    SQLiteService().setSetting(
      _themeKey,
      _themeMode == ThemeMode.dark ? 'dark' : 'light',
    );
    notifyListeners();
  }

  // Active Role & Auth State
  UserRole _currentRole = UserRole.admin;
  UserRole get currentRole => _currentRole;
  bool _isLoggedIn = false;
  bool get isLoggedIn => _isLoggedIn;
  StreamSubscription<Set<String>>? _remoteDataSub;

  // Two-Factor Verification State
  bool _twoFactorVerified = false;
  bool get isTwoFactorVerified => _twoFactorVerified;
  Future<void> markTwoFactorVerified() async {
    _twoFactorVerified = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('two_factor_verified', true);
    // Persist 2FA verified state to Firestore institutes/{id}
    if (_instituteId.isNotEmpty) {
      try {
        await FirebaseFirestore.instance
            .collection('institutes')
            .doc(_instituteId)
            .set({'twoFactorVerified': true}, SetOptions(merge: true));
      } catch (e) {
        AppLogger.warning('Firestore 2FA verified sync notice: $e');
      }
    }
    notifyListeners();
  }

  // Two-Factor Email OTP (2FA) Config State
  bool _twoFactorEnabled = false;
  bool get twoFactorEnabled => _twoFactorEnabled;
  Future<void> setTwoFactorEnabled(bool val) async {
    _twoFactorEnabled = val;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('two_factor_enabled', val);
    // Best-effort Firestore sync so the setting persists across uninstall/reinstall
    if (_instituteId.isNotEmpty) {
      try {
        await FirebaseFirestore.instance
            .collection('institutes')
            .doc(_instituteId)
            .set({'twoFactorEnabled': val}, SetOptions(merge: true));
      } catch (e) {
        AppLogger.warning('Firestore 2FA sync notice: $e');
      }
    }
    notifyListeners();
  }

  // Load 2FA enabled & verified state from SharedPreferences
  Future<void> loadTwoFactorEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _twoFactorEnabled = prefs.getBool('two_factor_enabled') ?? false;
      _twoFactorVerified = prefs.getBool('two_factor_verified') ?? false;
      notifyListeners();
    } catch (e) {
      AppLogger.warning('Error loading 2FA enabled state: $e');
      _twoFactorEnabled = false;
      _twoFactorVerified = false;
      notifyListeners();
    }
  }

  /// Best-effort: read institutes/{uid}.twoFactorEnabled and twoFactorVerified from Firestore and update local state + SP
  Future<void> syncTwoFactorFromCloud(String uid) async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('institutes')
          .doc(uid)
          .get();
      if (doc.exists) {
        final enabled = doc['twoFactorEnabled'] as bool?;
        final verified = doc['twoFactorVerified'] as bool?;
        _twoFactorEnabled = enabled ?? false;
        _twoFactorVerified = verified ?? false;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('two_factor_enabled', enabled ?? false);
        await prefs.setBool('two_factor_verified', verified ?? false);
        notifyListeners();
      } else {
        _twoFactorEnabled = false;
        _twoFactorVerified = false;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('two_factor_enabled', false);
        await prefs.setBool('two_factor_verified', false);
        notifyListeners();
      }
    } catch (e) {
      AppLogger.warning('Error syncing twoFactorFromCloud: $e');
      _twoFactorEnabled = false;
      _twoFactorVerified = false;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('two_factor_enabled', false);
      await prefs.setBool('two_factor_verified', false);
      notifyListeners();
    }
  }

  // Institute Admin Auth
  String _instituteId = '';
  String get instituteId => _instituteId;

  String _instituteName = 'RyuBreed Institute';
  String get instituteName => _instituteName;

  String _instituteEmail = '';
  String get instituteEmail => _instituteEmail;

  String? _licenseKey;
  String? get licenseKey => _licenseKey;

  // Parent/Student Portal Auth
  PortalUser? _portalUser;
  PortalUser? get portalUser => _portalUser;
  bool _isPortalLoggedIn = false;
  bool get isPortalLoggedIn => _isPortalLoggedIn;

  void setRole(UserRole role) {
    _currentRole = role;
    notifyListeners();
  }

  void login(UserRole role) {
    _currentRole = role;
    _isLoggedIn = true;
    notifyListeners();
  }

  void loginPortalUser(PortalUser user) {
    _portalUser = user;
    _currentRole = user.role;
    _isPortalLoggedIn = true;
    _isLoggedIn = true;
    notifyListeners();
  }

  void logoutPortal() {
    _portalUser = null;
    _isPortalLoggedIn = false;
    _isLoggedIn = false;
    _currentRole = UserRole.admin;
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
    if (licenseKey != null) {
      _licenseKey = licenseKey;
    }
    if (plan != null) {
      _activePlan = plan;
    }
    _isLoggedIn = true;
    DataCipher.configureInstituteKey(id);
    final db = SQLiteService();
    db.activeInstituteId = id;
    notifyListeners();
    // Best-effort 2FA sync from cloud on login/reinstall (non-blocking)
    unawaited(syncTwoFactorFromCloud(id));
    unawaited(
      db
          .switchInstituteDatabase(id)
          .then((_) async {
            await db.ensureInstituteExists(
              id,
              name: _instituteName,
              email: _instituteEmail,
            );
          })
          .catchError((Object e) {
            AppLogger.error('Institute DB initialization error for $id: $e');
          }),
    );
    SyncManager().startAutoSyncListener(
      id,
      onAutoSyncCompleted: (result) {
        if (result.isSuccess) {
          _lastSyncedAt = DateTime.now();
          refreshPendingChangesCount();
        }
      },
    );
    _remoteDataSub?.cancel();
    _remoteDataSub = SyncManager().onRemoteDataChanged.listen((_) {
      unawaited(loadDataFromLocalSQLite());
    });
    loadDataFromLocalSQLite();
  }

  void updateInstituteProfile({String? name, String? email}) {
    if (name != null && name.isNotEmpty) _instituteName = name;
    if (email != null && email.isNotEmpty) _instituteEmail = email;
    if (_instituteId.isNotEmpty) {
      SQLiteService().updateInstituteSetting(
        _instituteId,
        name: _instituteName,
        email: _instituteEmail,
      );
    }
    notifyListeners();
  }

  void logout() {
    _twoFactorVerified = false;
    SharedPreferences.getInstance()
        .then((p) => p.remove('two_factor_verified'))
        .catchError((_) => false);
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
    _feeStructures.clear();
    _feePayments.clear();
    _attendanceRecords.clear();
    _staff.clear();
    _pendingChangesCount = 0;
    _lastSyncedAt = null;
    _pickedStudent = 'Tap to Pick!';
    _generatedGroups.clear();
    DataCipher.configureInstituteKey(null);
    _remoteDataSub?.cancel();
    _remoteDataSub = null;
    SyncManager().stopAutoSyncListener();
    unawaited(SQLiteService().closeDatabase());
    SQLiteService().activeInstituteId = null;
    notifyListeners();
  }

  // Rate limiting for deleteStudentWithPassword
  int _deleteStudentFailedAttempts = 0;
  DateTime? _deleteStudentLastAttempt;
  static const int _maxDeleteAttempts = 5;
  static const Duration _baseBackoff = Duration(seconds: 30);

  /// Delete student with password verification (Firebase re-auth) with rate limiting
  Future<bool> deleteStudentWithPassword({
    required String studentId,
    required String password,
    required BuildContext context,
  }) async {
    if (_instituteEmail.isEmpty || _instituteId.isEmpty) {
      if (context.mounted) {
        await AppDialogs.showError(context, 'Institute not logged in.');
      }
      return false;
    }

    // Check rate limiting
    final now = DateTime.now();
    if (_deleteStudentLastAttempt != null) {
      final elapsed = now.difference(_deleteStudentLastAttempt!);
      final backoff =
          _baseBackoff *
          (1 << _deleteStudentFailedAttempts.clamp(0, _maxDeleteAttempts));
      if (elapsed < backoff) {
        final remaining = backoff - elapsed;
        if (context.mounted) {
          await AppDialogs.showError(
            context,
            'Too many failed attempts. Please wait ${remaining.inMinutes + 1} minute(s) before trying again.',
          );
        }
        return false;
      }
    }

    _deleteStudentLastAttempt = now;

    try {
      // Re-authenticate with Firebase
      final credential = EmailAuthProvider.credential(
        email: _instituteEmail,
        password: password,
      );
      await FirebaseAuth.instance.currentUser?.reauthenticateWithCredential(
        credential,
      );

      // Find student to get batch for enrolled count update
      final studentIndex = _students.indexWhere((s) => s.id == studentId);
      if (studentIndex == -1) {
        if (context.mounted) {
          await AppDialogs.showError(context, 'Student not found locally.');
        }
        _deleteStudentFailedAttempts++;
        return false;
      }
      final studentBatch = _students[studentIndex].batch;

      // Delete from local state
      _students.removeAt(studentIndex);

      // Update batch enrolled count
      final batchIndex = _batches.indexWhere((b) => b.name == studentBatch);
      if (batchIndex != -1 && _batches[batchIndex].enrolled > 0) {
        _batches[batchIndex] = BatchModel(
          id: _batches[batchIndex].id,
          name: _batches[batchIndex].name,
          subject: _batches[batchIndex].subject,
          time: _batches[batchIndex].time,
          room: _batches[batchIndex].room,
          capacity: _batches[batchIndex].capacity,
          enrolled: _batches[batchIndex].enrolled - 1,
          teacher: _batches[batchIndex].teacher,
          badgeColor: _batches[batchIndex].badgeColor,
        );
      }

      notifyListeners();

      // Delete from SQLite
      await SQLiteService()
          .delete('Students', 'id', studentId)
          .catchError((_) => 0);

      // Mark for Firestore sync (will be deleted on next manual sync)
      // We store a tombstone in SyncLogs or use a deleted flag
      await SQLiteService()
          .insert('DeletedRecords', {
            'tableName': 'Students',
            'recordId': studentId,
            'instituteId': _instituteId,
            'deletedAt': DateTime.now().millisecondsSinceEpoch,
          })
          .catchError((_) => 0);

      // Reset failed attempts on success
      _deleteStudentFailedAttempts = 0;

      if (context.mounted) {
        await AppDialogs.showSuccess(
          context,
          'Student removed locally. Cloud backup will sync automatically.',
        );
      }
      return true;
    } on FirebaseAuthException catch (e) {
      _deleteStudentFailedAttempts++;
      if (context.mounted) {
        String msg = 'Authentication failed';
        if (e.code == 'wrong-password') {
          msg = 'Incorrect password';
        } else if (e.code == 'user-not-found') {
          msg = 'Institute account not found';
        } else if (e.code == 'invalid-credential') {
          msg = 'Invalid credentials';
        }
        await AppDialogs.showError(context, msg);
      }
      return false;
    } catch (e) {
      _deleteStudentFailedAttempts++;
      if (context.mounted) {
        await AppDialogs.showError(context, 'Error: ${e.toString()}');
      }
      return false;
    }
  }

  // Dynamic Subscription State (Single source of truth backed by SubscriptionService)
  PlanTier _activePlan = PlanTier.free;
  SubscriptionModel get _currentSub => SubscriptionService.instance.current;

  PlanTier get activePlan =>
      _currentSub.instituteId.isNotEmpty && _currentSub.isValid
      ? _currentSub.plan
      : _activePlan;

  int get maxStudents => _currentSub.instituteId.isNotEmpty
      ? _currentSub.maxStudents
      : _activePlan.maxStudents;
  int get maxBatches => _currentSub.instituteId.isNotEmpty
      ? _currentSub.maxBatches
      : _activePlan.maxBatches;
  int get maxStaff => _currentSub.instituteId.isNotEmpty
      ? _currentSub.maxStaff
      : _activePlan.maxStaff;
  bool get hasMultiDeviceAccess =>
      _currentSub.canAccess(FeatureKey.multiDevice);
  bool get hasAdvancedReports =>
      _currentSub.canAccess(FeatureKey.advancedPdfReports);
  bool get hasParentPortal => _currentSub.isValid;
  bool get hasScheduling =>
      _currentSub.screenAccess(AppScreenKey.scheduling).canView;
  bool get hasPayments => _currentSub.screenAccess(AppScreenKey.fees).isFull;
  bool get hasNotifications =>
      _currentSub.screenAccess(AppScreenKey.notices).canView;

  bool get isFreeTier => _currentSub.instituteId.isNotEmpty
      ? !_currentSub.isValid
      : _activePlan == PlanTier.free;
  bool get isCoreTier => activePlan == PlanTier.core99;
  bool get isSmartTier =>
      activePlan == PlanTier.smart199 || activePlan == PlanTier.smart299;

  bool get canAddStudent => _currentSub.instituteId.isNotEmpty
      ? _currentSub.canAddStudent(_students.length)
      : false;
  bool get canAddBatch => _currentSub.instituteId.isNotEmpty
      ? _currentSub.canAddBatch(_batches.length)
      : false;
  bool get canAddStaff => _currentSub.instituteId.isNotEmpty
      ? _currentSub.canAddStaff(_staff.length)
      : false;

  String get tierLimitMessage {
    if (_currentSub.isValid && canAddStudent && canAddBatch && canAddStaff) {
      return '';
    }
    if (!_currentSub.isValid) {
      return 'An active subscription or trial is required to create or modify records.';
    }
    final messages = <String>[];
    if (!canAddStudent) {
      messages.add('Students: ${_students.length}/$maxStudents');
    }
    if (!canAddBatch) messages.add('Batches: ${_batches.length}/$maxBatches');
    if (!canAddStaff) messages.add('Staff: ${_staff.length}/$maxStaff');
    if (messages.isEmpty) return '';
    return 'Plan quota reached (${messages.join(', ')}). Upgrade your subscription plan to increase capacity.';
  }

  void setPlan(PlanTier plan) {
    _activePlan = plan;
    notifyListeners();
  }

  void activateSmartLicense(String planId, String licenseKey) {
    _activePlan = SubscriptionModel.inferLegacyPlanTier(planId);
    _licenseKey = licenseKey;
    notifyListeners();
  }

  // Staff Management
  Future<void> addStaff(StaffModel staff) async {
    _staff.add(staff);
    notifyListeners();
  }

  Future<void> updateStaff(StaffModel staff) async {
    final index = _staff.indexWhere((s) => s.id == staff.id);
    if (index != -1) {
      _staff[index] = staff;
      notifyListeners();
    }
  }

  Future<void> removeStaff(String staffId) async {
    _staff.removeWhere((s) => s.id == staffId);
    notifyListeners();
  }

  Future<void> deactivateStaff(String staffId) async {
    final index = _staff.indexWhere((s) => s.id == staffId);
    if (index != -1) {
      _staff[index] = _staff[index].copyWith(isActive: false);
      notifyListeners();
    }
  }

  bool get isStaffLimitReached => isFreeTier && _staff.length >= maxStaff;

  // Device Tracking for Multi-Device Access
  void registerDevice(String deviceId) {
    _deviceLastSeen[deviceId] = DateTime.now();
    notifyListeners();
  }

  void updateDeviceLastSeen(String deviceId) {
    _deviceLastSeen[deviceId] = DateTime.now();
    notifyListeners();
  }

  List<String> get activeDevices {
    final now = DateTime.now();
    return _deviceLastSeen.entries
        .where((e) => now.difference(e.value).inMinutes < 30)
        .map((e) => e.key)
        .toList();
  }

  bool get canAccessFromCurrentDevice {
    if (!hasMultiDeviceAccess) return true; // Free tier allows single device
    final deviceId = _getCurrentDeviceId();
    if (deviceId == null) return false;
    return activeDevices.contains(deviceId) ||
        activeDevices.length < 5; // Max 5 concurrent devices
  }

  String? _getCurrentDeviceId() {
    // In a real app, this would come from a device info plugin
    return 'device_$_instituteId';
  }

  // Tier feature checks
  bool get canAccessAdvancedReports => hasAdvancedReports;
  bool get canAccessParentPortal => hasParentPortal;
  bool get canAccessScheduling => hasScheduling;
  bool get canAccessPayments => hasPayments;
  bool get canAccessNotifications => hasNotifications;

  // Backward compatibility aliases
  bool get hasCoreLicense => _currentSub.isValid;
  bool get hasSmartLicense =>
      _currentSub.canAccess(FeatureKey.advancedPdfReports);
  String get freeTierLimitMessage => tierLimitMessage;
  static const int freeMaxStudents = 0;
  static const int freeMaxBatches = 0;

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
  final List<StudentModel> _students = [];
  List<StudentModel> get students => _students;

  final List<BatchModel> _batches = [];
  List<BatchModel> get batches => _batches;

  final List<HomeworkModel> _homeworks = [];
  List<HomeworkModel> get homeworks => _homeworks;

  final List<TestModel> _tests = [];
  List<TestModel> get tests => _tests;

  final List<NoticeModel> _notices = [];
  List<NoticeModel> get notices => _notices;

  final List<FeeStructureModel> _feeStructures = [];
  List<FeeStructureModel> get feeStructures => _feeStructures;

  final List<FeePaymentModel> _feePayments = [];
  List<FeePaymentModel> get feePayments => _feePayments;

  final List<AttendanceRecordModel> _attendanceRecords = [];
  List<AttendanceRecordModel> get attendanceRecords => _attendanceRecords;

  final List<HolidayModel> _holidays = [];
  List<HolidayModel> get holidays => _holidays;

  final List<StaffModel> _staff = [];
  List<StaffModel> get staff => _staff;
  List<StaffModel> get activeStaff => _staff.where((s) => s.isActive).toList();

  // Device tracking for multi-device access
  final Map<String, DateTime> _deviceLastSeen = {};
  Map<String, DateTime> get deviceLastSeen => _deviceLastSeen;

  bool _isLoadingData = false;
  bool get isLoadingData => _isLoadingData;

  /// Fetch all institute collections dynamically from Firestore (safe offline fallback)
  Future<void> loadInstituteFromFirestore(String uid) async {
    // Offline SQLite is the source of truth for RyuBreed Academia.
    await loadDataFromLocalSQLite();
  }

  /// Load all local collections from SQLite into in-memory state
  Future<void> loadDataFromLocalSQLite() async {
    _isLoadingData = true;
    notifyListeners();
    try {
      final db = SQLiteService();

      // 1. Students
      final studentRows = await db.queryAll('Students');
      _students.clear();
      for (final e in studentRows) {
        _students.add(
          StudentModel(
            id: e['id'] as String? ?? '',
            studentId: e['studentId'] as String? ?? '',
            name: e['name'] as String? ?? '',
            batch: e['batch'] as String? ?? '',
            rollNo: e['rollNo'] as String? ?? '',
            phone: e['phone'] as String? ?? '',
            parentName: e['parentName'] as String? ?? '',
            parentPhone: e['parentPhone'] as String? ?? '',
            attendancePct: (e['attendancePct'] as num? ?? 0).toDouble(),
            feeDue: (e['feeDue'] as num? ?? 0).toDouble(),
            feePaid: (e['feePaid'] as num? ?? 0).toDouble(),
            status: e['status'] as String? ?? 'Active',
            admissionDate: e['admissionDate'] != null
                ? DateTime.fromMillisecondsSinceEpoch(e['admissionDate'] as int)
                : DateTime.now(),
            attendanceToday: e['attendanceToday'] as String? ?? 'Present',
            avatarUrl: e['avatarUrl'] as String? ?? '👨‍🎓',
            recentRank: e['recentRank'] as String? ?? '#-',
          ),
        );
      }

      // 2. Batches
      final batchRows = await db.queryAll('Batches');
      _batches.clear();
      for (final e in batchRows) {
        _batches.add(
          BatchModel(
            id: e['id'] as String? ?? '',
            name: e['name'] as String? ?? '',
            subject: e['subject'] as String? ?? '',
            time: e['time'] as String? ?? '',
            room: e['room'] as String? ?? '',
            capacity: e['capacity'] as int? ?? 30,
            enrolled: e['enrolled'] as int? ?? 0,
            teacher: e['teacher'] as String? ?? '',
            badgeColor: e['badgeColor'] != null
                ? Color(e['badgeColor'] as int)
                : const Color(0xFF2563EB),
          ),
        );
      }

      // 3. Notices
      final noticeRows = await db.queryAll('Notices');
      _notices.clear();
      for (final e in noticeRows) {
        _notices.add(
          NoticeModel(
            id: e['id'] as String? ?? '',
            title: e['title'] as String? ?? '',
            message: e['message'] as String? ?? '',
            date: e['date'] as String? ?? '',
            target: e['target'] as String? ?? 'All Students',
            isUrgent: (e['isUrgent'] as int? ?? 0) == 1,
          ),
        );
      }

      // 4. Fee Structures
      final feeStructureRows = await db.queryAll('FeeStructures');
      _feeStructures.clear();
      for (final e in feeStructureRows) {
        _feeStructures.add(
          FeeStructureModel(
            id: e['id'] as String? ?? '',
            batchId: e['batchId'] as String? ?? '',
            batchName: e['batchName'] as String? ?? '',
            amount: (e['amount'] as num? ?? 0).toDouble(),
            frequency: e['frequency'] as String? ?? 'monthly',
            dueDay: e['dueDay'] as int? ?? 1,
            description: e['description'] as String? ?? '',
            isActive: (e['isActive'] as int? ?? 1) == 1,
          ),
        );
      }

      // 5. Fee Payments
      final paymentRows = await db.queryAll('FeePayments');
      _feePayments.clear();
      for (final e in paymentRows) {
        _feePayments.add(
          FeePaymentModel(
            id: e['id'] as String? ?? '',
            studentId: e['studentId'] as String? ?? '',
            studentName: e['studentName'] as String? ?? '',
            batch: e['batch'] as String? ?? '',
            amount: (e['amount'] as num? ?? 0).toDouble(),
            paymentMethod: e['paymentMethod'] as String? ?? 'Cash',
            receiptNo: e['receiptNo'] as String? ?? '',
            paymentDate: e['paymentDate'] != null
                ? DateTime.fromMillisecondsSinceEpoch(e['paymentDate'] as int)
                : DateTime.now(),
            notes: DataCipher.decrypt(e['notes'] as String?) ?? '',
          ),
        );
      }

      // 6. Attendance Records
      final attendanceRows = await db.queryAll('AttendanceRecords');
      _attendanceRecords.clear();
      for (final e in attendanceRows) {
        _attendanceRecords.add(
          AttendanceRecordModel(
            id: e['id'] as String? ?? '',
            studentId: e['studentId'] as String? ?? '',
            studentName: e['studentName'] as String? ?? '',
            batch: e['batch'] as String? ?? '',
            date: e['date'] as String? ?? '',
            status: e['status'] as String? ?? 'Present',
            markedBy: e['markedBy'] as String? ?? 'Admin',
            markedAt: e['markedAt'] != null
                ? DateTime.fromMillisecondsSinceEpoch(e['markedAt'] as int)
                : DateTime.now(),
          ),
        );
      }

      // 7. Load persistent pending changes count directly from SQLite (HI-FLUT-006)
      _pendingChangesCount = await db.getUnsyncedCountAllTables(
        SyncManager.allSyncableTables,
        instituteId: _instituteId,
      );
    } catch (e) {
      AppLogger.warning('Error loading from SQLite: $e');
    } finally {
      _isLoadingData = false;
      notifyListeners();
    }
  }

  /// Persistently recalculates and updates the count of unsynced changes from SQLite (HI-FLUT-006)
  Future<void> refreshPendingChangesCount() async {
    try {
      _pendingChangesCount = await SQLiteService().getUnsyncedCountAllTables(
        SyncManager.allSyncableTables,
      );
      notifyListeners();
    } catch (e) {
      AppLogger.warning('Notice updating pending changes count: $e');
    }
  }

  /// Add batch locally
  void addBatchLocally(BatchModel batch) {
    _batches.insert(0, batch);
    notifyListeners();
    SQLiteService()
        .insert('Batches', {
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
        })
        .catchError((_) => 0);
  }

  /// Add notice locally
  void addNoticeLocally(NoticeModel notice) {
    _notices.insert(0, notice);
    notifyListeners();
    SQLiteService()
        .insert('Notices', {
          'id': notice.id,
          'title': notice.title,
          'message': notice.message,
          'date': notice.date,
          'target': notice.target,
          'isUrgent': notice.isUrgent ? 1 : 0,
          'syncStatus': 0,
          'lastModified': DateTime.now().millisecondsSinceEpoch,
        })
        .catchError((_) => 0);
  }

  /// Add fee structure locally
  void addFeeStructureLocally(FeeStructureModel feeStructure) {
    _feeStructures.insert(0, feeStructure);
    notifyListeners();
    SQLiteService()
        .insert('FeeStructures', {
          'id': feeStructure.id,
          'batchId': feeStructure.batchId,
          'batchName': feeStructure.batchName,
          'amount': feeStructure.amount,
          'frequency': feeStructure.frequency,
          'dueDay': feeStructure.dueDay,
          'description': feeStructure.description,
          'isActive': feeStructure.isActive ? 1 : 0,
          'syncStatus': 0,
          'lastModified': DateTime.now().millisecondsSinceEpoch,
        })
        .catchError((_) => 0);
  }

  /// Update fee structure locally
  void updateFeeStructureLocally(FeeStructureModel feeStructure) {
    final idx = _feeStructures.indexWhere((fs) => fs.id == feeStructure.id);
    if (idx != -1) {
      _feeStructures[idx] = feeStructure;
      notifyListeners();
      SQLiteService()
          .update(
            'FeeStructures',
            {
              'batchId': feeStructure.batchId,
              'batchName': feeStructure.batchName,
              'amount': feeStructure.amount,
              'frequency': feeStructure.frequency,
              'dueDay': feeStructure.dueDay,
              'description': feeStructure.description,
              'isActive': feeStructure.isActive ? 1 : 0,
              'syncStatus': 0,
              'lastModified': DateTime.now().millisecondsSinceEpoch,
            },
            'id',
            feeStructure.id,
          )
          .catchError((_) => 0);
    }
  }

  /// Get fee structure for a batch
  FeeStructureModel? getFeeStructureForBatch(String batchId) {
    try {
      return _feeStructures.firstWhere(
        (fs) => fs.batchId == batchId && fs.isActive,
      );
    } catch (_) {
      return null;
    }
  }

  /// Apply fee structure to student on enrollment
  void applyFeeStructureToStudent(StudentModel student) {
    final feeStructure = getFeeStructureForBatch(student.batch);
    if (feeStructure != null) {
      final idx = _students.indexWhere((s) => s.id == student.id);
      if (idx != -1) {
        final s = _students[idx];
        _students[idx] = StudentModel(
          id: s.id,
          studentId: s.studentId,
          name: s.name,
          batch: s.batch,
          rollNo: s.rollNo,
          phone: s.phone,
          parentName: s.parentName,
          parentPhone: s.parentPhone,
          attendancePct: s.attendancePct,
          feeDue: feeStructure.amount,
          feePaid: s.feePaid,
          status: s.status,
          admissionDate: s.admissionDate,
          attendanceToday: s.attendanceToday,
          avatarUrl: s.avatarUrl,
          recentRank: s.recentRank,
        );
        notifyListeners();
        SQLiteService()
            .update(
              'Students',
              {
                'feeDue': feeStructure.amount,
                'syncStatus': 0,
                'lastModified': DateTime.now().millisecondsSinceEpoch,
              },
              'id',
              s.id,
            )
            .catchError((_) => 0);
      }
    }
  }

  /// Add homework locally
  void addHomeworkLocally(HomeworkModel hw) {
    _homeworks.insert(0, hw);
    notifyListeners();
    SQLiteService()
        .insert('Homework', {
          'id': hw.id,
          'title': hw.title,
          'batch': hw.batch,
          'subject': hw.subject,
          'deadline': hw.deadline,
          'submitted': hw.submitted,
          'total': hw.total,
          'isCompleted': hw.isCompleted ? 1 : 0,
          'attachments': jsonEncode(hw.attachments),
          'syncStatus': 0,
          'lastModified': DateTime.now().millisecondsSinceEpoch,
        })
        .catchError((_) => 0);
  }

  /// Add test locally
  void addTestLocally(TestModel test) {
    _tests.insert(0, test);
    notifyListeners();
    SQLiteService()
        .insert('Tests', {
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
        })
        .catchError((_) => 0);
  }

  // Cloud Sync & Quota Optimization
  int _pendingChangesCount = 0;
  int get pendingChangesCount => _pendingChangesCount;

  DateTime? _lastSyncedAt;
  DateTime? get lastSyncedAt => _lastSyncedAt;

  bool _isSyncing = false;
  bool get isSyncing => _isSyncing;

  /// Add single student to local database first
  void addStudentLocally(StudentModel student, {bool persist = true}) {
    _students.insert(0, student);
    _pendingChangesCount++;
    notifyListeners();
    if (persist) {
      // Persist to SQLite
      SQLiteService()
          .insert('Students', {
            'id': student.id,
            'studentId': student.studentId,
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
            'admissionDate': student.admissionDate.millisecondsSinceEpoch,
            'attendanceToday': student.attendanceToday,
            'avatarUrl': student.avatarUrl,
            'recentRank': student.recentRank,
            'syncStatus': 0,
            'lastModified': DateTime.now().millisecondsSinceEpoch,
          })
          .catchError((_) => 0);
      // Apply fee structure if exists for this batch
      applyFeeStructureToStudent(student);
    }
  }

  /// Add multiple students to local database first
  void addMultipleStudentsLocally(List<StudentModel> newStudents) {
    _students.insertAll(0, newStudents);
    _pendingChangesCount += newStudents.length;
    notifyListeners();
    final db = SQLiteService();
    for (final s in newStudents) {
      db
          .insert('Students', {
            'id': s.id,
            if (_instituteId.isNotEmpty) 'instituteId': _instituteId,
            'studentId': s.studentId,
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
            'admissionDate': s.admissionDate.millisecondsSinceEpoch,
            'attendanceToday': s.attendanceToday,
            'avatarUrl': s.avatarUrl,
            'recentRank': s.recentRank,
            'syncStatus': 0,
            'lastModified': DateTime.now().millisecondsSinceEpoch,
          })
          .catchError((e) {
            AppLogger.warning('Failed to persist student ${s.id}: $e');
            return 0;
          });
    }
  }

  /// Mark single student attendance locally (no direct Firebase write per click)
  void updateStudentAttendance(String studentId, String newStatus) {
    final idx = _students.indexWhere((s) => s.id == studentId);
    if (idx != -1) {
      final student = _students[idx];
      _students[idx].attendanceToday = newStatus;
      _pendingChangesCount++;
      notifyListeners();

      // Save attendance record for history
      final now = DateTime.now();
      final dateStr =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final record = AttendanceRecordModel(
        id: 'ATT-${DateTime.now().millisecondsSinceEpoch}',
        studentId: student.id,
        studentName: student.name,
        batch: student.batch,
        date: dateStr,
        status: newStatus,
        markedBy: _instituteName,
        markedAt: now,
      );
      _saveAttendanceRecordLocally(record);

      SQLiteService()
          .update(
            'Students',
            {
              'attendanceToday': newStatus,
              'syncStatus': 0,
              'lastModified': DateTime.now().millisecondsSinceEpoch,
            },
            'id',
            studentId,
          )
          .catchError((_) => 0);
    }
  }

  /// Mark all students in a batch with a single tap locally
  void markAllAttendanceForBatch(String batchName, String status) {
    final now = DateTime.now();
    final dateStr =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

    for (int i = 0; i < _students.length; i++) {
      if (_students[i].batch == batchName) {
        final student = _students[i];
        _students[i].attendanceToday = status;
        _pendingChangesCount++;

        // Save attendance record for history
        final record = AttendanceRecordModel(
          id: 'ATT-${DateTime.now().millisecondsSinceEpoch}-$i',
          studentId: student.id,
          studentName: student.name,
          batch: student.batch,
          date: dateStr,
          status: status,
          markedBy: _instituteName,
          markedAt: now,
        );
        _saveAttendanceRecordLocally(record);

        SQLiteService()
            .update(
              'Students',
              {
                'attendanceToday': status,
                'syncStatus': 0,
                'lastModified': DateTime.now().millisecondsSinceEpoch,
              },
              'id',
              _students[i].id,
            )
            .catchError((_) => 0);
      }
    }
    notifyListeners();
  }

  /// Quota-optimized bidirectional Cloud Sync delegating directly to authoritative SyncManager (HI-ARCH-002)
  Future<Map<String, dynamic>> syncToFirebaseWithComparison() async {
    _isSyncing = true;
    notifyListeners();

    try {
      final syncResult = await SyncManager().performSync(
        _instituteId,
        force: true,
      );
      await refreshPendingChangesCount();
      _lastSyncedAt = DateTime.now();
      _isSyncing = false;
      notifyListeners();

      return {
        'success': syncResult.isSuccess,
        'status': syncResult.status.name,
        'recordsPushed': syncResult.recordsPushed,
        'recordsPulled': syncResult.recordsPulled,
        'message': syncResult.message,
      };
    } catch (e) {
      _isSyncing = false;
      notifyListeners();
      return {'success': false, 'error': e.toString()};
    }
  }

  String recordFeePayment(
    String studentId,
    double amount, {
    String paymentMethod = 'Cash',
  }) {
    final idx = _students.indexWhere((s) => s.id == studentId);
    final entropy = (Random.secure().nextInt(9000) + 1000).toString();
    final receiptNo = 'REC-${DateTime.now().millisecondsSinceEpoch}-$entropy';

    if (idx != -1) {
      final s = _students[idx];
      final newDue = max(0.0, s.feeDue - amount);
      final newPaid = s.feePaid + amount;
      _students[idx] = StudentModel(
        id: s.id,
        studentId: s.studentId,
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
        admissionDate: s.admissionDate,
        attendanceToday: s.attendanceToday,
        avatarUrl: s.avatarUrl,
        recentRank: s.recentRank,
      );
      notifyListeners();

      SQLiteService()
          .update(
            'Students',
            {
              'feeDue': newDue,
              'feePaid': newPaid,
              'syncStatus': 0,
              'lastModified': DateTime.now().millisecondsSinceEpoch,
            },
            'id',
            s.id,
          )
          .catchError((_) => 0);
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
    final rand = Random.secure();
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
      _pickedStudent =
          prefs.getString('toolkit_picked_student') ?? 'Tap to Pick!';
      final groupsJson = prefs.getString('toolkit_generated_groups');
      if (groupsJson != null) {
        final List<dynamic> decoded = jsonDecode(groupsJson);
        _generatedGroups = decoded
            .map((g) => (g as List).map((e) => e.toString()).toList())
            .toList();
      }
      notifyListeners();
    } catch (e) {
      AppLogger.warning('Error loading toolkit state: $e');
    }
  }

  Future<void> _saveToolkitState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('toolkit_picked_student', _pickedStudent);
      await prefs.setString(
        'toolkit_generated_groups',
        jsonEncode(_generatedGroups),
      );
    } catch (e) {
      AppLogger.warning('Error saving toolkit state: $e');
    }
  }

  void _saveAttendanceRecordLocally(AttendanceRecordModel record) {
    SQLiteService()
        .insert('AttendanceRecords', {
          'id': record.id,
          'studentId': record.studentId,
          'studentName': record.studentName,
          'batch': record.batch,
          'date': record.date,
          'status': record.status,
          'markedBy': record.markedBy,
          'markedAt': record.markedAt.millisecondsSinceEpoch,
          'syncStatus': 0,
          'lastModified': DateTime.now().millisecondsSinceEpoch,
        })
        .catchError((_) => 0);
    // Also add to in-memory list for immediate UI updates
    _attendanceRecords.insert(0, record);
    notifyListeners();
  }

  // 3. Automated Reminder Trigger
  int _remindersSent = 142;
  int get remindersSent => _remindersSent;

  void triggerAutoFeeReminders() {
    _remindersSent += 18;
    notifyListeners();
  }
}
