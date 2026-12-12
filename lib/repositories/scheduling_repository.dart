import 'dart:convert';
import '../database/sqlite_service.dart';
import '../models/holiday_model.dart';
import '../providers/scheduling_provider.dart' show TimetableSlotModel;
import '../core/security/app_logger.dart';
import '../core/scheduling/schedule_timing.dart';

/// Repository contract for timetable slots and institute holidays.
abstract class ISchedulingRepository {
  Future<List<TimetableSlotModel>> getTimetableSlots();
  Future<void> saveTimetableSlots(List<TimetableSlotModel> slots);
  Future<void> addTimetableSlot(TimetableSlotModel slot);
  Future<void> updateTimetableSlot(TimetableSlotModel slot);
  Future<void> deleteTimetableSlot(String slotId);

  Future<List<HolidayModel>> getHolidays();
  Future<void> saveHolidays(List<HolidayModel> holidays);
  Future<void> addHoliday(HolidayModel holiday);
  Future<void> deleteHoliday(String id);
}

/// Concrete SQLite persistence implementation for SchedulingRepository.
/// Stores timetable and holidays serialized in the `Settings` table.
class SchedulingRepository implements ISchedulingRepository {
  final SQLiteService _dbService;

  SchedulingRepository({SQLiteService? dbService}) : _dbService = dbService ?? SQLiteService();

  static const String _legacyTimetableKey = 'institute_timetable';
  static const String _legacyHolidaysKey = 'institute_holidays';

  String _scopedKey(String baseKey) {
    final instId = _dbService.activeInstituteId;
    if (instId != null && instId.isNotEmpty) {
      return '${baseKey}_$instId';
    }
    return baseKey;
  }

  Future<String?> _readScopedSetting(String baseKey) async {
    final key = _scopedKey(baseKey);
    final rows = await _dbService.queryAll('Settings', where: 'key = ?', whereArgs: [key]);
    if (rows.isNotEmpty && rows.first['value'] != null) {
      return rows.first['value'] as String;
    }
    final instId = _dbService.activeInstituteId;
    if (instId != null && instId.isNotEmpty) {
      final ownerKey = '${baseKey}_legacy_owner';
      final owner = await _dbService.getSetting(ownerKey);
      if (owner == null || owner.isEmpty || owner == instId) {
        final legacyRows = await _dbService.queryAll('Settings', where: 'key = ?', whereArgs: [baseKey]);
        if (legacyRows.isNotEmpty && legacyRows.first['value'] != null) {
          final legacyVal = legacyRows.first['value'] as String;
          await _dbService.setSetting(key, legacyVal);
          await _dbService.setSetting(ownerKey, instId);
          await _dbService.setSetting('${baseKey}_dirty_$instId', '1');
          await _dbService.setSetting(
            '${baseKey}_${instId}_lastModified',
            DateTime.now().millisecondsSinceEpoch.toString(),
          );
          return legacyVal;
        }
      }
    }
    return null;
  }

  Future<void> _writeScopedSetting(String baseKey, String serialized) async {
    final key = _scopedKey(baseKey);
    await _dbService.setSetting(key, serialized);
    final instId = _dbService.activeInstituteId;
    if (instId != null && instId.isNotEmpty) {
      await _dbService.setSetting('${baseKey}_legacy_owner', instId);
      await _dbService.setSetting('${baseKey}_dirty_$instId', '1');
      await _dbService.setSetting(
        '${baseKey}_${instId}_lastModified',
        DateTime.now().millisecondsSinceEpoch.toString(),
      );
    }
  }

  @override
  Future<List<TimetableSlotModel>> getTimetableSlots() async {
    try {
      final raw = await _readScopedSetting(_legacyTimetableKey);
      if (raw != null) {
        final decoded = jsonDecode(raw) as List;
        return decoded.map((e) => TimetableSlotModel.fromJson(e as Map<String, dynamic>)).toList();
      }
    } catch (e) {
      AppLogger.warning('Error reading timetable from SQLite: $e');
    }
    return [];
  }

  @override
  Future<void> saveTimetableSlots(List<TimetableSlotModel> slots) async {
    try {
      final encoded = jsonEncode(slots.map((s) => s.toJson()).toList());
      await _writeScopedSetting(_legacyTimetableKey, encoded);
    } catch (e) {
      AppLogger.warning('Error writing timetable to SQLite: $e');
      rethrow;
    }
  }

  @override
  Future<void> addTimetableSlot(TimetableSlotModel slot) async {
    final current = await getTimetableSlots();
    final updated = [...current, slot];
    await saveTimetableSlots(updated);
  }

  Future<int> syncSlotsForBatchTimeChange({
    required String batchId,
    required String newBatchTime,
    bool overwriteCustom = false,
  }) async {
    if (ScheduleTiming.parseBatchTimeRange(newBatchTime) == null) return 0;
    final current = await getTimetableSlots();
    final res = ScheduleTiming.synchronizeBatchSlots(
      allSlots: current,
      batchId: batchId,
      newBatchTime: newBatchTime,
      overwriteCustom: overwriteCustom,
    );
    if (res.updatedCount > 0) {
      await saveTimetableSlots(res.slots);
    }
    return res.updatedCount;
  }

  @override
  Future<void> updateTimetableSlot(TimetableSlotModel slot) async {
    final current = await getTimetableSlots();
    final index = current.indexWhere((s) => s.id == slot.id);
    if (index != -1) {
      final updated = List<TimetableSlotModel>.from(current);
      updated[index] = slot;
      await saveTimetableSlots(updated);
    }
  }

  @override
  Future<void> deleteTimetableSlot(String slotId) async {
    final current = await getTimetableSlots();
    final updated = current.where((s) => s.id != slotId).toList();
    await saveTimetableSlots(updated);
  }

  @override
  Future<List<HolidayModel>> getHolidays() async {
    try {
      final raw = await _readScopedSetting(_legacyHolidaysKey);
      if (raw != null) {
        final decoded = jsonDecode(raw) as List;
        return decoded.map((e) => HolidayModel(
          id: e['id'] ?? '',
          name: e['name'] ?? '',
          date: e['date'] ?? '',
          type: e['type'] ?? 'Festival',
          description: e['description'] ?? '',
          isRecurring: (e['isRecurring'] ?? false) as bool,
        )).toList();
      }
    } catch (e) {
      AppLogger.warning('Error reading holidays from SQLite: $e');
    }
    return [];
  }

  @override
  Future<void> saveHolidays(List<HolidayModel> holidays) async {
    try {
      final encoded = jsonEncode(holidays.map((h) => {
        'id': h.id,
        'name': h.name,
        'date': h.date,
        'type': h.type,
        'description': h.description,
        'isRecurring': h.isRecurring,
      }).toList());
      await _writeScopedSetting(_legacyHolidaysKey, encoded);
    } catch (e) {
      AppLogger.warning('Error writing holidays to SQLite: $e');
      rethrow;
    }
  }

  @override
  Future<void> addHoliday(HolidayModel holiday) async {
    final current = await getHolidays();
    final updated = [...current, holiday];
    await saveHolidays(updated);
  }

  @override
  Future<void> deleteHoliday(String id) async {
    final current = await getHolidays();
    final updated = current.where((h) => h.id != id).toList();
    await saveHolidays(updated);
  }
}
