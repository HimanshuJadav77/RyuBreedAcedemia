import 'dart:async';
import 'package:sqflite/sqflite.dart';
import '../database/sqlite_service.dart';
import '../state/app_state.dart';
import '../core/security/data_cipher.dart';

class FeeRepository {
  final SQLiteService dbService;
  static final Map<String, Completer<void>> _activePaymentLocks = {};

  void setInjectedSubscription(SubscriptionModel? sub) {
    // Kept for backward-compatible test injection.
  }

  FeeRepository({SQLiteService? dbService}) : dbService = dbService ?? SQLiteService();

  Future<List<FeePaymentModel>> getAllPayments() async {
    final rows = await dbService.queryAll('FeePayments');
    return rows.map((e) => _paymentFromMap(e)).toList();
  }

  Future<List<FeeStructureModel>> getAllStructures() async {
    final rows = await dbService.queryAll('FeeStructures');
    return rows.map((e) => _structureFromMap(e)).toList();
  }

  /// Records fee payment and atomically updates student fee due & fee paid in a single transaction.
  /// Protected by both an in-process key lock and database transaction with unique constraints
  /// to ensure absolute idempotency under concurrent invocations.
  /// Returns true if newly recorded, false if deduplicated.
  Future<bool> recordPaymentWithStudentBalanceUpdate({
    required FeePaymentModel payment,
    required String instituteId,
  }) async {
    final lockKey = '$instituteId:${payment.id}:${payment.receiptNo}';

    // Wait if an identical payment is already being processed concurrently
    while (_activePaymentLocks.containsKey(lockKey)) {
      try {
        await _activePaymentLocks[lockKey]!.future;
      } catch (_) {}
    }

    final completer = Completer<void>();
    _activePaymentLocks[lockKey] = completer;

    try {
      final db = await dbService.database;
      return await db.transaction<bool>((txn) async {
        final now = DateTime.now().millisecondsSinceEpoch;

        // 1. Transaction Idempotency Check:
        // If a payment with the same ID or receipt number already exists for this institute,
        // exit safely to prevent double-charging or deducting student dues twice.
        final existing = await txn.query(
          'FeePayments',
          columns: ['id'],
          where: 'id = ? OR (instituteId = ? AND receiptNo = ?)',
          whereArgs: [payment.id, instituteId, payment.receiptNo],
          limit: 1,
        );
        if (existing.isNotEmpty) {
          return false;
        }

        final roundedAmount = ((payment.amount * 100).round()) / 100.0;
        if (roundedAmount <= 0) {
          throw ArgumentError('Payment amount must be greater than zero.');
        }

        // Prevent overpayment against existing positive student due
        final stuRows = await txn.query(
          'Students',
          columns: ['feeDue'],
          where: 'id = ? AND instituteId = ?',
          whereArgs: [payment.studentId, instituteId],
          limit: 1,
        );
        if (stuRows.isNotEmpty) {
          final currentDue = (stuRows.first['feeDue'] as num?)?.toDouble() ?? 0.0;
          if (currentDue > 0 && roundedAmount > currentDue + 0.001) {
            throw ArgumentError(
              'Payment amount (₹${roundedAmount.toStringAsFixed(0)}) exceeds remaining due (₹${currentDue.toStringAsFixed(0)}).',
            );
          }
        }

        final amountPaise = (roundedAmount * 100).round();

        final payData = {
          'id': payment.id,
          'instituteId': instituteId,
          'studentId': payment.studentId,
          'studentName': payment.studentName,
          'batch': payment.batch,
          'amount': roundedAmount,
          'amountPaise': amountPaise,
          'paymentMethod': payment.paymentMethod,
          'receiptNo': payment.receiptNo,
          'paymentDate': payment.paymentDate.millisecondsSinceEpoch,
          'notes': DataCipher.encryptFast(payment.notes),
          'receiptUrl': payment.receiptUrl,
          'status': payment.status.name,
          'gatewayTxnId': DataCipher.encryptFast(payment.gatewayTxnId),
          'razorpayOrderId': payment.razorpayOrderId,
          'razorpayPaymentId': DataCipher.encryptFast(payment.razorpayPaymentId),
          'syncStatus': 0,
          'lastModified': now,
        };

        try {
          await txn.insert('FeePayments', payData, conflictAlgorithm: ConflictAlgorithm.abort);
        } on DatabaseException catch (e) {
          if (e.isUniqueConstraintError() || e.toString().contains('UNIQUE')) {
            return false;
          }
          rethrow;
        }

        // Atomically update student fee balances with explicit ROUND(..., 2) to eliminate float precision drift
        await txn.rawUpdate('''
          UPDATE Students 
          SET feeDue = ROUND(CASE WHEN (feeDue - ?) < 0 THEN 0.0 ELSE (feeDue - ?) END, 2),
              feePaid = ROUND(feePaid + ?, 2),
              feeDuePaise = CAST(ROUND(CASE WHEN (feeDue - ?) < 0 THEN 0.0 ELSE (feeDue - ?) END * 100) AS INTEGER),
              feePaidPaise = CAST(ROUND((feePaid + ?) * 100) AS INTEGER),
              syncStatus = 0,
              lastModified = ?
          WHERE id = ?
        ''', [
          roundedAmount, roundedAmount,
          roundedAmount,
          roundedAmount, roundedAmount,
          roundedAmount,
          now,
          payment.studentId,
        ]);

        return true;
      });
    } finally {
      _activePaymentLocks.remove(lockKey);
      if (!completer.isCompleted) {
        completer.complete();
      }
    }
  }

