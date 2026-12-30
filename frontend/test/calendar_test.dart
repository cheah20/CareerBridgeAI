import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/core/widgets/calendar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.now();
final today = DateTime(now.year, now.month, now.day);

Key dayKey(DateTime d) => Key('day-${d.year}-${d.month}-${d.day}');

Future<void> openCalendar(
  WidgetTester tester,
  void Function(DateTime?) onPick, {
  bool still = false,
  DateTime? initial,
  GlassTokens tokens = GlassTokens.paper,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(tokens),
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () async => onPick(
              await pickCalendarDay(
                context,
                initial: initial,
                first: today,
                last: today.add(const Duration(days: 60)),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('past days and earlier months cannot be picked', (tester) async {
    await openCalendar(tester, (_) {});
    final back = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.chevron_left),
    );
    expect(back.onPressed, isNull);
    if (today.day > 1) {
      await tester.tap(
        find.byKey(dayKey(today.subtract(const Duration(days: 1)))),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CalendarCard), findsOneWidget);
    }
  });

  testWidgets('tapping a day returns it with reduced motion', (tester) async {
    DateTime? picked;
    await openCalendar(tester, (d) => picked = d, still: true);
    await tester.tap(find.byKey(dayKey(today)));
    await tester.pumpAndSettle();
    expect(picked, today);
    expect(find.byType(CalendarCard), findsNothing);
  });

  testWidgets('arrow keys move the day and enter picks it', (tester) async {
    DateTime? picked;
    await openCalendar(
      tester,
      (d) => picked = d,
      initial: today,
      tokens: GlassTokens.night,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    // The dialog waits for the circle to land before closing.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(picked, DateTime(today.year, today.month, today.day + 8));
  });
}
