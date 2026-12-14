import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../state/app_state.dart';
import 'students_provider.dart';
import 'batches_provider.dart';
import 'fee_structures_provider.dart';
import 'academics_provider.dart';
import 'staff_provider.dart';
import 'scheduling_provider.dart';
import 'attendance_provider.dart';
import 'notifications_provider.dart';

// Re-export all providers so existing imports work
export 'students_provider.dart' show 
  studentsProvider, studentsCountProvider, studentsByBatchProvider, 
  presentStudentsCountProvider, totalFeeDueProvider, totalFeePaidProvider;

export 'batches_provider.dart' show 
  batchesProvider, batchesCountProvider, totalCapacityProvider, totalEnrolledProvider;

export 'fee_structures_provider.dart' show 
  feeStructuresProvider, feeStructuresByBatchProvider;

export 'academics_provider.dart' show 
  homeworksProvider, testsProvider, noticesProvider, noticeRepositoryProvider,
  homeworkSubmissionsProvider, studyMaterialsProvider,
  chaptersProvider, lessonPlansProvider;

export 'notifications_provider.dart' show
  notificationsProvider;

export 'staff_provider.dart' show
  staffProvider, staffRepositoryProvider;

export 'scheduling_provider.dart' show
  timetableProvider, holidaysProvider, TimetableSlotModel, schedulingRepositoryProvider;

export 'attendance_provider.dart' show
  attendanceRecordsProvider, attendanceRecordsByStudentProvider, studentAttendanceProvider,
  attendanceRecordsByBatchProvider, attendanceRecordsByDateProvider,
  attendanceStatsProvider;

export 'fee_structures_provider.dart' show
  feePaymentsProvider, feePaymentsByStudentProvider,
  totalFeeCollectedProvider, pendingFeePaymentsProvider;

// A simple provider for the current active tab
final currentTabIndexProvider = StateProvider<int>((ref) => 0);

/// Invalidates all academic Riverpod providers so restored data appears immediately
void invalidateAllAcademicProviders(WidgetRef ref) {
  ref.invalidate(studentsProvider);
  ref.invalidate(batchesProvider);
  ref.invalidate(attendanceRecordsProvider);
  ref.invalidate(feeStructuresProvider);
  ref.invalidate(feePaymentsProvider);
  ref.invalidate(homeworksProvider);
  ref.invalidate(homeworkSubmissionsProvider);
  ref.invalidate(testsProvider);
  ref.invalidate(noticesProvider);
  ref.invalidate(staffProvider);
  ref.invalidate(timetableProvider);
  ref.invalidate(holidaysProvider);
  ref.invalidate(studyMaterialsProvider);
  ref.invalidate(chaptersProvider);
  ref.invalidate(lessonPlansProvider);
  ref.invalidate(notificationsProvider);
}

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