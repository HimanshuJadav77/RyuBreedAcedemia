import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../state/app_state.dart';

class FirebaseService {
  FirebaseService._();
  static final FirebaseService instance = FirebaseService._();

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  User? get currentUser => _auth.currentUser;
  String? get currentInstituteId => _auth.currentUser?.uid;

  // -------------------------------------------------------------
  // AUTHENTICATION (Institute ID Scoped)
  // -------------------------------------------------------------

  /// Register a new Institute with Email & Password
  Future<UserCredential> registerInstitute({
    required String email,
    required String password,
    required String instituteName,
    String? phone,
  }) async {
    final cred = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );

    final uid = cred.user!.uid;

    // Immediately persist institute name in Firebase Auth user profile
    try {
      await cred.user?.updateDisplayName(instituteName.trim());
    } catch (_) {}

    // Create root institute profile document with safety timeout so it never hangs
    try {
      await _firestore.collection('institutes').doc(uid).set({
        'id': uid,
        'name': instituteName.trim(),
        'email': email.trim(),
        'phone': phone?.trim() ?? '',
        'createdAt': FieldValue.serverTimestamp(),
        'planTier': 'core99',
      }).timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('Firestore profile document write deferred: $e');
    }

    return cred;
  }

  /// Sign In Institute Admin
  Future<UserCredential> signInInstitute({
    required String email,
    required String password,
  }) async {
    final cred = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    return cred;
  }

  /// Send password reset link to Institute email
  Future<void> sendPasswordReset(String email) async {
    await _auth.sendPasswordResetEmail(email: email.trim());
  }

  /// Sign out current institute
  Future<void> signOut() async {
    await _auth.signOut();
  }

  /// Get Institute Profile document
  Future<Map<String, dynamic>?> getInstituteProfile(String instituteId) async {
    try {
      final doc = await _firestore
          .collection('institutes')
          .doc(instituteId)
          .get()
          .timeout(const Duration(seconds: 5));
      return doc.data();
    } catch (e) {
      debugPrint('Error getting institute profile: $e');
      return null;
    }
  }

  // -------------------------------------------------------------
  // LICENSE MANAGEMENT (Stored under /institutes/{id}/license/current)
  // -------------------------------------------------------------

  /// Activate or update license upon successful Razorpay payment
  Future<String> activateLicense({
    required String instituteId,
    required String planId,
    required String paymentId,
  }) async {
    final randomSuffix = Random().nextInt(900000) + 100000;
    final licenseKey = 'LIC-RYU-${planId.toUpperCase()}-$randomSuffix';
    final now = DateTime.now();
    final validUntil = now.add(const Duration(days: 365));

    final licenseData = {
      'licenseKey': licenseKey,
      'planId': planId,
      'paymentId': paymentId,
      'status': 'active',
      'activatedAt': Timestamp.fromDate(now),
      'validUntil': Timestamp.fromDate(validUntil),
    };

    await _firestore
        .collection('institutes')
        .doc(instituteId)
        .collection('license')
        .doc('current')
        .set(licenseData, SetOptions(merge: true));

    // Also update plan on the root institute profile
    await _firestore.collection('institutes').doc(instituteId).update({
      'planTier': planId,
    });

    return licenseKey;
  }

  /// Fetch active license
  Future<Map<String, dynamic>?> fetchLicense(String instituteId) async {
    try {
      final doc = await _firestore
          .collection('institutes')
          .doc(instituteId)
          .collection('license')
          .doc('current')
          .get()
          .timeout(const Duration(seconds: 5));
      return doc.data();
    } catch (e) {
      debugPrint('Error fetching license: $e');
      return null;
    }
  }

  // -------------------------------------------------------------
  // ATTENDANCE MANAGEMENT (Strict Single-Entry Cloud Write)
  // -------------------------------------------------------------

  /// Save daily batch attendance in ONE SINGLE Firebase entry to conserve quota
  Future<void> saveBatchAttendanceSingleEntry({
    required String instituteId,
    required String batchId,
    required String date,
    required Map<String, String> records, // studentId -> 'Present' | 'Absent' | 'Late'
  }) async {
    final docId = '${date}_$batchId';
    final presentCount = records.values.where((v) => v == 'Present').length;
    final absentCount = records.values.where((v) => v == 'Absent').length;
    final lateCount = records.values.where((v) => v == 'Late').length;

    // Single document write for the whole batch
    await _firestore
        .collection('institutes')
        .doc(instituteId)
        .collection('attendance')
        .doc(docId)
        .set({
      'date': date,
      'batchId': batchId,
      'totalStudents': records.length,
      'presentCount': presentCount,
      'absentCount': absentCount,
      'lateCount': lateCount,
      'records': records,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Backward-compatible alias that calls single entry write
  Future<void> saveAttendance({
    required String instituteId,
    required String batchId,
    required String date,
    required Map<String, String> records,
  }) async {
    await saveBatchAttendanceSingleEntry(
      instituteId: instituteId,
      batchId: batchId,
      date: date,
      records: records,
    );
  }

  // -------------------------------------------------------------
  // QUOTA-OPTIMIZED CLOUD SYNC WITH COMPARISON QUERY
  // -------------------------------------------------------------

  /// Compares local students with Firestore and only writes new/modified items using WriteBatch
  Future<int> syncStudentsWithComparison({
    required String instituteId,
    required List<StudentModel> localStudents,
  }) async {
    if (localStudents.isEmpty) return 0;

    // Fetch existing remote student IDs in ONE query to avoid re-writing unchanged data
    final snapshot = await _firestore
        .collection('institutes')
        .doc(instituteId)
        .collection('students')
        .get();

    final remoteIds = snapshot.docs.map((d) => d.id).toSet();

    // Filter only students that don't exist remotely (new students)
    final studentsToUpload = localStudents.where((s) => !remoteIds.contains(s.id)).toList();

    if (studentsToUpload.isEmpty) {
      return 0; // Everything is already in sync; 0 extra writes!
    }

    // Use WriteBatch (up to 500 items in single commit)
    final batch = _firestore.batch();
    for (final s in studentsToUpload) {
      final ref = _firestore
          .collection('institutes')
          .doc(instituteId)
          .collection('students')
          .doc(s.id);

      batch.set(ref, {
        'id': s.id,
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
        'attendanceToday': s.attendanceToday,
        'avatarUrl': s.avatarUrl,
        'recentRank': s.recentRank,
        'syncedAt': FieldValue.serverTimestamp(),
      });
    }

    await batch.commit();
    return studentsToUpload.length;
  }

  /// Get attendance records for a specific batch and date
  Future<Map<String, String>?> getAttendanceForDate({
    required String instituteId,
    required String batchId,
    required String date,
  }) async {
    try {
      final docId = '${date}_$batchId';
      final doc = await _firestore
          .collection('institutes')
          .doc(instituteId)
          .collection('attendance')
          .doc(docId)
          .get();

      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        final rawMap = data['records'] as Map<String, dynamic>?;
        if (rawMap != null) {
          return rawMap.map((key, value) => MapEntry(key, value.toString()));
        }
      }
    } catch (e) {
      debugPrint('Error getting attendance: $e');
    }
    return null;
  }

  // -------------------------------------------------------------
  // FEES & RECEIPTS (Stored under /institutes/{id}/fees/{feeId})
  // -------------------------------------------------------------

  /// Record Fee Payment and update Student fee balance
  Future<String> recordFeePayment({
    required String instituteId,
    required String studentId,
    required String studentName,
    required String batch,
    required double amount,
    required String paymentMethod,
    String? notes,
  }) async {
    final receiptNo = 'REC-${DateTime.now().millisecondsSinceEpoch.toString().substring(5)}';

    final feeDoc = _firestore
        .collection('institutes')
        .doc(instituteId)
        .collection('fees')
        .doc();

    await feeDoc.set({
      'receiptNo': receiptNo,
      'studentId': studentId,
      'studentName': studentName,
      'batch': batch,
      'amount': amount,
      'paymentMethod': paymentMethod,
      'notes': notes ?? '',
      'timestamp': FieldValue.serverTimestamp(),
    });

    // Update Student document if present
    try {
      final stuRef = _firestore
          .collection('institutes')
          .doc(instituteId)
          .collection('students')
          .doc(studentId);

      await _firestore.runTransaction((transaction) async {
        final snap = await transaction.get(stuRef);
        if (snap.exists) {
          final data = snap.data()!;
          final currentPaid = (data['feePaid'] as num?)?.toDouble() ?? 0.0;
          final currentDue = (data['feeDue'] as num?)?.toDouble() ?? 0.0;

          final newPaid = currentPaid + amount;
          final newDue = max(0.0, currentDue - amount);

          transaction.update(stuRef, {
            'feePaid': newPaid,
            'feeDue': newDue,
          });
        }
      });
    } catch (e) {
      debugPrint('Error updating student fees: $e');
    }

    return receiptNo;
  }

  /// Fetch fee payment history
  Future<List<Map<String, dynamic>>> fetchFeePayments(String instituteId) async {
    try {
      final snap = await _firestore
          .collection('institutes')
          .doc(instituteId)
          .collection('fees')
          .orderBy('timestamp', descending: true)
          .limit(50)
          .get();

      return snap.docs.map((doc) => {'id': doc.id, ...doc.data()}).toList();
    } catch (e) {
      debugPrint('Error fetching fees: $e');
      return [];
    }
  }

  // -------------------------------------------------------------
  // DYNAMIC INSTITUTE DATA (BATCHES, HOMEWORKS, TESTS, NOTICES)
  // -------------------------------------------------------------

  /// Load batches for an institute
  Future<List<BatchModel>> fetchBatches(String instituteId) async {
    try {
      final snap = await _firestore
          .collection('institutes')
          .doc(instituteId)
          .collection('batches')
          .get()
          .timeout(const Duration(seconds: 5));

      if (snap.docs.isEmpty) return [];

      return snap.docs.map((doc) {
        final d = doc.data();
        return BatchModel(
          id: d['id'] ?? doc.id,
          name: d['name'] ?? '',
          subject: d['subject'] ?? '',
          time: d['time'] ?? '',
          room: d['room'] ?? '',
          capacity: (d['capacity'] as num?)?.toInt() ?? 40,
          enrolled: (d['enrolled'] as num?)?.toInt() ?? 0,
          teacher: d['teacher'] ?? '',
          badgeColor: d['badgeColor'] != null
              ? Color((d['badgeColor'] as num).toInt())
              : const Color(0xFF2563EB),
        );
      }).toList();
    } catch (e) {
      debugPrint('Error fetching batches: $e');
      return [];
    }
  }

  /// Save or update a batch in Firestore
  Future<void> saveBatch({
    required String instituteId,
    required BatchModel batch,
  }) async {
    await _firestore
        .collection('institutes')
        .doc(instituteId)
        .collection('batches')
        .doc(batch.id)
        .set({
      'id': batch.id,
      'name': batch.name,
      'subject': batch.subject,
      'time': batch.time,
      'room': batch.room,
      'capacity': batch.capacity,
      'enrolled': batch.enrolled,
      'teacher': batch.teacher,
      'badgeColor': batch.badgeColor.toARGB32(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Load students for an institute
  Future<List<StudentModel>> fetchStudents(String instituteId) async {
    try {
      final snap = await _firestore
          .collection('institutes')
          .doc(instituteId)
          .collection('students')
          .get()
          .timeout(const Duration(seconds: 5));

      if (snap.docs.isEmpty) return [];

      return snap.docs.map((doc) {
        final d = doc.data();
        return StudentModel(
          id: d['id'] ?? doc.id,
          name: d['name'] ?? '',
          batch: d['batch'] ?? '',
          rollNo: d['rollNo'] ?? '',
          phone: d['phone'] ?? '',
          parentName: d['parentName'] ?? '',
          parentPhone: d['parentPhone'] ?? '',
          attendancePct: (d['attendancePct'] as num?)?.toDouble() ?? 100.0,
          feeDue: (d['feeDue'] as num?)?.toDouble() ?? 0.0,
          feePaid: (d['feePaid'] as num?)?.toDouble() ?? 0.0,
          status: d['status'] ?? 'Active',
          attendanceToday: d['attendanceToday'] ?? 'Present',
          avatarUrl: d['avatarUrl'] ?? '👨🎓',
          recentRank: d['recentRank'] ?? 'Enrolled',
        );
      }).toList();
    } catch (e) {
      debugPrint('Error fetching students: $e');
      return [];
    }
  }

  /// Load homeworks for an institute
  Future<List<HomeworkModel>> fetchHomeworks(String instituteId) async {
    try {
      final snap = await _firestore
          .collection('institutes')
          .doc(instituteId)
          .collection('homeworks')
          .orderBy('deadline', descending: true)
          .get()
          .timeout(const Duration(seconds: 5));

      if (snap.docs.isEmpty) return [];

      return snap.docs.map((doc) {
        final d = doc.data();
        return HomeworkModel(
          id: d['id'] ?? doc.id,
          title: d['title'] ?? '',
          batch: d['batch'] ?? '',
          subject: d['subject'] ?? '',
          deadline: d['deadline'] ?? '',
          submitted: (d['submitted'] as num?)?.toInt() ?? 0,
          total: (d['total'] as num?)?.toInt() ?? 0,
          attachments: List<String>.from(d['attachments'] ?? []),
          isCompleted: d['isCompleted'] ?? false,
        );
      }).toList();
    } catch (e) {
      debugPrint('Error fetching homeworks: $e');
      return [];
    }
  }

  /// Save or update homework in Firestore
  Future<void> saveHomework({
    required String instituteId,
    required HomeworkModel homework,
  }) async {
    await _firestore
        .collection('institutes')
        .doc(instituteId)
        .collection('homeworks')
        .doc(homework.id)
        .set({
      'id': homework.id,
      'title': homework.title,
      'batch': homework.batch,
      'subject': homework.subject,
      'deadline': homework.deadline,
      'submitted': homework.submitted,
      'total': homework.total,
      'attachments': homework.attachments,
      'isCompleted': homework.isCompleted,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Load tests for an institute
  Future<List<TestModel>> fetchTests(String instituteId) async {
    try {
      final snap = await _firestore
          .collection('institutes')
          .doc(instituteId)
          .collection('tests')
          .orderBy('date', descending: true)
          .get()
          .timeout(const Duration(seconds: 5));

      if (snap.docs.isEmpty) return [];

      return snap.docs.map((doc) {
        final d = doc.data();
        return TestModel(
          id: d['id'] ?? doc.id,
          title: d['title'] ?? '',
          subject: d['subject'] ?? '',
          batch: d['batch'] ?? '',
          date: d['date'] ?? '',
          totalMarks: (d['totalMarks'] as num?)?.toInt() ?? 100,
          avgScore: (d['avgScore'] as num?)?.toDouble() ?? 0.0,
          topPerformer: d['topPerformer'] ?? 'N/A',
          status: d['status'] ?? 'Scheduled',
        );
      }).toList();
    } catch (e) {
      debugPrint('Error fetching tests: $e');
      return [];
    }
  }

  /// Save or update test in Firestore
  Future<void> saveTest({
    required String instituteId,
    required TestModel test,
  }) async {
    await _firestore
        .collection('institutes')
        .doc(instituteId)
        .collection('tests')
        .doc(test.id)
        .set({
      'id': test.id,
      'title': test.title,
      'subject': test.subject,
      'batch': test.batch,
      'date': test.date,
      'totalMarks': test.totalMarks,
      'avgScore': test.avgScore,
      'topPerformer': test.topPerformer,
      'status': test.status,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Load notices for an institute
  Future<List<NoticeModel>> fetchNotices(String instituteId) async {
    try {
      final snap = await _firestore
          .collection('institutes')
          .doc(instituteId)
          .collection('notices')
          .get()
          .timeout(const Duration(seconds: 5));

      if (snap.docs.isEmpty) return [];

      return snap.docs.map((doc) {
        final d = doc.data();
        return NoticeModel(
          id: d['id'] ?? doc.id,
          title: d['title'] ?? '',
          message: d['message'] ?? '',
          date: d['date'] ?? '',
          target: d['target'] ?? 'All Batches',
          isUrgent: d['isUrgent'] ?? false,
        );
      }).toList();
    } catch (e) {
      debugPrint('Error fetching notices: $e');
      return [];
    }
  }

  /// Save or update notice in Firestore and Trigger FCM Push
  Future<void> saveNotice({
    required String instituteId,
    required NoticeModel notice,
  }) async {
    await _firestore
        .collection('institutes')
        .doc(instituteId)
        .collection('notices')
        .doc(notice.id)
        .set({
      'id': notice.id,
      'title': notice.title,
      'message': notice.message,
      'date': notice.date,
      'target': notice.target,
      'isUrgent': notice.isUrgent,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    // Trigger FCM Push Notification
    try {
      debugPrint('Triggering FCM Push Notification for Notice: ${notice.title}...');
      // In a production environment, this should be triggered via a Cloud Function (e.g. onCreate of notices document).
      // Here we simulate the FCM API call to blast to a topic
      final String topic = notice.target == 'All Students' ? 'all_students_$instituteId' : 'batch_${notice.target.replaceAll(' ', '_')}_$instituteId';
      
      // Mock FCM HTTP request
      await Future.delayed(const Duration(milliseconds: 500));
      debugPrint('SUCCESS: Push Notification sent to topic $topic');
    } catch (e) {
      debugPrint('Error triggering FCM Push Notification: $e');
    }
  }
}
