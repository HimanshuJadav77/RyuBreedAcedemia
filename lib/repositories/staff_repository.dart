import 'dart:convert';
import '../database/sqlite_service.dart';
import '../models/staff_model.dart';
import '../core/security/app_logger.dart';
import '../core/subscription/subscription_service.dart';
import '../core/subscription/subscription_model.dart';

/// Repository contract for managing institutional staff and faculty records.
abstract class IStaffRepository {
  Future<List<StaffModel>> getAllStaff();
  Future<void> saveStaffList(List<StaffModel> staffList);
  Future<void> addStaff(StaffModel staff);
  Future<void> updateStaff(StaffModel staff);
  Future<void> removeStaff(String staffId);
}

/// Concrete SQLite persistence implementation for StaffRepository.
/// Stores directory serialized in the `Settings` table (`key = 'staff_directory'`).
class StaffRepository implements IStaffRepository {
  final SQLiteService _dbService;

  // Optional injected subscription for testing; defaults to SubscriptionService.instance.current
  SubscriptionModel? _injectedSubscription;
  
  void setInjectedSubscription(SubscriptionModel? sub) {
    _injectedSubscription = sub;
  }
  
  SubscriptionModel get _subscription => _injectedSubscription ?? SubscriptionService.instance.current;

  StaffRepository({SQLiteService? dbService})
    : _dbService = dbService ?? SQLiteService();

  static const String _legacySettingKey = 'staff_directory';
  static const String _legacyOwnerKey = 'staff_directory_legacy_owner';

  String get _settingKey {
    final instId = _dbService.activeInstituteId;
    if (instId != null && instId.isNotEmpty) {
      return '${_legacySettingKey}_$instId';
    }
    return _legacySettingKey;
  }

  @override
  Future<List<StaffModel>> getAllStaff() async {
    try {
      final instId = _dbService.activeInstituteId;
      var rows = await _dbService.queryAll(
        'Settings',
        where: 'key = ?',
        whereArgs: [_settingKey],
      );
      if ((rows.isEmpty || rows.first['value'] == null) &&
          instId != null &&
          instId.isNotEmpty) {
        final owner = await _dbService.getSetting(_legacyOwnerKey);
        if (owner == null || owner.isEmpty || owner == instId) {
          final legacyRows = await _dbService.queryAll(
            'Settings',
            where: 'key = ?',
            whereArgs: [_legacySettingKey],
          );
          if (legacyRows.isNotEmpty && legacyRows.first['value'] != null) {
            final legacyVal = legacyRows.first['value'] as String;
            await _dbService.setSetting(_settingKey, legacyVal);
            await _dbService.setSetting(_legacyOwnerKey, instId);
            await _dbService.setSetting('${_legacySettingKey}_dirty_$instId', '1');
            await _dbService.setSetting(
              '${_legacySettingKey}_${instId}_lastModified',
              DateTime.now().millisecondsSinceEpoch.toString(),
            );
            rows = legacyRows;
          }
        }
      }
      if (rows.isNotEmpty && rows.first['value'] != null) {
        final decoded = jsonDecode(rows.first['value'] as String) as List;
        return decoded
            .map(
              (e) => StaffModel(
                id: e['id'] ?? '',
                name: e['name'] ?? '',
                email: e['email'] ?? '',
                phone: e['phone'] ?? '',
                role: e['role'] ?? 'teacher',
                batchIds: List<String>.from(e['batchIds'] ?? []),
                isActive: (e['isActive'] ?? true) as bool,
                createdAt: DateTime.fromMillisecondsSinceEpoch(
                  e['createdAt'] ?? 0,
                ),
                deviceId: e['deviceId'],
                lastLoginAt: e['lastLoginAt'] != null
                    ? DateTime.fromMillisecondsSinceEpoch(
                        e['lastLoginAt'] as int,
                      )
                    : null,
              ),
            )
            .toList();
      }
    } catch (e) {
      AppLogger.warning('Error reading staff directory from SQLite: $e');
    }
    return [];
  }

  @override
  Future<void> saveStaffList(List<StaffModel> staffList) async {
    try {
      final serialized = jsonEncode(
        staffList
            .map(
              (s) => {
                'id': s.id,
                'name': s.name,
                'email': s.email,
                'phone': s.phone,
                'role': s.role,
                'batchIds': s.batchIds,
                'isActive': s.isActive,
                'createdAt': s.createdAt.millisecondsSinceEpoch,
                'deviceId': s.deviceId,
                'lastLoginAt': s.lastLoginAt?.millisecondsSinceEpoch,
              },
            )
            .toList(),
      );

      await _dbService.setSetting(_settingKey, serialized);
      final instId = _dbService.activeInstituteId;
      if (instId != null && instId.isNotEmpty) {
        await _dbService.setSetting(_legacyOwnerKey, instId);
        await _dbService.setSetting('${_legacySettingKey}_dirty_$instId', '1');
        await _dbService.setSetting(
          '${_legacySettingKey}_${instId}_lastModified',
          DateTime.now().millisecondsSinceEpoch.toString(),
        );
      }
    } catch (e) {
      AppLogger.warning('Error writing staff directory to SQLite: $e');
      rethrow;
    }
  }

  @override
  Future<void> addStaff(StaffModel staff) async {
    final current = await getAllStaff();
    final sub = _subscription;
    if (sub.instituteId.isNotEmpty) {
      sub.assertCanAddStaff(current.length, addCount: 1);
    }
    final updated = [...current, staff];
    await saveStaffList(updated);
  }

  @override
  Future<void> updateStaff(StaffModel staff) async {
    final current = await getAllStaff();
    final index = current.indexWhere((s) => s.id == staff.id);
    if (index != -1) {
      final existing = current[index];
      // Quota check on inactive -> active reactivation
      if (!existing.isActive && staff.isActive) {
        final sub = _subscription;
        if (sub.instituteId.isNotEmpty) {
          final activeCount = current.where((s) => s.isActive).length;
          sub.assertCanAddStaff(activeCount, addCount: 1);
        }
      }
      final updated = List<StaffModel>.from(current);
      updated[index] = staff;
      await saveStaffList(updated);
    }
  }

  @override
  Future<void> removeStaff(String staffId) async {
    final current = await getAllStaff();
    final updated = current.where((s) => s.id != staffId).toList();
    await saveStaffList(updated);
  }
}