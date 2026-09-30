import 'dart:math';
import 'package:flutter/material.dart';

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

  // Active Role & Auth State
  UserRole _currentRole = UserRole.admin;
  UserRole get currentRole => _currentRole;
  bool _isLoggedIn = false;
  bool get isLoggedIn => _isLoggedIn;

  void setRole(UserRole role) {
    _currentRole = role;
    notifyListeners();
  }

  void login(UserRole role) {
    _currentRole = role;
    _isLoggedIn = true;
    notifyListeners();
  }

  void logout() {
    _isLoggedIn = false;
    notifyListeners();
  }

  // Plan Tier (Only ₹99 Starter & ₹199 Smart)
  PlanTier _activePlan = PlanTier.smart199;
  PlanTier get activePlan => _activePlan;

  void setPlan(PlanTier plan) {
    _activePlan = plan;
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

  // Mock Students
  final List<StudentModel> _students = [
    StudentModel(
      id: 'STU-101',
      name: 'Aarav Sharma',
      batch: 'NEET Physics Elite',
      rollNo: '24P-01',
      phone: '+91 98234-11223',
      parentName: 'Ramesh Sharma',
      parentPhone: '+91 98111-22334',
      attendancePct: 96.5,
      feeDue: 0,
      feePaid: 15000,
      avatarUrl: '👨🎓',
      recentRank: '#1 in Thermodyn.',
    ),
    StudentModel(
      id: 'STU-102',
      name: 'Diya Patel',
      batch: 'JEE Advanced Maths',
      rollNo: '24M-04',
      phone: '+91 97234-55667',
      parentName: 'Bhavesh Patel',
      parentPhone: '+91 97111-66778',
      attendancePct: 91.0,
      feeDue: 2500,
      feePaid: 12500,
      avatarUrl: '👩🎓',
      recentRank: '#3 in Calculus',
    ),
    StudentModel(
      id: 'STU-103',
      name: 'Rohan Verma',
      batch: 'Class 10 Foundation Alpha',
      rollNo: '24F-08',
      phone: '+91 96234-88990',
      parentName: 'Sanjay Verma',
      parentPhone: '+91 96111-99001',
      attendancePct: 82.5,
      feeDue: 5000,
      feePaid: 7000,
      avatarUrl: '👨🎓',
      recentRank: '#12 in Science',
    ),
    StudentModel(
      id: 'STU-104',
      name: 'Ananya Iyer',
      batch: 'NEET Physics Elite',
      rollNo: '24P-05',
      phone: '+91 95234-33445',
      parentName: 'K. Iyer',
      parentPhone: '+91 95111-44556',
      attendancePct: 98.0,
      feeDue: 0,
      feePaid: 15000,
      avatarUrl: '👩🎓',
      recentRank: '#2 in Optics',
    ),
    StudentModel(
      id: 'STU-105',
      name: 'Kabir Khan',
      batch: 'Biotech Crash Batch',
      rollNo: '24B-11',
      phone: '+91 94234-77889',
      parentName: 'Tariq Khan',
      parentPhone: '+91 94111-88990',
      attendancePct: 74.0,
      feeDue: 1800,
      feePaid: 6200,
      avatarUrl: '👨🎓',
      recentRank: '#7 in Genetics',
    ),
  ];

  List<StudentModel> get students => _students;

  // Mock Batches
  final List<BatchModel> _batches = [
    BatchModel(
      id: 'BATCH-01',
      name: 'NEET Physics Elite',
      subject: 'Physics',
      time: '08:00 AM - 10:00 AM',
      room: 'Hall A (Smart Lab)',
      capacity: 40,
      enrolled: 38,
      teacher: 'Dr. Vikram Rao',
      badgeColor: const Color(0xFF2563EB),
    ),
    BatchModel(
      id: 'BATCH-02',
      name: 'JEE Advanced Maths',
      subject: 'Mathematics',
      time: '10:30 AM - 12:30 PM',
      room: 'Room 204 (Audi)',
      capacity: 35,
      enrolled: 33,
      teacher: 'Prof. Ananya Sen',
      badgeColor: const Color(0xFF38BDF8),
    ),
    BatchModel(
      id: 'BATCH-03',
      name: 'Class 10 Foundation Alpha',
      subject: 'Science & Maths',
      time: '04:00 PM - 06:00 PM',
      room: 'Room 101',
      capacity: 50,
      enrolled: 47,
      teacher: 'Ritesh Deshmukh',
      badgeColor: const Color(0xFFA855F7),
    ),
    BatchModel(
      id: 'BATCH-04',
      name: 'Biotech Crash Batch',
      subject: 'Biology',
      time: '06:30 PM - 08:30 PM',
      room: 'Lab 3 (Bio-Tech)',
      capacity: 25,
      enrolled: 22,
      teacher: 'Dr. Neha Kapoor',
      badgeColor: const Color(0xFFF59E0B),
    ),
  ];

  List<BatchModel> get batches => _batches;

  // Mock Homeworks
  final List<HomeworkModel> _homeworks = [
    HomeworkModel(
      id: 'HW-201',
      title: 'Electromagnetic Waves Numerical Set 3',
      batch: 'NEET Physics Elite',
      subject: 'Physics',
      deadline: 'Tomorrow, 5:00 PM',
      submitted: 34,
      total: 38,
      attachments: ['EM_Waves_Assignment.pdf', 'Answer_Key_Preview.pdf'],
    ),
    HomeworkModel(
      id: 'HW-202',
      title: 'Definite Integrals & Area under Curves',
      batch: 'JEE Advanced Maths',
      subject: 'Mathematics',
      deadline: '28 Sep, 11:59 PM',
      submitted: 29,
      total: 33,
      attachments: ['Integral_Calculus_Practice.pdf'],
    ),
    HomeworkModel(
      id: 'HW-203',
      title: 'Chemical Reactions & Equations Balancing',
      batch: 'Class 10 Foundation Alpha',
      subject: 'Science',
      deadline: '30 Sep, 4:00 PM',
      submitted: 42,
      total: 47,
      attachments: ['NCERT_Exemplar_Ch1.pdf', 'Worksheet_Q1_20.pdf'],
    ),
  ];

  List<HomeworkModel> get homeworks => _homeworks;

  // Mock Tests
  final List<TestModel> _tests = [
    TestModel(
      id: 'TEST-501',
      title: 'Thermodynamics & Kinetic Theory Full Mock',
      subject: 'Physics',
      batch: 'NEET Physics Elite',
      date: '24 Sep 2026',
      totalMarks: 100,
      avgScore: 78.4,
      topPerformer: 'Aarav Sharma (98/100)',
      status: 'Evaluated',
    ),
    TestModel(
      id: 'TEST-502',
      title: 'Differential Equations Sprint Test',
      subject: 'Mathematics',
      batch: 'JEE Advanced Maths',
      date: 'Tomorrow, 10:00 AM',
      totalMarks: 60,
      avgScore: 0.0,
      topPerformer: 'Upcoming',
      status: 'Scheduled',
    ),
    TestModel(
      id: 'TEST-503',
      title: 'Genetics & Evolution Unit Assessment',
      subject: 'Biology',
      batch: 'Biotech Crash Batch',
      date: '21 Sep 2026',
      totalMarks: 80,
      avgScore: 66.8,
      topPerformer: 'Kabir Khan (76/80)',
      status: 'Evaluated',
    ),
  ];

  List<TestModel> get tests => _tests;

  // Mock Notices
  final List<NoticeModel> _notices = [
    NoticeModel(
      id: 'NOT-1',
      title: 'Parent-Teacher Meeting (PTM) this Saturday',
      message: 'Batch-wise schedule has been published. Please check your assigned time slot.',
      date: 'Today, 10:30 AM',
      target: 'All Batches',
      isUrgent: true,
    ),
    NoticeModel(
      id: 'NOT-2',
      title: 'Holiday on Gandhi Jayanti (Oct 2)',
      message: 'Institute will remain closed for all regular classes. Special mock test for JEE will run online.',
      date: 'Yesterday',
      target: 'All Students & Parents',
      isUrgent: false,
    ),
    NoticeModel(
      id: 'NOT-3',
      title: 'Pending Fee Reminder for Q3 Cycle',
      message: 'Kindly clear outstanding tuition fees before 5th of October to avoid late fine.',
      date: '3 days ago',
      target: 'Fee Defaulters',
      isUrgent: true,
    ),
  ];

  List<NoticeModel> get notices => _notices;

  // Interactive Actions
  void updateStudentAttendance(String studentId, String newStatus) {
    final idx = _students.indexWhere((s) => s.id == studentId);
    if (idx != -1) {
      _students[idx].attendanceToday = newStatus;
      notifyListeners();
    }
  }

  void recordFeePayment(String studentId, double amount) {
    final idx = _students.indexWhere((s) => s.id == studentId);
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
    }
  }

  // Teacher Toolkit State & Calculators
  // 1. Random Student Picker
  String _pickedStudent = 'Tap to Pick!';
  String get pickedStudent => _pickedStudent;

  void pickRandomStudent() {
    final rand = Random();
    final s = _students[rand.nextInt(_students.length)];
    _pickedStudent = '${s.name} (${s.batch})';
    notifyListeners();
  }

  // 2. Random Groups Generator
  List<List<String>> _generatedGroups = [];
  List<List<String>> get generatedGroups => _generatedGroups;

  void generateGroups(int numGroups) {
    final list = _students.map((e) => e.name).toList()..shuffle();
    final groups = List.generate(numGroups, (_) => <String>[]);
    for (int i = 0; i < list.length; i++) {
      groups[i % numGroups].add(list[i]);
    }
    _generatedGroups = groups;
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
