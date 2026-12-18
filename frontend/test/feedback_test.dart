import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/core/widgets/confirm.dart';
import 'package:careerbridge_ai/core/widgets/faq.dart';
import 'package:careerbridge_ai/core/widgets/pill_tabs.dart';
import 'package:careerbridge_ai/core/widgets/skeleton.dart';
import 'package:careerbridge_ai/core/widgets/tooltips.dart';
import 'package:careerbridge_ai/features/admin/critical_alerts.dart';
import 'package:careerbridge_ai/features/jobs/job_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Widget app(Widget child) => MaterialApp(
  theme: buildAppTheme(GlassTokens.paper),
  builder: (context, child) => TooltipOnFocus(child: child!),
  home: Scaffold(body: Center(child: child)),
);

// True when keyboard focus sits on the control that shows label.
bool focusedOn(String label) {
  final element = FocusManager.instance.primaryFocus?.context;
  if (element == null) return false;
  var found = false;
  void walk(Element e) {
    final w = e.widget;
    if (w is Text && w.data == label) found = true;
    e.visitChildElements(walk);
  }

  walk(element as Element);
  return found;
}

Widget opener(
  Future<bool> Function(BuildContext) open,
  void Function(bool) done,
) => app(
  Builder(
    builder: (context) => TextButton(
      onPressed: () async => done(await open(context)),
      child: const Text('open'),
    ),
  ),
);

