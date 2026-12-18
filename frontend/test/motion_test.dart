import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/core/widgets/motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leak_tracker_flutter_testing/leak_tracker_flutter_testing.dart';

Widget _app(Widget child, {bool still = false}) => MaterialApp(
  theme: buildAppTheme(GlassTokens.paper),
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: still),
    child: Scaffold(body: Center(child: child)),
  ),
);

// Fails the test if a controller is never disposed.
final _leaks = LeakTesting.settings.withTrackedAll().withIgnored(
  createdByTestHelpers: true,
);

void main() {
  testWidgets(
    'count up ends on the real number',
    experimentalLeakTesting: _leaks,
    (tester) async {
      await tester.pumpWidget(_app(const CountUp('82%')));
      expect(find.text('0%'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('82%'), findsOneWidget);
      expect(find.bySemanticsLabel('82%'), findsOneWidget);
    },
  );

  testWidgets('count up leaves words alone', (tester) async {
    await tester.pumpWidget(_app(const CountUp('RM 3,200')));
    expect(find.text('RM 3,200'), findsOneWidget);
  });

  testWidgets('less motion shows the end at once', (tester) async {
    await tester.pumpWidget(
      _app(
        const Column(children: [CountUp('40'), ScoreRing(score: 66)]),
        still: true,
      ),
    );
    await tester.pump();
    expect(find.text('40'), findsOneWidget);
    expect(find.text('66%'), findsOneWidget);
  });

  testWidgets('less motion: glow stays still and rows show at once', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const Column(
          children: [
            GlowBorder(child: Text('best')),
            FadeSlideIn(index: 3, child: Text('row')),
          ],
        ),
        still: true,
      ),
    );
    await tester.pump();
    final fade = tester.widget<FadeTransition>(
      find.descendant(
        of: find.byType(FadeSlideIn),
        matching: find.byType(FadeTransition),
      ),
    );
    expect(fade.opacity.value, 1);
    // Settles at once; a spinning glow would keep scheduling frames.
    expect(await tester.pumpAndSettle(), 1);
  });

  testWidgets('ring sweeps to the score', experimentalLeakTesting: _leaks, (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(const ScoreRing(score: 91, caption: 'Strong match')),
    );
    await tester.pumpAndSettle();
    expect(find.text('91%'), findsOneWidget);
    expect(find.bySemanticsLabel('91%, Strong match'), findsOneWidget);
  });

  testWidgets(
    'rows fade in, only the first screenful moves',
    experimentalLeakTesting: _leaks,
    (tester) async {
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              for (final i in [0, 3, 20])
                FadeSlideIn(index: i, child: Text('row $i')),
            ],
          ),
        ),
      );
      final moving = find.descendant(
        of: find.byType(FadeSlideIn),
        matching: find.byType(FadeTransition),
      );
      expect(moving, findsNWidgets(2));
      await tester.pumpAndSettle();
      expect(find.text('row 3'), findsOneWidget);
    },
  );

  testWidgets(
    'glow stops by itself so nothing repaints forever',
    experimentalLeakTesting: _leaks,
    (tester) async {
      await tester.pumpWidget(
        _app(const GlowBorder(child: Text('Best match'))),
      );
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(tester.binding.hasScheduledFrame, isFalse);
    },
  );

  testWidgets(
    'spring hover still lets taps through',
    experimentalLeakTesting: _leaks,
    (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        _app(
          SpringHover(
            child: TextButton(
              onPressed: () => taps++,
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(taps, 1);
    },
  );

  testWidgets(
    'pages leaving early dispose cleanly',
    experimentalLeakTesting: _leaks,
    (tester) async {
      await tester.pumpWidget(
        _app(
          const Column(
            children: [
              ScoreRing(score: 50),
              FadeSlideIn(index: 2, child: Text('x')),
              GlowBorder(child: Text('y')),
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpWidget(_app(const SizedBox()));
      // The leak tracker fails this if anything was left undisposed.
      await tester.pumpAndSettle();
    },
  );
}
