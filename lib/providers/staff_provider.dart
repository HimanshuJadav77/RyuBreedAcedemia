import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/staff_model.dart';
import '../repositories/staff_repository.dart';
import '../sync/sync_manager.dart';

/// Provider for the StaffRepository.
final staffRepositoryProvider = Provider<IStaffRepository>((ref) {
  return StaffRepository();
});

/// Riverpod AsyncNotifier for Staff Directory.
/// Uses [IStaffRepository] for persistence.
class StaffNotifier extends AsyncNotifier<List<StaffModel>> {
  IStaffRepository get _repository => ref.read(staffRepositoryProvider);

  @override
  Future<List<StaffModel>> build() async {
    final remoteSub = SyncManager()
        .onRemoteDataChanged
        .where((tables) => tables.contains('Staff'))
        .listen((_) => ref.invalidateSelf());
    ref.onDispose(remoteSub.cancel);
    return _repository.getAllStaff();
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(build);
  }

  Future<void> addStaff(StaffModel staff) async {
    final current = state.valueOrNull ?? [];
    final updated = [...current, staff];
    state = AsyncValue.data(updated);
    await _repository.saveStaffList(updated);
  }

  Future<void> updateStaff(StaffModel staff) async {
    final current = state.valueOrNull ?? [];
    final index = current.indexWhere((s) => s.id == staff.id);
    if (index != -1) {
      final updated = List<StaffModel>.from(current);
      updated[index] = staff;
      state = AsyncValue.data(updated);
      await _repository.saveStaffList(updated);
    }
  }

  Future<void> removeStaff(String staffId) async {
    final current = state.valueOrNull ?? [];
    final updated = current.where((s) => s.id != staffId).toList();
    state = AsyncValue.data(updated);
    await _repository.saveStaffList(updated);
  }

  Future<void> toggleStaffStatus(String staffId) async {
    final current = state.valueOrNull ?? [];
    final index = current.indexWhere((s) => s.id == staffId);
    if (index != -1) {
      final updated = List<StaffModel>.from(current);
      updated[index] = updated[index].copyWith(isActive: !updated[index].isActive);
      state = AsyncValue.data(updated);
      await _repository.saveStaffList(updated);
    }
  }
}

final staffProvider = AsyncNotifierProvider<StaffNotifier, List<StaffModel>>(() {
  return StaffNotifier();
});
