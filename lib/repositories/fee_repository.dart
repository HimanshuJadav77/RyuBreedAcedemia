import '../database/sqlite_service.dart';
import '../state/app_state.dart';

class FeeRepository {
  final SQLiteService dbService = SQLiteService();

  Future<List<FeePaymentModel>> getAllPayments() async {
    final rows = await dbService.queryAll('FeePayments');
    return rows.map((e) => _paymentFromMap(e)).toList();
  }

  Future<List<FeeStructureModel>> getAllStructures() async {
    final rows = await dbService.queryAll('FeeStructures');
    return rows.map((e) => _structureFromMap(e)).toList();
  }

  /// Records fee payment and atomically updates student fee due & fee paid in a single transaction
  Future<void> recordPaymentWithStudentBalanceUpdate({
    required FeePaymentModel payment,
    required String instituteId,
  }) async {
    final db = await dbService.database;
    await db.transaction((txn) async {
      final now = DateTime.now().millisecondsSinceEpoch;

      final payData = {
        'id': payment.id,
        'instituteId': instituteId,
        'studentId': payment.studentId,
        'studentName': payment.studentName,
        'batch': payment.batch,
        'amount': payment.amount,
        'paymentMethod': payment.paymentMethod,
        'receiptNo': payment.receiptNo,
        'paymentDate': payment.paymentDate.millisecondsSinceEpoch,
        'notes': payment.notes,
        'receiptUrl': payment.receiptUrl,
        'status': payment.status.name,
        'gatewayTxnId': payment.gatewayTxnId,
        'razorpayOrderId': payment.razorpayOrderId,
        'razorpayPaymentId': payment.razorpayPaymentId,
        'syncStatus': 0,
        'lastModified': now,
      };

      await txn.insert('FeePayments', payData);

      // Atomically update student fee balances
      await txn.rawUpdate('''
        UPDATE Students 
        SET feeDue = CASE WHEN (feeDue - ?) < 0 THEN 0.0 ELSE (feeDue - ?) END,
            feePaid = feePaid + ?,
            syncStatus = 0,
            lastModified = ?
        WHERE id = ?
      ''', [payment.amount, payment.amount, payment.amount, now, payment.studentId]);
    });
  }

  Future<int> insertStructure(FeeStructureModel structure, String instituteId) async {
    return await dbService.insert('FeeStructures', {
      'id': structure.id,
      'instituteId': instituteId,
      'batchId': structure.batchId,
      'batchName': structure.batchName,
      'amount': structure.amount,
      'frequency': structure.frequency,
      'dueDay': structure.dueDay,
      'description': structure.description,
      'isActive': structure.isActive ? 1 : 0,
    });
  }

  Future<int> deleteStructure(String id, String instituteId) async {
    return await dbService.recordLocalDeletion('FeeStructures', 'id', id, instituteId);
  }

  FeePaymentModel _paymentFromMap(Map<String, dynamic> e) {
    final statusStr = e['status'] as String? ?? 'pending';
    final statusEnum = statusStr == 'success'
        ? FeePaymentStatus.success
        : (statusStr == 'failed' ? FeePaymentStatus.failed : FeePaymentStatus.pending);

    return FeePaymentModel(
      id: e['id'] as String? ?? '',
      studentId: e['studentId'] as String? ?? '',
      studentName: e['studentName'] as String? ?? '',
      batch: e['batch'] as String? ?? '',
      amount: (e['amount'] as num? ?? 0).toDouble(),
      paymentDate: e['paymentDate'] != null
          ? DateTime.fromMillisecondsSinceEpoch(e['paymentDate'] as int)
          : DateTime.now(),
      paymentMethod: e['paymentMethod'] as String? ?? 'Cash',
      receiptNo: e['receiptNo'] as String? ?? '',
      notes: e['notes'] as String? ?? '',
      receiptUrl: e['receiptUrl'] as String? ?? '',
      status: statusEnum,
      gatewayTxnId: e['gatewayTxnId'] as String?,
      razorpayOrderId: e['razorpayOrderId'] as String?,
      razorpayPaymentId: e['razorpayPaymentId'] as String?,
    );
  }

  FeeStructureModel _structureFromMap(Map<String, dynamic> e) {
    return FeeStructureModel(
      id: e['id'] as String? ?? '',
      batchId: e['batchId'] as String? ?? '',
      batchName: e['batchName'] as String? ?? '',
      amount: (e['amount'] as num? ?? 0).toDouble(),
      frequency: e['frequency'] as String? ?? 'Monthly',
      dueDay: (e['dueDay'] as num? ?? 1).toInt(),
      description: e['description'] as String? ?? '',
      isActive: (e['isActive'] as num? ?? 1) == 1,
    );
  }
}
