import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/jobs/status_timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leak_tracker_flutter_testing/leak_tracker_flutter_testing.dart';

Widget _app(List<Map> history, {bool still = false}) => MaterialApp(
  theme: buildAppTheme(GlassTokens.paper),
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: still),
    child: Scaffold(body: StatusTimeline(history: history)),
  ),
);

final _leaks = LeakTesting.settings.withTrackedAll().withIgnored(
  createdByTestHelpers: true,
);

final _history = [
  {'to_status': 'applied', 'changed_at': '2026-12-02T09:00:00Z'},
  {'to_status': 'shortlisted', 'changed_at': '2026-12-05T09:00:00Z'},
  {'to_status': 'interview', 'changed_at': '2026-12-11T09:00:00Z'},
];

void main() {
  testWidgets(
    'timeline shows every status and stops drawing by itself',
    experimentalLeakTesting: _leaks,
    (tester) async {
      await tester.pumpWidget(_app(_history));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
      for (final label in ['Applied', 'Shortlisted', 'Interview']) {
        expect(find.text(label), findsOneWidget);
      }
    },
  );

  testWidgets('less motion shows the end at once', (tester) async {
    await tester.pumpWidget(_app(_history, still: true));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(find.text('Interview'), findsOneWidget);
  });

  testWidgets('empty history draws nothing', (tester) async {
    await tester.pumpWidget(_app([]));
    expect(await tester.pumpAndSettle(), 1);
    expect(
      find.descendant(
        of: find.byType(StatusTimeline),
        matching: find.byType(CustomPaint),
      ),
      findsNothing,
    );
  });

  testWidgets(
    'leaving early disposes cleanly',
    experimentalLeakTesting: _leaks,
    (tester) async {
      await tester.pumpWidget(_app(_history));
      await tester.pump(const Duration(milliseconds: 300));
      // a different tree, so the timeline is really thrown away mid-draw
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('large text grows the rows instead of clipping', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(GlassTokens.paper),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            // the page scrolls, so only the width is tight here
            body: SingleChildScrollView(
              child: SizedBox(
                width: 260,
                child: StatusTimeline(history: _history),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
