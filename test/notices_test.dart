import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ryubreedacedemia/state/app_state.dart';
import 'package:ryubreedacedemia/providers/app_providers.dart';
import 'package:ryubreedacedemia/providers/academics_provider.dart';
import 'package:ryubreedacedemia/providers/batches_provider.dart';
import 'package:ryubreedacedemia/features/notices/presentation/notices_screen.dart';
import 'package:ryubreedacedemia/core/ui/empty_view.dart';
import 'package:ryubreedacedemia/theme/app_theme.dart';

class FakeNoticesNotifier extends NoticesNotifier {
  final List<NoticeModel> initialList;
  FakeNoticesNotifier([this.initialList = const []]);

  @override
  Future<List<NoticeModel>> build() async => List.from(initialList);

  @override
  Future<void> refresh() async {
    state = AsyncValue.data(List.from(initialList));
  }

  @override
  Future<void> addNotice(NoticeModel notice) async {
    final current = List<NoticeModel>.from(state.value ?? []);
    state = AsyncValue.data([notice, ...current]);
  }

  @override
  Future<void> updateNotice(NoticeModel notice) async {
    final current = List<NoticeModel>.from(state.value ?? []);
    final index = current.indexWhere((n) => n.id == notice.id);
    if (index != -1) {
      current[index] = notice;
      state = AsyncValue.data(current);
    }
  }

  @override
  Future<void> deleteNotice(String id) async {
    final current = List<NoticeModel>.from(state.value ?? []);
    current.removeWhere((n) => n.id == id);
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
      name: 'Grade 10 Physics',
      subject: 'Physics',
      time: '04:00 PM',
      room: 'Room 101',
      capacity: 30,
      enrolled: 25,
      teacher: 'Dr. Bose',
      badgeColor: AppColors.accent,
    ),
  ];

  final sampleNotices = [
    NoticeModel(
      id: 'n1',
      title: 'Parent-Teacher Meeting on Saturday',
      message: 'All parents are requested to attend the term review meeting from 10 AM to 1 PM.',
      date: '2026-10-14',
      target: 'all',
      isUrgent: false,
      type: 'announcement',
      attachments: [],
      isPublished: true,
      readBy: {'s1': DateTime.now(), 's2': DateTime.now()},
    ),
    NoticeModel(
      id: 'n2',
      title: 'Emergency Weather Holiday Notice',
      message: 'Classes are suspended today due to heavy thunderstorm warnings.',
      date: '2026-10-15',
      target: 'all',
      isUrgent: true,
      type: 'important',
      attachments: [],
      isPublished: true,
      readBy: {},
    ),
    NoticeModel(
      id: 'n3',
      title: 'Physics Lab Extra Session',
      message: 'Special practical session on Optics will be conducted on Sunday at 9 AM.',
      date: '2026-10-16',
      target: 'batch:Grade 10 Physics',
      isUrgent: false,
      type: 'circular',
      attachments: [],
      isPublished: true,
      readBy: {},
    ),
  ];

  Widget buildTestableWidget({
    List<BatchModel> batches = const [],
    List<NoticeModel> notices = const [],
  }) {
    return ProviderScope(
      overrides: [
        batchesProvider.overrideWith(() => FakeBatchesNotifier(batches)),
        noticesProvider.overrideWith(() => FakeNoticesNotifier(notices)),
      ],
      child: const MaterialApp(
        home: NoticesScreen(),
      ),
    );
  }

  testWidgets('NoticesScreen renders search bar, filter chips, feed, and Broadcast FAB', (tester) async {
    await tester.pumpWidget(buildTestableWidget(
      batches: sampleBatches,
      notices: sampleNotices,
    ));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('All Notices'), findsOneWidget);
    expect(find.text('Common Notices'), findsOneWidget);
    expect(find.text('Urgent Only'), findsOneWidget);
    expect(find.text('Grade 10 Physics'), findsOneWidget);
    expect(find.text('Broadcast'), findsOneWidget);
  });

  testWidgets('Notice cards display titles, message content, and badges', (tester) async {
    await tester.pumpWidget(buildTestableWidget(
      batches: sampleBatches,
      notices: sampleNotices,
    ));
    await tester.pumpAndSettle();

    expect(find.text('Parent-Teacher Meeting on Saturday'), findsOneWidget);
    expect(find.text('Emergency Weather Holiday Notice'), findsOneWidget);
    expect(find.text('Physics Lab Extra Session'), findsOneWidget);
    expect(find.text('URGENT'), findsOneWidget);
    expect(find.text('2 read'), findsOneWidget);
  });

  testWidgets('Filtering by "Urgent Only" shows only urgent notices', (tester) async {
    await tester.pumpWidget(buildTestableWidget(
      batches: sampleBatches,
      notices: sampleNotices,
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Urgent Only'));
    await tester.pumpAndSettle();

    expect(find.text('Emergency Weather Holiday Notice'), findsOneWidget);
    expect(find.text('Parent-Teacher Meeting on Saturday'), findsNothing);
    expect(find.text('Physics Lab Extra Session'), findsNothing);
  });

  testWidgets('Filtering by batch chip isolates batch-specific notices and does not leak institute-wide notices', (tester) async {
    await tester.pumpWidget(buildTestableWidget(
      batches: sampleBatches,
      notices: sampleNotices,
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Grade 10 Physics'));
    await tester.pumpAndSettle();

    // BUG-06: Batch tab must strictly display notices targeting that batch
    expect(find.text('Physics Lab Extra Session'), findsOneWidget);
    expect(find.text('Parent-Teacher Meeting on Saturday'), findsNothing);
    expect(find.text('Emergency Weather Holiday Notice'), findsNothing);
  });

  testWidgets('Filtering by "Common Notices" shows institute-wide notices only', (tester) async {
    await tester.pumpWidget(buildTestableWidget(
      batches: sampleBatches,
      notices: sampleNotices,
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Common Notices'));
    await tester.pumpAndSettle();

    // BUG-06: Common Notices tab must display target='all' notices
    expect(find.text('Parent-Teacher Meeting on Saturday'), findsOneWidget);
    expect(find.text('Emergency Weather Holiday Notice'), findsOneWidget);
    expect(find.text('Physics Lab Extra Session'), findsNothing);
  });

  testWidgets('Searching by text filters notice feed dynamically', (tester) async {
    await tester.pumpWidget(buildTestableWidget(
      batches: sampleBatches,
      notices: sampleNotices,
    ));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Optics');
    await tester.pumpAndSettle();

    expect(find.text('Physics Lab Extra Session'), findsOneWidget);
    expect(find.text('Parent-Teacher Meeting on Saturday'), findsNothing);
    expect(find.text('Emergency Weather Holiday Notice'), findsNothing);
  });

  testWidgets('Empty state renders cleanly with CTA when no notices match', (tester) async {
    await tester.pumpWidget(buildTestableWidget(
      batches: sampleBatches,
      notices: [],
    ));
    await tester.pumpAndSettle();

    expect(find.byType(EmptyView), findsOneWidget);
    expect(find.text('No Notices Found'), findsOneWidget);
    expect(find.text('Broadcast Notice'), findsOneWidget);
  });
}