void main() {
  testWidgets('confirm dialog has a close button, Esc and a result', (
    tester,
  ) async {
    bool? result;
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await confirmAction(
              context,
              title: 'Delete this draft?',
              detail: 'The draft is removed for good.',
              action: 'Delete',
              delete: true,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(ConfirmDialog), findsNothing);
    expect(result, isFalse);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    // The bin plays first, then the dialog closes.
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(ConfirmDialog), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(ConfirmDialog), findsNothing);
    expect(result, isTrue);
  });

  testWidgets('pill tabs pick by tap and arrow keys', (tester) async {
    var value = 'a';
    await tester.pumpWidget(
      app(
        StatefulBuilder(
          builder: (context, setState) => PillTabs<String>(
            tabs: const {'a': 'Board', 'b': 'Table', 'c': 'Chart'},
            value: value,
            onChanged: (v) => setState(() => value = v),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Table'));
    await tester.pumpAndSettle();
    expect(value, 'b');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(value, 'c');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(value, 'a');
  });

  testWidgets('faq keeps several answers open and expands all', (tester) async {
    await tester.pumpWidget(
      app(const SingleChildScrollView(child: Faq(seekerFaq))),
    );
    await tester.tap(find.text(seekerFaq[0].$1));
    await tester.tap(find.text(seekerFaq[1].$1));
    await tester.pumpAndSettle();
    expect(find.text(seekerFaq[0].$2), findsOneWidget);
    expect(find.text(seekerFaq[1].$2), findsOneWidget);
    await tester.tap(find.text('Expand all'));
    await tester.pumpAndSettle();
    for (final (_, answer) in seekerFaq) {
      expect(find.text(answer), findsOneWidget);
    }
    await tester.tap(find.text('Collapse all'));
    await tester.pumpAndSettle();
    expect(find.text(seekerFaq[0].$2), findsNothing);
  });

  testWidgets('skeleton waits a second, then a timed bar after ten', (
    tester,
  ) async {
    await tester.pumpWidget(app(const Skeleton(Bone(width: 100))));
    expect(find.byType(Bone), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(Bone), findsOneWidget);
    await tester.pump(const Duration(seconds: 9));
    expect(find.byType(Bone), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.textContaining('longer than usual'), findsOneWidget);
  });

  testWidgets('keyboard focus shows a tooltip and Esc hides it', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        IconButton(
          tooltip: 'Delete resume',
          onPressed: () {},
          icon: const Icon(Icons.delete_outline),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Delete resume'), findsNothing);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(find.text('Delete resume'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Delete resume'), findsNothing);
  });

  testWidgets('confirm ignores Esc while the bin plays; scrim cancels', (
    tester,
  ) async {
    bool? result;
    await tester.pumpWidget(
      opener(
        (context) => confirmAction(
          context,
          title: 'Delete this draft?',
          detail: 'Gone for good.',
          action: 'Delete',
          delete: true,
        ),
        (v) => result = v,
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(ConfirmDialog), findsOneWidget);
    await tester.pumpAndSettle();
    expect(result, isTrue);

    // A plain confirm has no bin and closes from the scrim.
    await tester.pumpWidget(
      opener(
        (context) => confirmAction(context, title: 'Approve?', detail: 'x'),
        (v) => result = v,
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(CustomPaint), findsWidgets);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(ConfirmDialog), findsNothing);
    expect(result, isFalse);
  });

  testWidgets('confirm with reduced motion closes after a short pause', (
    tester,
  ) async {
    bool? result;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: opener(
          (context) => confirmAction(
            context,
            title: 'Delete?',
            detail: 'x',
            action: 'Delete',
            delete: true,
          ),
          (v) => result = v,
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  testWidgets('pill tab keys move focus with the choice', (tester) async {
    var value = 'a';
    await tester.pumpWidget(
      app(
        StatefulBuilder(
          builder: (context, setState) => PillTabs<String>(
            tabs: const {'a': 'Board', 'b': 'Table', 'c': 'Chart'},
            value: value,
            onChanged: (v) => setState(() => value = v),
          ),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(focusedOn('Board'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(value, 'b');
    expect(focusedOn('Table'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    expect(focusedOn('Board'), isTrue);
  });

  testWidgets('faq arrows wrap and Home/End jump', (tester) async {
    await tester.pumpWidget(
      app(const SingleChildScrollView(child: Faq(seekerFaq))),
    );
    // The first tab focuses the Expand all button.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(focusedOn(seekerFaq.first.$1), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(focusedOn(seekerFaq.last.$1), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(focusedOn(seekerFaq.first.$1), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pump();
    expect(focusedOn(seekerFaq.last.$1), isTrue);
  });

  testWidgets('critical alert details toggle and hide', (tester) async {
    await tester.pumpWidget(
      app(
        const SingleChildScrollView(
          child: CriticalAlerts([
            {
              'id': 1,
              'severity': 'critical',
              'status': 'open',
              'summary': 'Database down',
              'service': 'supabase',
            },
          ]),
        ),
      ),
    );
    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();
    expect(find.text('Hide'), findsOneWidget);
    expect(find.textContaining('Service: supabase'), findsOneWidget);
    await tester.tap(find.byTooltip('Hide this alert'));
    await tester.pumpAndSettle();
    expect(find.text('Show alerts again (1)'), findsOneWidget);
    expect(focusedOn('Show alerts again (1)'), isTrue);
  });

  testWidgets('skeleton sweep stays off with reduced motion', (tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: app(const Skeleton(Bone(width: 100))),
      ),
    );
    await tester.pump(const Duration(milliseconds: 900));
    expect(find.byType(Bone), findsNothing);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(Bone), findsOneWidget);
    expect(find.byType(ShaderMask), findsNothing);
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets('plain confirm returns true; Cancel and Close return false', (
    tester,
  ) async {
    bool? result;
    await tester.pumpWidget(
      opener(
        (context) => confirmAction(context, title: 'Approve?', detail: 'x'),
        (v) => result = v,
      ),
    );
    for (final (tap, want) in [
      (find.text('Confirm'), true),
      (find.text('Cancel'), false),
      (find.byTooltip('Close'), false),
    ]) {
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(tap);
      await tester.pumpAndSettle();
      expect(result, want);
      expect(find.byType(ConfirmDialog), findsNothing);
    }
  });

  testWidgets('disabled pill tabs ignore taps and keys', (tester) async {
    await tester.pumpWidget(
      app(
        const PillTabs<String>(tabs: {'a': 'Board', 'b': 'Table'}, value: 'a'),
      ),
    );
    await tester.tap(find.text('Table'));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('skeleton removed early leaves no timers', (tester) async {
    await tester.pumpWidget(app(const Skeleton(Bone(width: 100))));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpWidget(app(const SizedBox()));
    await tester.pump(const Duration(seconds: 11));
    expect(find.byType(Bone), findsNothing);
  });

  testWidgets('data view shows bones first, the bar on reloads', (
    tester,
  ) async {
    Widget view(bool loading) => app(
      JobDataView(loading: loading, retry: () {}, child: const Text('rows')),
    );
    await tester.pumpWidget(view(true));
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(Bone), findsWidgets);
    await tester.pumpWidget(view(false));
    await tester.pumpWidget(view(true));
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.byType(Bone), findsNothing);
    await tester.pumpWidget(view(false));
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('faq row tap closes an open answer', (tester) async {
    await tester.pumpWidget(
      app(const SingleChildScrollView(child: Faq(seekerFaq))),
    );
    await tester.tap(find.text(seekerFaq[0].$1));
    await tester.pumpAndSettle();
    expect(find.text(seekerFaq[0].$2), findsOneWidget);
    await tester.tap(find.text(seekerFaq[0].$1));
    await tester.pumpAndSettle();
    expect(find.text(seekerFaq[0].$2), findsNothing);
  });

  testWidgets('tooltip and alert row build at night', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(GlassTokens.night),
        home: const Scaffold(
          body: CriticalAlerts([
            {'id': 1, 'severity': 'critical', 'status': 'open'},
          ]),
        ),
      ),
    );
    expect(find.textContaining('Critical alert'), findsOneWidget);
    final theme = Theme.of(tester.element(find.byType(CriticalAlerts)));
    final bubble = theme.tooltipTheme.decoration! as ShapeDecoration;
    expect(bubble.color, GlassTokens.night.row);
  });
}
