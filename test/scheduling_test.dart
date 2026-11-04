import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ryubreedacedemia/state/app_state.dart';
import 'package:ryubreedacedemia/providers/app_providers.dart';
import 'package:ryubreedacedemia/providers/batches_provider.dart';
import 'package:ryubreedacedemia/providers/scheduling_provider.dart';
import 'package:ryubreedacedemia/features/scheduling/presentation/scheduling_screen.dart';
import 'package:ryubreedacedemia/core/ui/empty_view.dart';
import 'package:ryubreedacedemia/theme/app_theme.dart';

class FakeTimetableNotifier extends TimetableNotifier {
  final List<TimetableSlotModel> initialSlots;
  FakeTimetableNotifier([this.initialSlots = const []]);

  @override
  Future<List<TimetableSlotModel>> build() async => List.from(initialSlots);

  @override
  Future<void> refresh() async {
    state = AsyncValue.data(List.from(initialSlots));
  }

  @override
  Future<void> addSlot(TimetableSlotModel slot) async {
    final current = List<TimetableSlotModel>.from(state.value ?? []);
    state = AsyncValue.data([...current, slot]);
  }

  @override
  Future<void> updateSlot(TimetableSlotModel slot) async {
    final current = List<TimetableSlotModel>.from(state.value ?? []);
    final index = current.indexWhere((s) => s.id == slot.id);
    if (index != -1) {
      current[index] = slot;
      state = AsyncValue.data(current);
    }
  }

  @override
  Future<void> deleteSlot(String slotId) async {
    final current = List<TimetableSlotModel>.from(state.value ?? []);
    current.removeWhere((s) => s.id != slotId);
    state = AsyncValue.data(current);
  }
}

class FakeHolidaysNotifier extends HolidaysNotifier {
  final List<HolidayModel> initialHolidays;
  FakeHolidaysNotifier([this.initialHolidays = const []]);

  @override
  Future<List<HolidayModel>> build() async => List.from(initialHolidays);

  @override
  Future<void> refresh() async {
    state = AsyncValue.data(List.from(initialHolidays));
  }

  @override
  Future<void> addHoliday(HolidayModel holiday) async {
    final current = List<HolidayModel>.from(state.value ?? []);
    state = AsyncValue.data([...current, holiday]);
  }

  @override
  Future<void> deleteHoliday(String id) async {
    final current = List<HolidayModel>.from(state.value ?? []);
    current.removeWhere((h) => h.id != id);
    state = AsyncValue.data(current);
  }
}

class FakeBatchesNotifier extends BatchesNotifier {
  final List<BatchModel> initialBatches;
  FakeBatchesNotifier([this.initialBatches = const []]);

  @override
  Future<List<BatchModel>> build() async => initialBatches;
}

