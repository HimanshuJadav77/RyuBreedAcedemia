import '../database/sqlite_service.dart';
import '../state/app_state.dart';
import 'base_repository.dart';
import '../core/security/app_logger.dart';
import '../core/subscription/subscription_service.dart';
import '../core/validation/validators.dart';

class StudentRepository implements BaseRepository<StudentModel> {
  @override
  final SQLiteService dbService = SQLiteService();

  // Optional injected subscription for testing; defaults to SubscriptionService.instance.current
  SubscriptionModel? _injectedSubscription;
  
  void setInjectedSubscription(SubscriptionModel? sub) {
    _injectedSubscription = sub;
  }
  
  SubscriptionModel get _subscription => _injectedSubscription ?? SubscriptionService.instance.current;

  @override
  String get tableName => 'Students';

  @override
  String get primaryKey => 'id';

  @override
  Future<List<StudentModel>> getAll() async {
    final rows = await dbService.queryAll(tableName);
    return rows.map((e) => _fromMap(e)).toList();
  }

  @override
  Future<StudentModel?> getById(String id) async {
    final rows = await dbService.queryAll(tableName, where: '$primaryKey = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    return _fromMap(rows.first);
  }

  Future<void> _enforceStudentQuota({int addCount = 1}) async {
    final sub = _subscription;
    if (sub.instituteId.isEmpty) return;
    final existing = await dbService.queryAll(
      tableName,
      where: "LOWER(TRIM(status)) = 'active'",
    );
    sub.assertCanAddStudents(existing.length, addCount: addCount);
  }

  void _validateAndNormalizePhones(Map<String, dynamic> data) {
    if (data.containsKey('phone')) {
      final raw = data['phone']?.toString() ?? '';
      if (raw.trim().isEmpty) {
        data['phone'] = '';
      } else {
        final err = Validators.indianMobile(raw, isRequired: false, fieldName: 'student phone');
        if (err != null) throw ArgumentError(err);
        data['phone'] = Validators.normalizeIndianMobile(raw);
      }
    }
    if (data.containsKey('parentPhone')) {
      final raw = data['parentPhone']?.toString() ?? '';
      if (raw.trim().isEmpty) {
        data['parentPhone'] = '';
      } else {
        final err = Validators.indianMobile(raw, isRequired: false, fieldName: 'parent phone');
        if (err != null) throw ArgumentError(err);
        data['parentPhone'] = Validators.normalizeIndianMobile(raw);
      }
    }
  }

  Future<void> _resolveBatchIdInTxn(dynamic txn, Map<String, dynamic> data, String? scopeId) async {
    final hasBatchId = data['batchId'] != null && data['batchId'].toString().trim().isNotEmpty;
    final batchName = (data['batch'] ?? '').toString().trim();
    if (!hasBatchId && batchName.isNotEmpty && scopeId != null && scopeId.isNotEmpty) {
      final matches = await txn.query(
        'Batches',
        columns: ['id'],
        where: 'instituteId = ? AND LOWER(TRIM(name)) = ?',
        whereArgs: [scopeId, batchName.toLowerCase()],
        limit: 2,
      );
      if (matches.length == 1) {
        data['batchId'] = matches.first['id'];
      }
    }
  }

  Future<void> assertActiveRollUniqueInTxn(
    dynamic txn, {
    required String? instituteId,
    required String batch,
    required String rollNo,
    String? excludeStudentId,
  }) async {
    final normBatch = batch.trim().toLowerCase();
    final normRoll = rollNo.trim().toLowerCase();
    if (normBatch.isEmpty || normRoll.isEmpty) return;

    final hasInst = instituteId != null && instituteId.trim().isNotEmpty;
    final whereParts = <String>[
      if (hasInst) 'instituteId = ?',
      'LOWER(TRIM(batch)) = ?',
      'LOWER(TRIM(rollNo)) = ?',
      "LOWER(TRIM(status)) = 'active'",
      if (excludeStudentId != null && excludeStudentId.isNotEmpty) 'id != ?',
    ];
    final whereArgs = <Object?>[
      if (hasInst) instituteId.trim(),
      normBatch,
      normRoll,
      if (excludeStudentId != null && excludeStudentId.isNotEmpty) excludeStudentId,
    ];

    final existing = await txn.query(
      tableName,
      columns: ['id', 'studentId'],
      where: whereParts.join(' AND '),
      whereArgs: whereArgs,
      limit: 1,
    );
    if (existing.isNotEmpty) {
      throw StateError(
        'Roll number "$rollNo" is already assigned to an active student in batch "$batch".',
      );
    }
  }

  @override
  Future<int> insert(StudentModel student, {String? instituteId}) async {
    if (student.isActive) {
      await _enforceStudentQuota(addCount: 1);
    }
    final db = await dbService.database;
    final scopeId = (instituteId != null && instituteId.isNotEmpty)
        ? instituteId
        : dbService.activeInstituteId;
    if (scopeId != null && scopeId.isNotEmpty) {
      await dbService.ensureInstituteExists(scopeId);
    }
    return await db.transaction<int>((txn) async {
      if (student.isActive) {
        await assertActiveRollUniqueInTxn(
          txn,
          instituteId: scopeId,
          batch: student.batch,
          rollNo: student.rollNo,
        );
      }
      final data = SQLiteService.normalizeRowForTable(
        tableName,
        _toMap(student, instituteId: scopeId),
      );
      _validateAndNormalizePhones(data);
      await _resolveBatchIdInTxn(txn, data, scopeId);
      data['lastModified'] = DateTime.now().millisecondsSinceEpoch;
      data['syncStatus'] = 0;
      return await txn.insert(tableName, data);
    });
  }

  @override
  Future<int> update(StudentModel student, {String? instituteId}) async {
    final db = await dbService.database;
    final scopeId = (instituteId != null && instituteId.isNotEmpty)
        ? instituteId
        : dbService.activeInstituteId;
    return await db.transaction<int>((txn) async {
      if (student.isActive) {
        await assertActiveRollUniqueInTxn(
          txn,
          instituteId: scopeId,
          batch: student.batch,
          rollNo: student.rollNo,
          excludeStudentId: student.id,
        );
      }
      final data = SQLiteService.normalizeRowForTable(
        tableName,
        _toMap(student, instituteId: scopeId),
      );
      _validateAndNormalizePhones(data);
      await _resolveBatchIdInTxn(txn, data, scopeId);
      data['lastModified'] = DateTime.now().millisecondsSinceEpoch;
      data['syncStatus'] = 0;
      return await txn.update(
        tableName,
        data,
        where: '$primaryKey = ?',
        whereArgs: [student.id],
      );
    });
  }

  /// Marks an existing student as left/inactive while preserving their studentId,
  /// rollNo, payments, attendance, and all historical records permanently.
  Future<StudentModel?> markStudentLeft(
    String id, {
    String? instituteId,
    DateTime? leftOn,
    String leftStatus = 'Inactive',
  }) async {
    final db = await dbService.database;
    final scopeId = (instituteId != null && instituteId.isNotEmpty)
        ? instituteId
        : dbService.activeInstituteId;
    final leaveDate = leftOn ?? DateTime.now();
    final leaveMs = leaveDate.millisecondsSinceEpoch;
    final now = DateTime.now().millisecondsSinceEpoch;

    return await db.transaction<StudentModel?>((txn) async {
      final rows = await txn.query(
        tableName,
        where: scopeId != null && scopeId.isNotEmpty
            ? '$primaryKey = ? AND instituteId = ?'
            : '$primaryKey = ?',
        whereArgs: scopeId != null && scopeId.isNotEmpty ? [id, scopeId] : [id],
        limit: 1,
      );
      if (rows.isEmpty) return null;

      final existing = _fromMap(rows.first);
      final normalizedLeaveStatus = const {'inactive', 'graduated', 'transferred'}
              .contains(leftStatus.trim().toLowerCase())
          ? leftStatus.trim()
          : 'Inactive';

      await txn.update(
        tableName,
        {
          'status': normalizedLeaveStatus.toLowerCase(),
          'leftOn': leaveMs,
          'syncStatus': 0,
          'lastModified': now,
        },
        where: '$primaryKey = ?',
        whereArgs: [id],
      );

      if (existing.isActive && existing.batch.trim().isNotEmpty) {
        if (existing.batchId != null && existing.batchId!.isNotEmpty) {
          await txn.rawUpdate(
            'UPDATE Batches SET enrolled = CASE WHEN enrolled > 0 THEN enrolled - 1 ELSE 0 END, syncStatus = 0, lastModified = ? WHERE id = ?',
            [now, existing.batchId],
          );
        } else if (scopeId != null && scopeId.isNotEmpty) {
          await txn.rawUpdate(
            'UPDATE Batches SET enrolled = CASE WHEN enrolled > 0 THEN enrolled - 1 ELSE 0 END, syncStatus = 0, lastModified = ? WHERE LOWER(TRIM(name)) = ? AND instituteId = ?',
            [now, existing.batch.trim().toLowerCase(), scopeId],
          );
        }
      }

      return existing.copyWith(
        status: normalizedLeaveStatus,
        leftOn: leaveDate,
      );
    });
  }

  @override
  Future<int> delete(String id, {String? instituteId}) async {
    return await dbService.deleteWithSyncTombstone(
      tableName,
      primaryKey,
      id,
      instituteId: instituteId,
    );
  }

  /// Atomic student admission: inserts student and increments batch enrollment in a single SQLite transaction
  /// Atomic student admission: inserts student and increments batch enrollment in single transaction
  Future<void> admitStudentWithBatchUpdate(
    StudentModel student,
    String? batchId, {
    String? instituteId,
  }) async {
    await _enforceStudentQuota(addCount: 1);
    final db = await dbService.database;
    final scopeId = (instituteId != null && instituteId.isNotEmpty)
        ? instituteId
        : dbService.activeInstituteId;
    await db.transaction((txn) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (student.isActive) {
        await assertActiveRollUniqueInTxn(
          txn,
          instituteId: scopeId,
          batch: student.batch,
          rollNo: student.rollNo,
        );
      }
      final data = SQLiteService.normalizeRowForTable(
        tableName,
        _toMap(student, instituteId: scopeId),
      );
      _validateAndNormalizePhones(data);
      if (batchId != null && batchId.isNotEmpty) {
        data['batchId'] = batchId;
      } else {
        await _resolveBatchIdInTxn(txn, data, scopeId);
      }
      data['lastModified'] = now;
      data['syncStatus'] = 0;

      // Apply batch fee structure automatically if student has no explicit initial due/paid
      if ((student.feeDue == 0 && student.feePaid == 0) &&
          student.batch.trim().isNotEmpty &&
          scopeId != null &&
          scopeId.isNotEmpty) {
        final feeRows = await txn.query(
          'FeeStructures',
          columns: ['amount'],
          where: 'instituteId = ? AND LOWER(batchName) = ? AND isActive = 1',
          whereArgs: [scopeId, student.batch.trim().toLowerCase()],
          limit: 1,
        );
        if (feeRows.isNotEmpty) {
          final batchFee = (feeRows.first['amount'] as num?)?.toDouble() ?? 0.0;
          if (batchFee > 0) {
            data['feeDue'] = batchFee;
            data['feeDuePaise'] = (batchFee * 100).round();
          }
        }
      }

      await txn.insert(tableName, data);

      if (batchId != null &&
          batchId.isNotEmpty &&
          student.status.trim().toLowerCase() == 'active') {
        if (scopeId != null && scopeId.isNotEmpty) {
          await txn.rawUpdate(
            'UPDATE Batches SET enrolled = enrolled + 1, syncStatus = 0, lastModified = ? WHERE id = ? AND instituteId = ?',
            [now, batchId, scopeId],
          );
        } else {
          await txn.rawUpdate(
            'UPDATE Batches SET enrolled = enrolled + 1, syncStatus = 0, lastModified = ? WHERE id = ?',
            [now, batchId],
          );
        }
      }
    });
  }

