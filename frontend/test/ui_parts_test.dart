import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/jobs/job_widgets.dart';
import 'package:careerbridge_ai/core/widgets/glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

double contrast(Color a, Color b) {
  final first = a.computeLuminance();
  final second = b.computeLuminance();
  return ((first > second ? first : second) + .05) /
      ((first > second ? second : first) + .05);
}

void main() {
  testWidgets('card tiles paint on their own material surface', (tester) async {
    var taps = 0;
    for (final tokens in [GlassTokens.paper, GlassTokens.night]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(tokens),
          home: Scaffold(
            body: GlassCard(
              child: ListTile(
                title: const Text('Open record'),
                onTap: () => taps++,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Open record'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    expect(taps, 2);
  });

  testWidgets('failed first read keeps the header retry available', (
    tester,
  ) async {
    var retries = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: JobDataView(
            loading: false,
            error: 'Unavailable',
            retry: () {},
            header: TextButton(
              onPressed: () => retries++,
              child: const Text('Check server'),
            ),
            child: const Text('Undated success'),
          ),
        ),
      ),
    );
    expect(find.text('Unavailable'), findsOneWidget);
    expect(find.text('Not refreshed.'), findsOneWidget);
    expect(find.text('Undated success'), findsNothing);
    await tester.tap(find.text('Check server'));
    expect(retries, 1);
  });

  testWidgets('failed refresh dates retained data and blocks stale actions', (
    tester,
  ) async {
    var loading = true;
    String? error;
    var actions = 0;
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(GlassTokens.paper),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return JobDataView(
                loading: loading,
                error: error,
                retry: () {},
                child: TextButton(
                  onPressed: () => actions++,
                  child: const Text('Saved information'),
                ),
              );
            },
          ),
        ),
      ),
    );
    update(() => loading = false);
    await tester.pump();
    await tester.tap(find.text('Saved information'));
    expect(actions, 1);
    update(() {
      loading = true;
    });
    await tester.pump();
    update(() {
      loading = false;
      error = 'Unavailable';
    });
    await tester.pump();
    expect(find.textContaining('Not refreshed.'), findsOneWidget);
    expect(find.textContaining('Last successful refresh:'), findsOneWidget);
    expect(find.text('Saved information'), findsOneWidget);
    expect(
      tester.widget<AbsorbPointer>(find.byType(AbsorbPointer).last).absorbing,
      isTrue,
    );
  });

  testWidgets('first failed load hides undated content', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(GlassTokens.paper),
        home: Scaffold(
          body: JobDataView(
            loading: false,
            error: 'Unavailable',
            retry: () {},
            child: const Text('Undated success'),
          ),
        ),
      ),
    );
    expect(find.text('Undated success'), findsNothing);
    expect(find.textContaining('Not refreshed.'), findsOneWidget);
  });

  testWidgets('keyboard reaches enabled actions at enlarged text', (
    tester,
  ) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    var actions = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(GlassTokens.paper),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: Column(
              children: [
                const OutlinedButton(
                  onPressed: null,
                  child: Text('Unavailable action'),
                ),
                OutlinedButton(
                  focusNode: focus,
                  onPressed: () => actions++,
                  child: const Text('View evidence'),
                ),
                statusChip('interview'),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(actions, 1);
    expect(find.text('Interview'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('paper surfaces preserve readable body and status contrast', () {
    const tokens = GlassTokens.paper;
    expect(contrast(tokens.text, tokens.text), lessThan(4.5));
    for (final pair in [
      (tokens.text, tokens.card),
      (tokens.textSub, tokens.card),
      (tokens.textFaint, tokens.row),
      (tokens.inkText, tokens.ink),
      (tokens.success, tokens.successSoft),
      (tokens.warning, tokens.card),
    ]) {
      expect(contrast(pair.$1, pair.$2), greaterThanOrEqualTo(4.5));
    }
  });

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
