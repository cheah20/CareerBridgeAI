import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/jobs/job_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double contrast(Color a, Color b) {
  final first = a.computeLuminance();
  final second = b.computeLuminance();
  return ((first > second ? first : second) + .05) /
      ((first > second ? second : first) + .05);
}

void main() {
  testWidgets('glass tokens support plain themes and preserve extensions', (
    tester,
  ) async {
    final custom = GlassTokens.paper.lerp(GlassTokens.night, 0.25);
    for (final entry in [
      (ThemeData.light(), GlassTokens.paper),
      (ThemeData.dark(), GlassTokens.night),
      (ThemeData.light().copyWith(extensions: [custom]), custom),
      (buildAppTheme(GlassTokens.night), GlassTokens.night),
    ]) {
      GlassTokens? resolved;
      await tester.pumpWidget(
        MaterialApp(
          theme: entry.$1,
          home: Builder(
            builder: (context) {
              resolved = GlassTokens.of(context);
              return Scaffold(body: statusChip('applied'));
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(resolved, same(entry.$2));
      expect(find.text('Applied'), findsOneWidget);
    }
  });
  test('timestamps use viewer time and date-only values keep their day', () {
    final instant = DateTime.parse('2026-11-12T12:59:23.123456Z');
    DateTime malaysia(DateTime date) =>
        date.toUtc().add(const Duration(hours: 8));
    DateTime west(DateTime date) =>
        date.toUtc().subtract(const Duration(hours: 8));
    expect(
      displayDate(instant.toIso8601String(), localize: malaysia),
      '12 Nov 2026, 8:59 pm',
    );
    expect(
      displayDate(instant.toIso8601String(), localize: west),
      '12 Nov 2026, 4:59 am',
    );
    for (final zone in [malaysia, west]) {
      expect(displayDate('2026-11-12', localize: zone), '12 Nov 2026');
    }
    expect(displayDate(null), 'Not recorded');
    expect(displayDate('invalid'), 'Date unavailable');
    expect(displayDate('2026-02-30'), 'Date unavailable');
    expect(
      displayDate('2026-11-12T23:59:00Z', localize: malaysia),
      '13 Nov 2026, 7:59 am',
    );
    expect(
      displayDate('2026-11-12T23:59:00Z', localize: west),
      '12 Nov 2026, 3:59 pm',
    );
  });
  test('popup item and tooltip resolved text passes contrast', () {
    expect(contrast(Colors.grey, Colors.grey), lessThan(4.5));
    for (final tokens in [GlassTokens.paper, GlassTokens.night]) {
      final theme = buildAppTheme(tokens);
      final menu = theme.popupMenuTheme;
      for (final states in <Set<WidgetState>>[
        {},
        {WidgetState.focused},
        {WidgetState.selected},
        {WidgetState.disabled},
      ]) {
        final text = menu.labelTextStyle!.resolve(states)!;
        expect(contrast(text.color!, menu.color!), greaterThanOrEqualTo(4.5));
      }
      expect(
        contrast(theme.tooltipTheme.textStyle!.color!, tokens.focusCard),
        greaterThanOrEqualTo(4.5),
      );
    }
  });
  testWidgets('unknown status is unavailable and missing facts stay explicit', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(GlassTokens.paper),
        home: Scaffold(
          body: Column(
            children: [
              statusChip('unknown'),
              const FactsCard(facts: {'Location': null}),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Status unavailable'), findsOneWidget);
    expect(find.text('Applied'), findsNothing);
    expect(find.text('Location: Not provided'), findsOneWidget);
  });
}
