import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/security/data_cipher.dart';
import '../database/sqlite_service.dart';
import '../state/app_state.dart';
import '../sync/sync_manager.dart';
import '../repositories/fee_repository.dart';

class FeeStructuresNotifier extends AsyncNotifier<List<FeeStructureModel>> {
  @override
  Future<List<FeeStructureModel>> build() async {
    final remoteSub = SyncManager()
        .onRemoteDataChanged
        .where((tables) => tables.contains('FeeStructures'))
        .listen((_) => ref.invalidateSelf());
    ref.onDispose(remoteSub.cancel);
    final dbService = SQLiteService();
    final data = await dbService.queryAll('FeeStructures');
    return data.map((e) => FeeStructureModel(
      id: e['id'] ?? '',
      batchId: e['batchId'] ?? '',
      batchName: e['batchName'] ?? '',
      amount: (e['amount'] ?? 0).toDouble(),
      frequency: e['frequency'] ?? 'monthly',
      dueDay: e['dueDay'] ?? 1,
      description: e['description'] ?? '',
      isActive: (e['isActive'] ?? 1) == 1,
    )).toList();
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(build);
  }

  Future<void> addFeeStructure(FeeStructureModel fs) async {
    final current = state.valueOrNull ?? [];
    state = AsyncValue.data([fs, ...current]);
    await SQLiteService().insert('FeeStructures', {
      'id': fs.id,
      'batchId': fs.batchId,
      'batchName': fs.batchName,
      'amount': fs.amount,
      'frequency': fs.frequency,
      'dueDay': fs.dueDay,
      'description': fs.description,
      'isActive': fs.isActive ? 1 : 0,
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> updateFeeStructure(FeeStructureModel fs) async {
    final current = state.valueOrNull ?? [];
    final index = current.indexWhere((f) => f.id == fs.id);
    if (index != -1) {
      current[index] = fs;
      state = AsyncValue.data(List.from(current));
    }
    await SQLiteService().update('FeeStructures', {
      'batchId': fs.batchId,
      'batchName': fs.batchName,
      'amount': fs.amount,
      'frequency': fs.frequency,
      'dueDay': fs.dueDay,
      'description': fs.description,
      'isActive': fs.isActive ? 1 : 0,
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    }, 'id', fs.id);
  }

  Future<void> deleteFeeStructure(String id) async {
    final current = state.valueOrNull ?? [];
    current.removeWhere((f) => f.id == id);
    state = AsyncValue.data(List.from(current));
    await SQLiteService().deleteWithSyncTombstone('FeeStructures', 'id', id);
  }
}

class FeePaymentsNotifier extends AsyncNotifier<List<FeePaymentModel>> {
  @override
  Future<List<FeePaymentModel>> build() async {
    final remoteSub = SyncManager()
        .onRemoteDataChanged
        .where((tables) => tables.contains('FeePayments'))
        .listen((_) => ref.invalidateSelf());
    ref.onDispose(remoteSub.cancel);
    final dbService = SQLiteService();
    final data = await dbService.queryAll('FeePayments');
    return data.map((e) => FeePaymentModel(
      id: e['id'] ?? '',
      studentId: e['studentId'] ?? '',
      studentName: e['studentName'] ?? '',
      batch: e['batch'] ?? '',
      amount: (e['amount'] ?? 0).toDouble(),
      paymentMethod: e['paymentMethod'] ?? 'Cash',
      receiptNo: e['receiptNo'] ?? '',
      paymentDate: e['paymentDate'] != null 
          ? DateTime.fromMillisecondsSinceEpoch(e['paymentDate'] as int)
          : DateTime.now(),
      notes: DataCipher.decrypt(e['notes'] as String?) ?? '',
      receiptUrl: e['receiptUrl'] ?? '',
      status: switch ((e['status'] as String? ?? 'pending').trim().toLowerCase()) {
        'success' => FeePaymentStatus.success,
        'completed' => FeePaymentStatus.completed,
        'failed' => FeePaymentStatus.failed,
        'refunded' => FeePaymentStatus.refunded,
        _ => FeePaymentStatus.pending,
      },
      gatewayTxnId: DataCipher.decrypt(e['gatewayTxnId'] as String?),
      razorpayOrderId: e['razorpayOrderId'],
      razorpayPaymentId: DataCipher.decrypt(e['razorpayPaymentId'] as String?),
    )).toList();
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(build);
  }

  Future<void> addFeePayment(FeePaymentModel payment) async {
    final current = state.valueOrNull ?? [];
    state = AsyncValue.data([payment, ...current]);
    await SQLiteService().insert('FeePayments', {
      'id': payment.id,
      'studentId': payment.studentId,
      'studentName': payment.studentName,
      'batch': payment.batch,
      'amount': payment.amount,
      'paymentMethod': payment.paymentMethod,
      'receiptNo': payment.receiptNo,
      'paymentDate': payment.paymentDate.millisecondsSinceEpoch,
      'notes': DataCipher.encryptFast(payment.notes),
      'receiptUrl': payment.receiptUrl,
      'status': payment.status.name,
      'gatewayTxnId': DataCipher.encryptFast(payment.gatewayTxnId ?? ''),
      'razorpayOrderId': payment.razorpayOrderId ?? '',
      'razorpayPaymentId': DataCipher.encryptFast(payment.razorpayPaymentId ?? ''),
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> recordPayment({
    required FeePaymentModel payment,
    required String instituteId,
  }) async {
    await FeeRepository().recordPaymentWithStudentBalanceUpdate(
      payment: payment,
      instituteId: instituteId,
    );
    final current = state.valueOrNull ?? [];
    state = AsyncValue.data([payment, ...current]);
  }

  Future<void> updateFeePayment(FeePaymentModel payment) async {
    final current = state.valueOrNull ?? [];
    final index = current.indexWhere((p) => p.id == payment.id);
    if (index != -1) {
      current[index] = payment;
      state = AsyncValue.data(List.from(current));
    }
    await SQLiteService().update('FeePayments', {
      'studentId': payment.studentId,
      'studentName': payment.studentName,
      'batch': payment.batch,
      'amount': payment.amount,
      'paymentMethod': payment.paymentMethod,
      'receiptNo': payment.receiptNo,
      'paymentDate': payment.paymentDate.millisecondsSinceEpoch,
      'notes': DataCipher.encryptFast(payment.notes),
      'receiptUrl': payment.receiptUrl,
      'status': payment.status.name,
      'gatewayTxnId': DataCipher.encryptFast(payment.gatewayTxnId ?? ''),
      'razorpayOrderId': payment.razorpayOrderId ?? '',
      'razorpayPaymentId': DataCipher.encryptFast(payment.razorpayPaymentId ?? ''),
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    }, 'id', payment.id);
  }

  Future<void> deleteFeePayment(String id) async {
    final current = state.valueOrNull ?? [];
    current.removeWhere((p) => p.id == id);
    state = AsyncValue.data(List.from(current));
    await SQLiteService().deleteWithSyncTombstone('FeePayments', 'id', id);
  }
}

final feeStructuresProvider = AsyncNotifierProvider<FeeStructuresNotifier, List<FeeStructureModel>>(() {
  return FeeStructuresNotifier();
});

final feeStructuresByBatchProvider = Provider.family<FeeStructureModel?, String>((ref, batchId) {
  return ref.watch(feeStructuresProvider.select((async) {
    final list = async.valueOrNull;
    if (list == null) return null;
    try {
      return list.firstWhere((fs) => fs.batchId == batchId && fs.isActive);
    } catch (_) {
      return null;
    }
  }));
});

final feePaymentsProvider = AsyncNotifierProvider<FeePaymentsNotifier, List<FeePaymentModel>>(() {
  return FeePaymentsNotifier();
});

final feePaymentsByStudentProvider = Provider.family<List<FeePaymentModel>, String>((ref, studentId) {
  return ref.watch(feePaymentsProvider.select((async) {
    final list = async.valueOrNull;
    if (list == null) return [];
    return list.where((p) => p.studentId == studentId).toList();
  }));
});

final totalFeeCollectedProvider = Provider<double>((ref) {
  return ref.watch(feePaymentsProvider.select((async) {
    final list = async.valueOrNull;
    if (list == null) return 0.0;
    return list.fold(0.0, (sum, p) => sum + p.amount);
  }));
});

final pendingFeePaymentsProvider = Provider<int>((ref) {
  return ref.watch(feePaymentsProvider.select((async) {
    return 0;
  }));
});