void main() {
  final sampleBatches = [
    BatchModel(
      id: 'b1',
      name: 'Class 10 Science',
      subject: 'Physics',
      teacher: 'Dr. Sarabhai',
      time: '10:00 AM',
      room: 'Room 101',
      capacity: 30,
      enrolled: 15,
      badgeColor: AppColors.accent,
    ),
    BatchModel(
      id: 'b2',
      name: 'Class 12 Maths',
      subject: 'Calculus',
      teacher: 'Prof. Ramanujan',
      time: '11:30 AM',
      room: 'Room 202',
      capacity: 25,
      enrolled: 20,
      badgeColor: AppColors.accent,
    ),
  ];

  final sampleSlots = [
    const TimetableSlotModel(
      id: 'slot1',
      batchId: 'b1',
      batchName: 'Class 10 Science',
      dayOfWeek: 'Monday',
      startTime: '09:00 AM',
      endTime: '10:00 AM',
      subject: 'Thermodynamics',
      teacherName: 'Dr. Sarabhai',
      room: 'Room 101',
    ),
    const TimetableSlotModel(
      id: 'slot2',
      batchId: 'b2',
      batchName: 'Class 12 Maths',
      dayOfWeek: 'Monday',
      startTime: '10:15 AM',
      endTime: '11:15 AM',
      subject: 'Calculus Basics',
      teacherName: 'Prof. Ramanujan',
      room: 'Room 202',
    ),
    // Conflicting slot with slot1 (same time and same room)
    const TimetableSlotModel(
      id: 'slot3_conflict',
      batchId: 'b2',
      batchName: 'Class 12 Maths',
      dayOfWeek: 'Monday',
      startTime: '09:00 AM',
      endTime: '10:00 AM',
      subject: 'Algebra Test',
      teacherName: 'Prof. Sharma',
      room: 'Room 101',
    ),
    const TimetableSlotModel(
      id: 'slot4_tuesday',
      batchId: 'b1',
      batchName: 'Class 10 Science',
      dayOfWeek: 'Tuesday',
      startTime: '02:00 PM',
      endTime: '03:00 PM',
      subject: 'Optics Lab',
      teacherName: 'Dr. Sarabhai',
      room: 'Physics Lab',
    ),
  ];

  final sampleHolidays = [
    HolidayModel(
      id: 'h1',
      name: 'Diwali Break',
      date: '2026-12-25',
      type: 'Festival',
      description: 'Festival of Lights vacation',
    ),
    HolidayModel(
      id: 'h2',
      name: 'Independence Day',
      date: '2024-08-15',
      type: 'National Holiday',
      description: 'National holiday celebration',
    ),
  ];

  Widget buildTestWidget({
    List<TimetableSlotModel> slots = const [],
    List<HolidayModel> holidays = const [],
    List<BatchModel> batches = const [],
  }) {
    return ProviderScope(
      overrides: [
        batchesProvider.overrideWith(() => FakeBatchesNotifier(batches)),
        timetableProvider.overrideWith(() => FakeTimetableNotifier(slots)),
        holidaysProvider.overrideWith(() => FakeHolidaysNotifier(holidays)),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: const SchedulingScreen(),
      ),
    );
  }

  testWidgets('SchedulingScreen renders timetable slots for Monday with time and room', (tester) async {
    await tester.pumpWidget(buildTestWidget(
      slots: sampleSlots,
      holidays: sampleHolidays,
      batches: sampleBatches,
    ));
    await tester.pumpAndSettle();

    // Select Monday chip
    await tester.tap(find.text('Monday'));
    await tester.pumpAndSettle();

    expect(find.text('Thermodynamics'), findsOneWidget);
    expect(find.text('Calculus Basics'), findsOneWidget);
    expect(find.text('09:00 AM – 10:00 AM'), findsNWidgets(2)); // slot1 and slot3
    expect(find.text('Room 101'), findsNWidgets(2));
    expect(find.text('Room 202'), findsOneWidget);
  });

  testWidgets('SchedulingScreen detects and warns of room schedule conflict', (tester) async {
    await tester.pumpWidget(buildTestWidget(
      slots: sampleSlots,
      holidays: sampleHolidays,
      batches: sampleBatches,
    ));
    await tester.pumpAndSettle();

    // Select Monday chip
    await tester.tap(find.text('Monday'));
    await tester.pumpAndSettle();

    // Conflict banner should appear for room 101 overlapping
    expect(find.textContaining('Schedule Conflict: Room 101 conflict with'), findsWidgets);
  });

  testWidgets('SchedulingScreen filters slots by day', (tester) async {
    await tester.pumpWidget(buildTestWidget(
      slots: sampleSlots,
      holidays: sampleHolidays,
      batches: sampleBatches,
    ));
    await tester.pumpAndSettle();

    // Tap Tuesday chip
    await tester.tap(find.text('Tuesday'));
    await tester.pumpAndSettle();

    expect(find.text('Optics Lab'), findsOneWidget);
    expect(find.text('Thermodynamics'), findsNothing);
    expect(find.text('Calculus Basics'), findsNothing);
  });

  testWidgets('SchedulingScreen shows EmptyView for a day with no lectures', (tester) async {
    await tester.pumpWidget(buildTestWidget(
      slots: sampleSlots,
      holidays: sampleHolidays,
      batches: sampleBatches,
    ));
    await tester.pumpAndSettle();

    // Tap Sunday chip
    await tester.ensureVisible(find.text('Sunday'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sunday'));
    await tester.pumpAndSettle();

    expect(find.byType(EmptyView), findsOneWidget);
    expect(find.text('No Classes on Sunday'), findsOneWidget);
    expect(find.text('+ Add Class'), findsNWidgets(2)); // EmptyView CTA and FAB
  });

  testWidgets('SchedulingScreen renders Holidays tab with upcoming/passed badges', (tester) async {
    await tester.pumpWidget(buildTestWidget(
      slots: sampleSlots,
      holidays: sampleHolidays,
      batches: sampleBatches,
    ));
    await tester.pumpAndSettle();

    // Tap Holidays tab
    await tester.tap(find.text('Holidays'));
    await tester.pumpAndSettle();

    expect(find.text('Diwali Break'), findsOneWidget);
    expect(find.text('Independence Day'), findsOneWidget);
    expect(find.text('UPCOMING'), findsOneWidget);
    expect(find.text('PASSED'), findsOneWidget);
  });
}