  /// Atomic multi-student admission: inserts all students and updates batch enrollment counts
  /// within a single SQLite transaction to ensure ACID safety.
  Future<void> admitMultipleStudents(
    List<StudentModel> students, {
    String? instituteId,
  }) async {
    if (students.isEmpty) return;
    await _enforceStudentQuota(addCount: students.length);
    final db = await dbService.database;
    final scopeId = (instituteId != null && instituteId.isNotEmpty)
        ? instituteId
        : dbService.activeInstituteId;
    await db.transaction((txn) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final batchCounts = <String, int>{};

      for (final student in students) {
        if (student.isActive) {
          await assertActiveRollUniqueInTxn(
            txn,
            instituteId: scopeId,
            batch: student.batch,
            rollNo: student.rollNo,
          );
        }
        final data = SQLiteService.normalizeRowForTable(
          tableName,
          _toMap(student, instituteId: scopeId),
        );
        _validateAndNormalizePhones(data);
        await _resolveBatchIdInTxn(txn, data, scopeId);
        data['lastModified'] = now;
        data['syncStatus'] = 0;
        await txn.insert(tableName, data);

        if (student.status.trim().toLowerCase() == 'active' && student.batch.trim().isNotEmpty) {
          final bName = student.batch.trim().toLowerCase();
          batchCounts[bName] = (batchCounts[bName] ?? 0) + 1;
        }
      }

      for (final entry in batchCounts.entries) {
        if (scopeId != null && scopeId.isNotEmpty) {
          await txn.rawUpdate(
            'UPDATE Batches SET enrolled = enrolled + ?, syncStatus = 0, lastModified = ? WHERE LOWER(name) = ? AND instituteId = ?',
            [entry.value, now, entry.key, scopeId],
          );
        } else {
          await txn.rawUpdate(
            'UPDATE Batches SET enrolled = enrolled + ?, syncStatus = 0, lastModified = ? WHERE LOWER(name) = ?',
            [entry.value, now, entry.key],
          );
        }
      }
    });
  }


  /// Secure student deletion verifying institute admin credentials
  Future<bool> deleteStudentWithAdminPassword({
    required String studentId,
    required String instituteId,
    required String enteredPassword,
    required String expectedPassword,
    String? batchId,
  }) async {
    if (enteredPassword.trim() != expectedPassword.trim()) {
      AppLogger.warning('Admin password mismatch for student deletion.');
      return false;
    }

    final db = await dbService.database;
    await db.transaction((txn) async {
      // Record tombstone
      await txn.insert('DeletedRecords', {
        'tableName': tableName,
        'recordId': studentId,
        'instituteId': instituteId,
        'deletedAt': DateTime.now().millisecondsSinceEpoch,
      });

      // Delete student row
      await txn.delete(tableName, where: '$primaryKey = ?', whereArgs: [studentId]);

      // Decrement batch enrollment if batch provided
      if (batchId != null && batchId.isNotEmpty) {
        await txn.rawUpdate(
          'UPDATE Batches SET enrolled = CASE WHEN enrolled > 0 THEN enrolled - 1 ELSE 0 END, syncStatus = 0, lastModified = ? WHERE id = ?',
          [DateTime.now().millisecondsSinceEpoch, batchId],
        );
      }
    });

    return true;
  }

  StudentModel _fromMap(Map<String, dynamic> e) {
    return StudentModel(
      id: e['id'] as String? ?? '',
      studentId: e['studentId'] as String? ?? '',
      name: e['name'] as String? ?? '',
      batch: e['batch'] as String? ?? '',
      rollNo: e['rollNo'] as String? ?? '',
      phone: e['phone'] as String? ?? '',
      parentName: e['parentName'] as String? ?? '',
      parentPhone: e['parentPhone'] as String? ?? '',
      attendancePct: (e['attendancePct'] as num? ?? 0).toDouble(),
      feeDue: (e['feeDue'] as num? ?? 0).toDouble(),
      feePaid: (e['feePaid'] as num? ?? 0).toDouble(),
      status: e['status'] as String? ?? 'Active',
      admissionDate: e['admissionDate'] != null
          ? DateTime.fromMillisecondsSinceEpoch((e['admissionDate'] as num).toInt())
          : DateTime.now(),
      attendanceToday: e['attendanceToday'] as String? ?? 'Present',
      avatarUrl: e['avatarUrl'] as String? ?? '👨‍🎓',
      recentRank: e['recentRank'] as String? ?? '#-',
      batchId: e['batchId'] as String?,
      leftOn: e['leftOn'] != null
          ? DateTime.fromMillisecondsSinceEpoch((e['leftOn'] as num).toInt())
          : null,
      academicYear: e['academicYear'] as String?,
    );
  }

  Map<String, dynamic> _toMap(StudentModel s, {String? instituteId}) {
    final scopeId = (instituteId != null && instituteId.isNotEmpty)
        ? instituteId
        : dbService.activeInstituteId;
    return {
      'id': s.id,
      if (scopeId != null && scopeId.isNotEmpty) 'instituteId': scopeId,
      'studentId': s.studentId,
      'name': s.name,
      'batch': s.batch,
      'rollNo': s.rollNo,
      'phone': s.phone,
      'parentName': s.parentName,
      'parentPhone': s.parentPhone,
      'attendancePct': s.attendancePct,
      'feeDue': s.feeDue,
      'feePaid': s.feePaid,
      'status': s.status,
      'admissionDate': DateTime.utc(
        s.admissionDate.year,
        s.admissionDate.month,
        s.admissionDate.day,
      ).millisecondsSinceEpoch,
      'attendanceToday': s.attendanceToday,
      'avatarUrl': s.avatarUrl,
      'recentRank': s.recentRank,
      if (s.batchId != null) 'batchId': s.batchId,
      'leftOn': s.leftOn?.millisecondsSinceEpoch,
      if (s.academicYear != null) 'academicYear': s.academicYear,
    };
  }
}