  Future<void> upsertBatchFeeStructure({
    required String instituteId,
    required String batchId,
    required String batchName,
    required double amount,
    String frequency = 'monthly',
    int dueDay = 1,
  }) async {
    if (amount < 0) {
      throw ArgumentError('Batch fee amount cannot be negative.');
    }
    final db = await dbService.database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final existing = await db.query(
      'FeeStructures',
      where: 'instituteId = ? AND batchId = ?',
      whereArgs: [instituteId, batchId],
      limit: 1,
    );
    final rounded = ((amount * 100).round()) / 100.0;
    final paise = (rounded * 100).round();
    final normFreq = frequency.trim().toLowerCase();

    if (existing.isNotEmpty) {
      await dbService.update(
        'FeeStructures',
        {
          'batchName': batchName,
          'amount': rounded,
          'amountPaise': paise,
          'frequency': normFreq,
          'dueDay': dueDay.clamp(1, 31),
          'isActive': rounded > 0 ? 1 : 0,
          'lastModified': now,
          'syncStatus': 0,
        },
        'id',
        existing.first['id'].toString(),
      );
    } else if (rounded > 0) {
      await dbService.insert('FeeStructures', {
        'id': 'FEE-$batchId',
        'instituteId': instituteId,
        'batchId': batchId,
        'batchName': batchName,
        'amount': rounded,
        'amountPaise': paise,
        'frequency': normFreq,
        'dueDay': dueDay.clamp(1, 31),
        'description': 'Batch fee for $batchName',
        'isActive': 1,
        'lastModified': now,
        'syncStatus': 0,
      });
    }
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
    final statusStr = (e['status'] as String? ?? 'pending').trim().toLowerCase();
    final statusEnum = switch (statusStr) {
      'success' => FeePaymentStatus.success,
      'completed' => FeePaymentStatus.completed,
      'failed' => FeePaymentStatus.failed,
      'refunded' => FeePaymentStatus.refunded,
      _ => FeePaymentStatus.pending,
    };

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
      notes: DataCipher.decrypt(e['notes'] as String?) ?? '',
      receiptUrl: e['receiptUrl'] as String? ?? '',
      status: statusEnum,
      gatewayTxnId: DataCipher.decrypt(e['gatewayTxnId'] as String?),
      razorpayOrderId: e['razorpayOrderId'] as String?,
      razorpayPaymentId: DataCipher.decrypt(e['razorpayPaymentId'] as String?),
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