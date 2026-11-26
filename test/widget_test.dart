import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ryubreedacedemia/main.dart';

void main() {
  testWidgets('RyuBreed Academia app smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: RyuBreedAcademiaApp(),
      ),
    );
    await tester.pump();

    // Verify initial loading shell renders brand text, then SplashScreen appears
    expect(find.textContaining('RyuBreed Academia'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('RyuBreed Academia'), findsOneWidget);

    // Fast-forward past splash timer to reach Login Screen
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    // Verify Login Screen is displayed
    expect(find.text('Institute Login'), findsOneWidget);
  });
}
