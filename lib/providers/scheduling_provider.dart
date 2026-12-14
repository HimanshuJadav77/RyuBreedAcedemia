import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../repositories/scheduling_repository.dart';
import '../sync/sync_manager.dart';
import '../state/app_state.dart';

/// Clean model representing a lecture / period slot in the weekly timetable.
class TimetableSlotModel {
  final String id;
  final String batchId;
  final String batchName;
  final String dayOfWeek; // Monday, Tuesday, Wednesday, Thursday, Friday, Saturday, Sunday
  final String startTime; // e.g., '09:00 AM'
  final String endTime;   // e.g., '10:00 AM'
  final String subject;
  final String teacherName;
  final String? teacherId;
  final String room;

  const TimetableSlotModel({
    required this.id,
    required this.batchId,
    required this.batchName,
    required this.dayOfWeek,
    required this.startTime,
    required this.endTime,
    required this.subject,
    required this.teacherName,
    this.teacherId,
    required this.room,
  });

  TimetableSlotModel copyWith({
    String? id,
    String? batchId,
    String? batchName,
    String? dayOfWeek,
    String? startTime,
    String? endTime,
    String? subject,
    String? teacherName,
    String? teacherId,
    String? room,
  }) {
    return TimetableSlotModel(
      id: id ?? this.id,
      batchId: batchId ?? this.batchId,
      batchName: batchName ?? this.batchName,
      dayOfWeek: dayOfWeek ?? this.dayOfWeek,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      subject: subject ?? this.subject,
      teacherName: teacherName ?? this.teacherName,
      teacherId: teacherId ?? this.teacherId,
      room: room ?? this.room,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'batchId': batchId,
    'batchName': batchName,
    'dayOfWeek': dayOfWeek,
    'startTime': startTime,
    'endTime': endTime,
    'subject': subject,
    'teacherName': teacherName,
    if (teacherId != null) 'teacherId': teacherId,
    'room': room,
  };

  factory TimetableSlotModel.fromJson(Map<String, dynamic> map) => TimetableSlotModel(
    id: map['id'] ?? '',
    batchId: map['batchId'] ?? '',
    batchName: map['batchName'] ?? '',
    dayOfWeek: map['dayOfWeek'] ?? 'Monday',
    startTime: map['startTime'] ?? '',
    endTime: map['endTime'] ?? '',
    subject: map['subject'] ?? '',
    teacherName: map['teacherName'] ?? '',
    teacherId: map['teacherId'] as String?,
    room: map['room'] ?? '',
  );
}

/// Provider for SchedulingRepository.
final schedulingRepositoryProvider = Provider<ISchedulingRepository>((ref) {
  return SchedulingRepository();
});

/// Riverpod AsyncNotifier for Weekly Timetable Slots.
/// Uses [ISchedulingRepository] for persistence.
class TimetableNotifier extends AsyncNotifier<List<TimetableSlotModel>> {
  ISchedulingRepository get _repository => ref.read(schedulingRepositoryProvider);

  @override
  Future<List<TimetableSlotModel>> build() async {
    final remoteSub = SyncManager()
        .onRemoteDataChanged
        .where((tables) => tables.contains('Timetable'))
        .listen((_) => ref.invalidateSelf());
    ref.onDispose(remoteSub.cancel);
    return _repository.getTimetableSlots();
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(build);
  }

  Future<void> addSlot(TimetableSlotModel slot) async {
    final current = state.valueOrNull ?? [];
    final updated = [...current, slot];
    state = AsyncValue.data(updated);
    await _repository.saveTimetableSlots(updated);
  }

  Future<void> updateSlot(TimetableSlotModel slot) async {
    final current = state.valueOrNull ?? [];
    final index = current.indexWhere((s) => s.id == slot.id);
    if (index != -1) {
      final updated = List<TimetableSlotModel>.from(current);
      updated[index] = slot;
      state = AsyncValue.data(updated);
      await _repository.saveTimetableSlots(updated);
    }
  }

  Future<void> deleteSlot(String slotId) async {
    final current = state.valueOrNull ?? [];
    final updated = current.where((s) => s.id != slotId).toList();
    state = AsyncValue.data(updated);
    await _repository.saveTimetableSlots(updated);
  }
}

final timetableProvider = AsyncNotifierProvider<TimetableNotifier, List<TimetableSlotModel>>(() {
  return TimetableNotifier();
});

/// Riverpod AsyncNotifier for Institute Holidays.
/// Uses [ISchedulingRepository] for persistence.
class HolidaysNotifier extends AsyncNotifier<List<HolidayModel>> {
  ISchedulingRepository get _repository => ref.read(schedulingRepositoryProvider);

  @override
  Future<List<HolidayModel>> build() async {
    final remoteSub = SyncManager()
        .onRemoteDataChanged
        .where((tables) => tables.contains('Holidays'))
        .listen((_) => ref.invalidateSelf());
    ref.onDispose(remoteSub.cancel);
    return _repository.getHolidays();
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(build);
  }

  Future<void> addHoliday(HolidayModel holiday) async {
    final current = state.valueOrNull ?? [];
    final updated = [...current, holiday];
    state = AsyncValue.data(updated);
    await _repository.saveHolidays(updated);
  }

  Future<void> deleteHoliday(String id) async {
    final current = state.valueOrNull ?? [];
    final updated = current.where((h) => h.id != id).toList();
    state = AsyncValue.data(updated);
    await _repository.saveHolidays(updated);
  }
}

final holidaysProvider = AsyncNotifierProvider<HolidaysNotifier, List<HolidayModel>>(() {
  return HolidaysNotifier();
});
