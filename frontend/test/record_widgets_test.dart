import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/core/widgets/record_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> show(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(GlassTokens.paper),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
}

void main() {
  testWidgets(
    'status chips cover every hiring and verification status without icons',
    (tester) async {
      const statuses = [
        'Applied',
        'Under review',
        'Shortlisted',
        'Interview',
        'Offer',
        'Hired',
        'Verified',
        'Live',
        'Rejected',
        'Waiting review',
        'Self reported',
      ];
      await show(
        tester,
        Wrap(
          children: [for (final status in statuses) StatusChip(label: status)],
        ),
      );
      for (final status in statuses) {
        expect(StatusChip.colors.containsKey(status), isTrue, reason: status);
        final box = tester.widget<Container>(
          find.descendant(
            of: find.widgetWithText(StatusChip, status),
            matching: find.byType(Container),
          ),
        );
        expect(
          (box.decoration as BoxDecoration).color,
          StatusChip.colors[status]!.$1,
        );
        expect(
          tester.widget<Text>(find.text(status)).style!.color,
          StatusChip.colors[status]!.$2,
        );
      }
      expect(StatusChip.colors['Rejected'], isNot(StatusChip.colors['Hired']));
      expect(find.byType(Icon), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'stepper cancellation never moves a stage and confirmation moves once',
    (tester) async {
      final moves = <String>[];
      await show(
        tester,
        StageStepper(
          current: 'Applied',
          next: 'Under review',
          onMove: moves.add,
        ),
      );
      await tester.tap(find.text('2 · Under review'));
      await tester.pumpAndSettle();
      expect(moves, isEmpty);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(moves, isEmpty);
      expect(find.widgetWithText(TextButton, '3 · Shortlisted'), findsNothing);
      expect(moves, isEmpty);
      await tester.tap(find.text('2 · Under review'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(moves, ['Under review']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('table shows names and pagination without exposing references', (
    tester,
  ) async {
    await show(
      tester,
      ReviewDataTable(
        headings: const ['Applicant', 'Stage'],
        total: 14,
        rows: const [
          [
            SizedBox(
              width: 220,
              child: NameCell(name: 'Siti Wangi', subtitle: 'Kuching'),
            ),
            StatusChip(label: 'Applied'),
          ],
        ],
      ),
    );
    expect(find.text('Siti Wangi'), findsOneWidget);
    expect(find.text('Kuching'), findsOneWidget);
    expect(find.text('SW'), findsOneWidget);
    expect(find.text('Showing 1–1 of 14'), findsOneWidget);
    expect(find.text('Next'), findsNothing);
    expect(find.text('Previous'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'unavailable actions are hidden and next step has one primary action',
    (tester) async {
      var count = 0;
      await show(
        tester,
        Column(
          children: [
            const AvailableAction(label: 'Unavailable action'),
            NextStepCard(
              sentence: 'Start reviewing this application.',
              action: 'Move to Under review',
              onPressed: () => count++,
            ),
            const KeyFactsGrid(
              facts: {'Industry': 'Software', 'Empty': '', 'Missing': null},
            ),
          ],
        ),
      );
      expect(find.text('Unavailable action'), findsNothing);
      expect(find.byType(FilledButton), findsOneWidget);
      expect(find.text('Empty'), findsNothing);
      expect(find.text('Missing'), findsNothing);
      await tester.tap(find.text('Move to Under review'));
      expect(count, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'notification keeps title body time and unread text accessible at desktop width',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await show(
        tester,
        const NotificationListItem(
          title: 'Evidence report ready',
          body: 'Open the report before the interview.',
          time: '9:40 am',
          kind: 'REP',
          unread: true,
        ),
      );
      expect(find.text('Evidence report ready'), findsOneWidget);
      expect(find.text('9:40 am'), findsOneWidget);
      // Checks what a screen reader walks through, not just finder matches.
      final spoken = tester.semantics
          .simulatedAccessibilityTraversal()
          .map((node) => node.label)
          .toList();
      expect(spoken, contains('Unread'));
      expect(tester.takeException(), isNull);
      // The handle must be gone before the end-of-test checks run.
      semantics.dispose();
    },
  );
}
