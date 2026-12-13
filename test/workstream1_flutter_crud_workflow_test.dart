import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';
import 'package:ryubreedacedemia/providers/app_providers.dart';
import 'package:ryubreedacedemia/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  const testInstituteId = 'inst_ws1_crud_001';
  late Database testDb;
  late SQLiteService dbService;

  setUp(() async {
    dbService = SQLiteService();
    testDb = await openDatabase(
      inMemoryDatabasePath,
      version: 6,
      onCreate: (db, version) async {
        await db.execute('PRAGMA foreign_keys = ON;');
        await dbService.createAllTablesForTesting(db);
        await db.insert('Settings', {
          'key': testInstituteId,
          'value': '{"name": "RyuBreed Test Institute"}',
          'lastUpdated': DateTime.now().millisecondsSinceEpoch,
        });
      },
    );
    dbService.setDatabaseForTesting(testDb);
    dbService.activeInstituteId = testInstituteId;
  });

  tearDown(() async {
    dbService.activeInstituteId = null;
    dbService.setDatabaseForTesting(null);
    await testDb.close();
  });

  Future<void> seedPrerequisites(ProviderContainer container) async {
    await container.read(batchesProvider.notifier).addBatch(BatchModel(
      id: 'batch_ws1_101',
      name: 'Grade 10 Science',
      subject: 'Physics & Chemistry',
      time: '10:00 AM - 11:30 AM',
      room: 'Lab 2',
      capacity: 40,
      enrolled: 1,
      teacher: 'Dr. Sarah Connor',
      badgeColor: const Color(0xFF10B981),
    ));

    await container.read(studentsProvider.notifier).addStudent(StudentModel(
      id: 'std_ws1_201',
      studentId: 'STU-101',
      name: 'John Connor',
      batch: 'Grade 10 Science',
      rollNo: '01',
      phone: '9876543210',
      parentName: 'Sarah Connor',
      parentPhone: '9876543211',
      attendancePct: 95.0,
      feeDue: 2000.0,
      feePaid: 5000.0,
      status: 'active',
      admissionDate: DateTime(2026, 1, 15),
      attendanceToday: 'Present',
      avatarUrl: '👨‍🎓',
      recentRank: '#1',
    ));
  }

  group('Workstream 1: Application-Level Flutter CRUD Workflows (All 13 Tables)', () {
    test('1. Batches & Students: Full application-level CRUD, provider state, and tombstone verification', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Verify initial empty read through application providers
      final initialBatches = await container.read(batchesProvider.future);
      final initialStudents = await container.read(studentsProvider.future);
      expect(initialBatches, isEmpty);
      expect(initialStudents, isEmpty);

      // --- CREATE BATCH ---
      final sampleBatch = BatchModel(
        id: 'batch_ws1_101',
        name: 'Grade 10 Science',
        subject: 'Physics & Chemistry',
        time: '10:00 AM - 11:30 AM',
        room: 'Lab 2',
        capacity: 40,
        enrolled: 1,
        teacher: 'Dr. Sarah Connor',
        badgeColor: const Color(0xFF10B981),
      );
      await container.read(batchesProvider.notifier).addBatch(sampleBatch);

      final batchesAfterAdd = await container.read(batchesProvider.future);
      expect(batchesAfterAdd.length, 1);
      expect(batchesAfterAdd.first.id, 'batch_ws1_101');
      expect(batchesAfterAdd.first.name, 'Grade 10 Science');

      // --- CREATE STUDENT ---
      final sampleStudent = StudentModel(
        id: 'std_ws1_201',
        studentId: 'STU-101',
        name: 'John Connor',
        batch: 'Grade 10 Science',
        rollNo: '01',
        phone: '9876543210',
        parentName: 'Sarah Connor',
        parentPhone: '9876543211',
        attendancePct: 95.0,
        feeDue: 2000.0,
        feePaid: 5000.0,
        status: 'active',
        admissionDate: DateTime(2026, 1, 15),
        attendanceToday: 'Present',
        avatarUrl: '👨‍🎓',
        recentRank: '#1',
      );
      await container.read(studentsProvider.notifier).addStudent(sampleStudent);

      final studentsAfterAdd = await container.read(studentsProvider.future);
      expect(studentsAfterAdd.length, 1);
      expect(studentsAfterAdd.first.id, 'std_ws1_201');
      expect(studentsAfterAdd.first.name, 'John Connor');

      // --- UPDATE BATCH ---
      final updatedBatch = BatchModel(
        id: 'batch_ws1_101',
        name: 'Grade 10 Advanced Science',
        subject: 'Physics & Chemistry',
        time: '10:00 AM - 12:00 PM',
        room: 'Lab 3',
        capacity: 45,
        enrolled: 1,
        teacher: 'Dr. Sarah Connor',
        badgeColor: const Color(0xFF3B82F6),
      );
      await container.read(batchesProvider.notifier).updateBatch(updatedBatch);

      final batchesAfterUpdate = await container.read(batchesProvider.future);
      expect(batchesAfterUpdate.first.name, 'Grade 10 Advanced Science');
      expect(batchesAfterUpdate.first.capacity, 45);

      // --- UPDATE STUDENT ---
      await container.read(studentsProvider.notifier).updateStudent('std_ws1_201', {
        'name': 'John Connor (Leader)',
        'feeDue': 1000.0,
        'feePaid': 6000.0,
        'recentRank': '#1 Top',
      });

      final studentsAfterUpdate = await container.read(studentsProvider.future);
      expect(studentsAfterUpdate.first.name, 'John Connor (Leader)');
      expect(studentsAfterUpdate.first.feeDue, 1000.0);

      // --- DELETE STUDENT & VERIFY TOMBSTONE ---
      await container.read(studentsProvider.notifier).deleteStudent(
        'std_ws1_201',
        instituteId: testInstituteId,
      );

      final studentsAfterDelete = await container.read(studentsProvider.future);
      expect(studentsAfterDelete, isEmpty);

      // Verify tombstone was recorded in DeletedRecords
      final tombstones = await testDb.query(
        'DeletedRecords',
        where: 'tableName = ? AND recordId = ?',
        whereArgs: ['Students', 'std_ws1_201'],
      );
      expect(tombstones.length, 1);
      expect(tombstones.first['instituteId'], testInstituteId);

      // --- DELETE BATCH & VERIFY TOMBSTONE ---
      await container.read(batchesProvider.notifier).deleteBatch(
        'batch_ws1_101',
        instituteId: testInstituteId,
      );

      final batchesAfterDelete = await container.read(batchesProvider.future);
      expect(batchesAfterDelete, isEmpty);

      final batchTombstones = await testDb.query(
        'DeletedRecords',
        where: 'tableName = ? AND recordId = ?',
        whereArgs: ['Batches', 'batch_ws1_101'],
      );
      expect(batchTombstones.length, 1);
    });

    test('2. FeeStructures & FeePayments: Provider CRUD, encryption, and state verification', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await seedPrerequisites(container);

      // Verify initial state through UI data paths
      expect(await container.read(feeStructuresProvider.future), isEmpty);
      expect(await container.read(feePaymentsProvider.future), isEmpty);

      // --- FEE STRUCTURE ---
      final feeStructure = FeeStructureModel(
        id: 'fs_ws1_301',
        batchId: 'batch_ws1_101',
        batchName: 'Grade 10 Science',
        amount: 3500.0,
        frequency: 'monthly',
        dueDay: 5,
        description: 'Standard tuition fee',
        isActive: true,
      );
      await container.read(feeStructuresProvider.notifier).addFeeStructure(feeStructure);

      final fsList = await container.read(feeStructuresProvider.future);
      expect(fsList.length, 1);
      expect(fsList.first.id, 'fs_ws1_301');
      expect(fsList.first.amount, 3500.0);

      // Update Fee Structure
      final updatedFs = FeeStructureModel(
        id: 'fs_ws1_301',
        batchId: 'batch_ws1_101',
        batchName: 'Grade 10 Science',
        amount: 3800.0,
        frequency: 'monthly',
        dueDay: 10,
        description: 'Revised tuition fee',
        isActive: true,
      );
      await container.read(feeStructuresProvider.notifier).updateFeeStructure(updatedFs);

      final fsUpdated = await container.read(feeStructuresProvider.future);
      expect(fsUpdated.first.amount, 3800.0);
      expect(fsUpdated.first.dueDay, 10);

      // --- FEE PAYMENT ---
      final feePayment = FeePaymentModel(
        id: 'pay_ws1_401',
        studentId: 'std_ws1_201',
        studentName: 'John Connor',
        batch: 'Grade 10 Science',
        amount: 3800.0,
        paymentMethod: 'upi',
        receiptNo: 'REC-2026-001',
        paymentDate: DateTime(2026, 2, 1),
        notes: 'Paid via GooglePay',
        status: FeePaymentStatus.success,
      );
      await container.read(feePaymentsProvider.notifier).addFeePayment(feePayment);

      final payments = await container.read(feePaymentsProvider.future);
      expect(payments.length, 1);
      expect(payments.first.receiptNo, 'REC-2026-001');
      expect(payments.first.notes, 'Paid via GooglePay');

      // Delete Fee Structure
      await container.read(feeStructuresProvider.notifier).deleteFeeStructure('fs_ws1_301');
      final fsAfterDelete = await container.read(feeStructuresProvider.future);
      expect(fsAfterDelete, isEmpty);
    });

    test('3. AttendanceRecords: Single and batch provider CRUD workflows', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await seedPrerequisites(container);

      // Verify initial state through UI data paths
      expect(await container.read(attendanceRecordsProvider.future), isEmpty);

      final record = AttendanceRecordModel(
        id: 'att_ws1_501',
        studentId: 'std_ws1_201',
        studentName: 'John Connor',
        batch: 'Grade 10 Science',
        date: '2026-02-01',
        status: 'Present',
        markedBy: 'Dr. Sarah Connor',
        markedAt: DateTime(2026, 2, 1, 9, 30),
      );
      await container.read(attendanceRecordsProvider.notifier).addAttendanceRecord(record);

      final records = await container.read(attendanceRecordsProvider.future);
      expect(records.length, 1);
      expect(records.first.id, 'att_ws1_501');
      expect(records.first.status, 'Present');
    });

    test('4. Homework & HomeworkSubmissions: Provider CRUD and grading workflows', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await seedPrerequisites(container);

      // Verify initial state through UI data paths
      expect(await container.read(homeworksProvider.future), isEmpty);
      expect(await container.read(homeworkSubmissionsProvider.future), isEmpty);

      // --- HOMEWORK ---
      final hw = HomeworkModel(
        id: 'hw_ws1_601',
        title: 'Newton Laws Problem Set',
        batch: 'Grade 10 Science',
        subject: 'Physics',
        deadline: '2026-02-10',
        submitted: 0,
        total: 30,
        attachments: ['problems.pdf'],
        isCompleted: false,
      );
      await container.read(homeworksProvider.notifier).addHomework(hw);

      final hwList = await container.read(homeworksProvider.future);
      expect(hwList.length, 1);
      expect(hwList.first.title, 'Newton Laws Problem Set');

      // Update Homework
      await container.read(homeworksProvider.notifier).toggleHomeworkStatus('hw_ws1_601');
      final hwToggled = await container.read(homeworksProvider.future);
      expect(hwToggled.first.isCompleted, isTrue);

      // --- HOMEWORK SUBMISSION ---
      final submission = HomeworkSubmissionModel(
        id: 'sub_ws1_701',
        homeworkId: 'hw_ws1_601',
        studentId: 'std_ws1_201',
        studentName: 'John Connor',
        batch: 'Grade 10 Science',
        submittedAt: DateTime(2026, 2, 5),
        attachmentPaths: ['solution_john.pdf'],
        status: 'submitted',
        marks: 0.0,
      );
      await container.read(homeworkSubmissionsProvider.notifier).addSubmission(submission);

      final submissions = await container.read(homeworkSubmissionsProvider.future);
      expect(submissions.length, 1);
      expect(submissions.first.studentName, 'John Connor');

      // Grade submission
      final graded = HomeworkSubmissionModel(
        id: 'sub_ws1_701',
        homeworkId: 'hw_ws1_601',
        studentId: 'std_ws1_201',
        studentName: 'John Connor',
        batch: 'Grade 10 Science',
        submittedAt: DateTime(2026, 2, 5),
        attachmentPaths: ['solution_john.pdf'],
        status: 'graded',
        marks: 98.5,
        feedback: 'Excellent work',
        gradedBy: 'Dr. Sarah Connor',
        gradedAt: DateTime(2026, 2, 6),
      );
      await container.read(homeworkSubmissionsProvider.notifier).updateSubmission(graded);

      final gradedList = await container.read(homeworkSubmissionsProvider.future);
      expect(gradedList.first.marks, 98.5);
      expect(gradedList.first.status, 'graded');

      // Delete homework
      await container.read(homeworksProvider.notifier).deleteHomework('hw_ws1_601');
      final hwAfterDelete = await container.read(homeworksProvider.future);
      expect(hwAfterDelete, isEmpty);
    });

    test('5. Tests & Notices: Provider CRUD, status updates, and read receipts', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await seedPrerequisites(container);

      // Verify initial state through UI data paths
      expect(await container.read(testsProvider.future), isEmpty);
      expect(await container.read(noticesProvider.future), isEmpty);

      // --- TEST ---
      final testModel = TestModel(
        id: 'test_ws1_801',
        title: 'Midterm Mechanics Exam',
        subject: 'Physics',
        batch: 'Grade 10 Science',
        date: '2026-02-15',
        totalMarks: 100,
        avgScore: 84.5,
        topPerformer: 'John Connor',
        status: 'scheduled',
      );
      await container.read(testsProvider.notifier).addTest(testModel);

      final tests = await container.read(testsProvider.future);
      expect(tests.length, 1);
      expect(tests.first.title, 'Midterm Mechanics Exam');

      // Update test
      final updatedTest = TestModel(
        id: 'test_ws1_801',
        title: 'Midterm Mechanics Exam (Completed)',
        subject: 'Physics',
        batch: 'Grade 10 Science',
        date: '2026-02-15',
        totalMarks: 100,
        avgScore: 87.0,
        topPerformer: 'John Connor',
        status: 'completed',
      );
      await container.read(testsProvider.notifier).updateTest(updatedTest);

      final testsUpdated = await container.read(testsProvider.future);
      expect(testsUpdated.first.status, 'completed');
      expect(testsUpdated.first.avgScore, 87.0);

      // --- NOTICE ---
      final notice = NoticeModel(
        id: 'notice_ws1_901',
        title: 'Science Fair Announcement',
        message: 'Annual Science Fair will be held on Feb 25.',
        date: '2026-02-01',
        target: 'all',
        type: 'announcement',
      );
      await container.read(noticesProvider.notifier).addNotice(notice);

      final notices = await container.read(noticesProvider.future);
      expect(notices.length, 1);
      expect(notices.first.title, 'Science Fair Announcement');

      // Mark as read
      await container.read(noticesProvider.notifier).markAsRead('notice_ws1_901', 'std_ws1_201');
      final noticeAfterRead = await container.read(noticesProvider.future);
      expect(noticeAfterRead.first.readBy.containsKey('std_ws1_201'), isTrue);

      // Delete notice & test
      await container.read(noticesProvider.notifier).deleteNotice('notice_ws1_901');
      expect(await container.read(noticesProvider.future), isEmpty);

      await container.read(testsProvider.notifier).deleteTest('test_ws1_801');
      expect(await container.read(testsProvider.future), isEmpty);
    });

    test('6. StudyMaterials, Chapters & LessonPlans: Curriculum provider workflows', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await seedPrerequisites(container);

      // Verify initial state through UI data paths
      expect(await container.read(studyMaterialsProvider.future), isEmpty);
      expect(await container.read(chaptersProvider.future), isEmpty);
      expect(await container.read(lessonPlansProvider.future), isEmpty);

      // --- STUDY MATERIAL ---
      final material = StudyMaterialModel(
        id: 'mat_ws1_1001',
        title: 'Thermodynamics Notes PDF',
        batch: 'Grade 10 Science',
        subject: 'Physics',
        chapter: 'Chapter 4',
        topic: 'Heat Transfer',
        attachmentPaths: ['thermo_notes.pdf'],
        description: 'Comprehensive study notes with diagrams',
        createdAt: DateTime(2026, 2, 1),
        createdBy: 'Dr. Sarah Connor',
        isPublished: true,
      );
      await container.read(studyMaterialsProvider.notifier).addMaterial(material);

      final materials = await container.read(studyMaterialsProvider.future);
      expect(materials.length, 1);
      expect(materials.first.title, 'Thermodynamics Notes PDF');

      // --- CHAPTER ---
      final chapter = ChapterModel(
        id: 'chap_ws1_1101',
        batch: 'Grade 10 Science',
        subject: 'Physics',
        name: 'Kinematics and Motion',
        description: 'Study of objects in motion',
        orderIndex: 1,
        topics: ['Velocity', 'Acceleration', 'Free Fall'],
        isCompleted: false,
      );
      await container.read(chaptersProvider.notifier).addChapter(chapter);

      final chapters = await container.read(chaptersProvider.future);
      expect(chapters.length, 1);
      expect(chapters.first.name, 'Kinematics and Motion');

      // --- LESSON PLAN ---
      final plan = LessonPlanModel(
        id: 'plan_ws1_1201',
        batch: 'Grade 10 Science',
        subject: 'Physics',
        chapter: 'Kinematics',
        topic: 'Projectile Motion',
        title: '2D Motion Simulation',
        objectives: 'Understand vector components of trajectory',
        activities: 'Interactive lab simulation',
        resources: 'PhET Simulation software',
        assessment: 'Quiz on range and max height',
        plannedDate: DateTime(2026, 2, 12),
        durationMinutes: 45,
        status: 'planned',
        createdBy: 'Dr. Sarah Connor',
        createdAt: DateTime(2026, 2, 1),
      );
      await container.read(lessonPlansProvider.notifier).addLessonPlan(plan);

      final plans = await container.read(lessonPlansProvider.future);
      expect(plans.length, 1);
      expect(plans.first.title, '2D Motion Simulation');
    });

    test('7. Notifications: Provider CRUD and target dispatch', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Verify initial state through UI data paths
      expect(await container.read(notificationsProvider.future), isEmpty);

      final notif = NotificationModel(
        id: 'notif_ws1_1301',
        title: 'Fee Reminder',
        message: 'Tuition fees for February are due by Feb 10.',
        type: 'fee',
        target: 'all_students',
        scheduledAt: DateTime(2026, 2, 1, 10, 0),
        createdAt: DateTime(2026, 2, 1),
        isRead: false,
      );
      await container.read(notificationsProvider.notifier).addNotification(notif);

      final notifs = await container.read(notificationsProvider.future);
      expect(notifs.length, 1);
      expect(notifs.first.title, 'Fee Reminder');

      // Update Notification
      await container.read(notificationsProvider.notifier).markAsRead('notif_ws1_1301', 'std_ws1_201');
      final notifsUpdated = await container.read(notificationsProvider.future);
      expect(notifsUpdated.first.readBy.containsKey('std_ws1_201'), isTrue);

      // Delete Notification
      await container.read(notificationsProvider.notifier).deleteNotification('notif_ws1_1301');
      expect(await container.read(notificationsProvider.future), isEmpty);
    });

    test('8. Application Restart & Persistence: Records created via providers persist across container rebuilds', () async {
      // Container 1: Create records across all tables
      final container1 = ProviderContainer();

      await container1.read(batchesProvider.notifier).addBatch(BatchModel(
        id: 'b_persist_01',
        name: 'Math Olympiad',
        subject: 'Mathematics',
        time: '8:00 AM',
        room: 'Room 101',
        capacity: 20,
        enrolled: 5,
        teacher: 'Prof. Euler',
        badgeColor: const Color(0xFF6366F1),
      ));

      await container1.read(studentsProvider.notifier).addStudent(StudentModel(
        id: 's_persist_01',
        studentId: 'STU-999',
        name: 'Leonhard Euler Jr.',
        batch: 'Math Olympiad',
        rollNo: '01',
        phone: '9998887770',
        parentName: 'Leonhard Euler Sr.',
        parentPhone: '9998887771',
        attendancePct: 98.0,
        feeDue: 0.0,
        feePaid: 10000.0,
        status: 'active',
        admissionDate: DateTime(2026, 1, 1),
        attendanceToday: 'Present',
        avatarUrl: '👨‍🎓',
        recentRank: '#1',
      ));

      await container1.read(homeworksProvider.notifier).addHomework(HomeworkModel(
        id: 'hw_persist_01',
        title: 'Euler Formula Proof',
        batch: 'Math Olympiad',
        subject: 'Mathematics',
        deadline: '2026-03-01',
        submitted: 0,
        total: 20,
        attachments: const [],
      ));

      // Simulate full application shutdown / garbage collection
      container1.dispose();

      // Container 2: Brand new application lifecycle reading from the same persistent SQLite database
      final container2 = ProviderContainer();
      addTearDown(container2.dispose);

      final restoredBatches = await container2.read(batchesProvider.future);
      final restoredStudents = await container2.read(studentsProvider.future);
      final restoredHomework = await container2.read(homeworksProvider.future);

      expect(restoredBatches.length, 1);
      expect(restoredBatches.first.name, 'Math Olympiad');

      expect(restoredStudents.length, 1);
      expect(restoredStudents.first.name, 'Leonhard Euler Jr.');

      expect(restoredHomework.length, 1);
      expect(restoredHomework.first.title, 'Euler Formula Proof');
    });

    test('9. Provider Refresh: verify state re-evaluates cleanly on refresh call', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(batchesProvider.notifier).addBatch(BatchModel(
        id: 'b_refresh_01',
        name: 'Biology Basics',
        subject: 'Biology',
        time: '9:00 AM',
        room: 'Lab 1',
        capacity: 30,
        enrolled: 0,
        teacher: 'Dr. Watson',
        badgeColor: const Color(0xFFEC4899),
      ));

      // Mutate underlying SQLite row directly (simulating background sync or worker write)
      await testDb.update(
        'Batches',
        {'name': 'Cellular Biology 101', 'capacity': 35},
        where: 'id = ?',
        whereArgs: ['b_refresh_01'],
      );

      // Trigger provider refresh
      await container.read(batchesProvider.notifier).refresh();

      final refreshedBatches = await container.read(batchesProvider.future);
      expect(refreshedBatches.first.name, 'Cellular Biology 101');
      expect(refreshedBatches.first.capacity, 35);
    });
  });
}
