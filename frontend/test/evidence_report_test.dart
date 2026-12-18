import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/jobs/evidence_report.dart';
import 'package:careerbridge_ai/features/jobs/job_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map report({int? match = 50}) => {
  'job': 'Data analyst',
  'match': match,
  'skills': [
    {
      'skill': 'SQL',
      'evidence_level': 'documented',
      'proof': 'Wrote SQL reports',
      'source': 'Synthetic Co',
    },
    {
      'skill': 'Dart',
      'evidence_level': 'self_reported',
      'proof': 'Dart',
      'source': 'Skills',
    },
    {
      'skill': 'Python',
      'evidence_level': 'self_reported',
      'proof': 'Python for reports',
    },
    {'skill': 'Rust', 'evidence_level': 'missing', 'proof': null},
  ],
  'summary': 'SQL: documented.',
  'note': 'Evidence report only. The recruiter makes the decision.',
  'candidate_reply': {'reply': 'I used Rust at university.'},
  'private': {'link': 'https://example.test/rust'},
};

Future<void> show(WidgetTester tester, Map data, {double width = 1200}) async {
  tester.view.physicalSize = Size(width, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(GlassTokens.paper),
      home: Scaffold(
        body: SingleChildScrollView(child: EvidenceReport(report: data)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('lists what is missing, or says nothing is', (tester) async {
    await show(tester, report());
    expect(find.text('What is missing'), findsOneWidget);
    expect(find.byKey(const ValueKey('missing-Rust')), findsOneWidget);
    expect(find.byKey(const ValueKey('missing-SQL')), findsNothing);
    final full = report()..['skills'] = [(report()['skills'] as List).first];
    await show(tester, full);
    expect(find.text('Nothing missing: every required skill has some evidence.'), findsOneWidget);
  });
  testWidgets('shows the match bar, the three counts and each skill', (
    tester,
  ) async {
    await show(tester, report());
    expect(find.text('Overall match'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, 0.5);
    for (final (label, value) in [('Strong', '1'), ('Partial', '2'), ('Missing', '1')]) {
      final card = find.ancestor(
        of: find.text(label).first,
        matching: find.byType(Column),
      ).first;
      expect(
        find.descendant(of: card, matching: find.text(value)),
        findsOneWidget,
        reason: label,
      );
    }
    expect(find.text('Wrote SQL reports'), findsOneWidget);
    expect(find.text('No proof found'), findsOneWidget);
    expect(find.text('Where it was found'), findsOneWidget);
    expect(find.text('Evidence report only. The recruiter makes the decision.'), findsOneWidget);
    expect(find.text("Candidate's answer"), findsOneWidget);
    expect(find.text('Link shared: https://example.test/rust'), findsOneWidget);
  });

  testWidgets('says where each proof was found, with Resume when it was not stored', (
    tester,
  ) async {
    await show(tester, report());
    expect(find.text('Synthetic Co'), findsOneWidget);
    expect(find.text('Skills'), findsOneWidget);
    // The Python row has proof but no stored source.
    expect(find.text('Resume'), findsOneWidget);
    expect(find.text('Not found'), findsOneWidget);
  });

  testWidgets('chips are coloured by level and a legend explains them', (
    tester,
  ) async {
    await show(tester, report());
    for (final key in ['verified', 'documented', 'self_reported', 'hypothetical', 'missing']) {
      expect(find.byKey(ValueKey('legend-$key')), findsOneWidget, reason: key);
    }
    Color? background(String label) {
      final chip = find.ancestor(
        of: find.text(label).first,
        matching: find.byType(Container),
      ).first;
      return ((tester.widget<Container>(chip)).decoration as BoxDecoration?)?.color;
    }

    expect(background('Documented'), isNot(background('Self-reported')));
    expect(background('Missing'), isNot(background('Documented')));
    expect(background('Missing'), isNot(background('Self-reported')));
  });

  testWidgets('a close match is shown with its line but still counted as missing', (
    tester,
  ) async {
    final data = {
      ...report(),
      'skills': [
        ...(report()['skills'] as List).take(3),
        {
          'skill': 'Rust',
          'evidence_level': 'missing',
          'proof': null,
          'related': {
            'where': 'Synthetic Co',
            'text': 'Wrote systems code for a robot',
            'similarity': 0.5,
          },
        },
      ],
    };
    await show(tester, data);
    expect(find.text('Missing - close match'), findsOneWidget);
    expect(find.text("'Wrote systems code for a robot'"), findsOneWidget);
    expect(find.text('No proof found'), findsNothing);
    expect(find.byKey(const ValueKey('legend-close')), findsOneWidget);
    expect(
      find.byTooltip('Worded differently in the resume. Check it yourself.'),
      findsOneWidget,
    );
    final missing = find.ancestor(
      of: find.text('Missing').first,
      matching: find.byType(Column),
    ).first;
    expect(find.descendant(of: missing, matching: find.text('1')), findsOneWidget);
  });

  testWidgets('the short close match chip keeps the line in its tooltip', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CloseMatchNote(
            related: {'where': 'Skills', 'text': 'Kept stock records'},
            short: true,
          ),
        ),
      ),
    );
    expect(find.text('Missing - close match'), findsOneWidget);
    expect(find.text("'Kept stock records'"), findsNothing);
    expect(find.byTooltip("$closeMatchHint\n'Kept stock records'"), findsOneWidget);
  });

  testWidgets('without a close match there is no close match legend', (tester) async {
    await show(tester, report());
    expect(find.byKey(const ValueKey('legend-close')), findsNothing);
  });

  testWidgets('without a match the bar is left out', (tester) async {
    await show(tester, report(match: null));
    expect(find.text('Not available'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('summary cards wrap on a narrow screen', (tester) async {
    await show(tester, report(), width: 600);
    expect(tester.takeException(), isNull);
    expect(find.text('Strong'), findsWidgets);
  });
}
