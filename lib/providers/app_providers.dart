import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../database/sqlite_service.dart';
import '../state/app_state.dart'; // Reusing models from here for now

// A simple provider for the current active tab
final currentTabIndexProvider = StateProvider<int>((ref) => 0);

// A simple provider for theme mode
final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.light);

// A simple provider for active plan
final activePlanProvider = StateProvider<PlanTier>((ref) => PlanTier.free);

// A simple provider for dashboard filter
final dashboardTierFilterProvider = StateProvider<String>((ref) => 'all');

// Authentication and Institute details provider
class AuthState {
  final bool isLoggedIn;
  final String instituteId;
  final String instituteName;
  final String instituteEmail;
  final String? licenseKey;

  AuthState({
    this.isLoggedIn = false,
    this.instituteId = '',
    this.instituteName = 'RyuBreed Institute',
    this.instituteEmail = '',
    this.licenseKey,
  });

  AuthState copyWith({
    bool? isLoggedIn,
    String? instituteId,
    String? instituteName,
    String? instituteEmail,
    String? licenseKey,
  }) {
    return AuthState(
      isLoggedIn: isLoggedIn ?? this.isLoggedIn,
      instituteId: instituteId ?? this.instituteId,
      instituteName: instituteName ?? this.instituteName,
      instituteEmail: instituteEmail ?? this.instituteEmail,
      licenseKey: licenseKey ?? this.licenseKey,
    );
  }
}

class AuthNotifier extends StateNotifier<AuthState> {
  AuthNotifier() : super(AuthState());

  void loginInstitute({
    required String id,
    required String name,
    required String email,
    String? licenseKey,
  }) {
    state = state.copyWith(
      isLoggedIn: true,
      instituteId: id,
      instituteName: name.isNotEmpty ? name : 'RyuBreed Institute',
      instituteEmail: email,
      licenseKey: licenseKey,
    );
  }

  void logout() {
    state = AuthState();
  }
}

final authProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  return AuthNotifier();
});

// SQLite Data Providers
final studentsProvider = FutureProvider<List<StudentModel>>((ref) async {
  final dbService = SQLiteService();
  final data = await dbService.queryAll('Students');
  return data.map((e) => StudentModel(
    id: e['id'] ?? '',
    name: e['name'] ?? '',
    batch: e['batch'] ?? '',
    rollNo: e['rollNo'] ?? '',
    phone: e['phone'] ?? '',
    parentName: e['parentName'] ?? '',
    parentPhone: e['parentPhone'] ?? '',
    attendancePct: (e['attendancePct'] ?? 0).toDouble(),
    feeDue: (e['feeDue'] ?? 0).toDouble(),
    feePaid: (e['feePaid'] ?? 0).toDouble(),
    status: e['status'] ?? 'Active',
    attendanceToday: e['attendanceToday'] ?? 'Present',
    avatarUrl: e['avatarUrl'] ?? '👨‍🎓',
    recentRank: e['recentRank'] ?? '#-',
  )).toList();
});

final batchesProvider = FutureProvider<List<BatchModel>>((ref) async {
  final dbService = SQLiteService();
  final data = await dbService.queryAll('Batches');
  return data.map((e) => BatchModel(
    id: e['id'] ?? '',
    name: e['name'] ?? '',
    subject: e['subject'] ?? '',
    time: e['time'] ?? '',
    room: e['room'] ?? '',
    capacity: e['capacity'] ?? 0,
    enrolled: e['enrolled'] ?? 0,
    teacher: e['teacher'] ?? '',
    badgeColor: Color(e['badgeColor'] ?? 0xFF10B981),
  )).toList();
});

final homeworksProvider = FutureProvider<List<HomeworkModel>>((ref) async {
  final dbService = SQLiteService();
  final data = await dbService.queryAll('Homework');
  return data.map((e) => HomeworkModel(
    id: e['id'] ?? '',
    title: e['title'] ?? '',
    batch: e['batch'] ?? '',
    subject: e['subject'] ?? '',
    deadline: e['deadline'] ?? '',
    submitted: e['submitted'] ?? 0,
    total: e['total'] ?? 0,
    attachments: (e['attachments'] ?? '').split(','),
    isCompleted: (e['isCompleted'] ?? 0) == 1,
  )).toList();
});

final testsProvider = FutureProvider<List<TestModel>>((ref) async {
  final dbService = SQLiteService();
  final data = await dbService.queryAll('Tests');
  return data.map((e) => TestModel(
    id: e['id'] ?? '',
    title: e['title'] ?? '',
    subject: e['subject'] ?? '',
    batch: e['batch'] ?? '',
    date: e['date'] ?? '',
    totalMarks: e['totalMarks'] ?? 0,
    avgScore: (e['avgScore'] ?? 0).toDouble(),
    topPerformer: e['topPerformer'] ?? '',
    status: e['status'] ?? '',
  )).toList();
});

final noticesProvider = FutureProvider<List<NoticeModel>>((ref) async {
  final dbService = SQLiteService();
  final data = await dbService.queryAll('Notices');
  return data.map((e) => NoticeModel(
    id: e['id'] ?? '',
    title: e['title'] ?? '',
    message: e['message'] ?? '',
    date: e['date'] ?? '',
    target: e['target'] ?? '',
    isUrgent: (e['isUrgent'] ?? 0) == 1,
  )).toList();
});
