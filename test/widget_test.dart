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

    // Verify RyuBreed brand is present on Splash Screen
    expect(find.text('RyuBreed'), findsOneWidget);

    // Fast-forward past splash timer to reach Login Screen
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    // Verify Login Screen is displayed
    expect(find.text('Institute Portal'), findsOneWidget);
  });
}
