import 'dart:convert';

import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/jobs/applications_page.dart';
import 'package:careerbridge_ai/features/seeker/digital_twin_page.dart';
import 'package:careerbridge_ai/features/seeker/fathiyah_parts.dart';
import 'package:careerbridge_ai/features/seeker/mission_page.dart';
import 'package:careerbridge_ai/features/seeker/seeker_api.dart';
import 'package:careerbridge_ai/features/seeker/seeker_support_page.dart';
import 'package:careerbridge_ai/features/testing/testing_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response payload(Object data) => http.Response(jsonEncode(data), 200);

Future<void> show(
  WidgetTester tester,
  Widget page,
  http.Response Function(http.Request) respond, {
  TestingApi? catalog,
  Size size = const Size(1366, 900),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        seekerApiProvider.overrideWithValue(
          SeekerApi(
            MockClient((request) async => respond(request)),
            () => 'session',
          ),
        ),
        if (catalog != null) testingApiProvider.overrideWithValue(catalog),
      ],
      child: MaterialApp(
        theme: buildAppTheme(GlassTokens.paper),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Padding(
              padding: size.width < 760
                  ? const EdgeInsets.all(16)
                  : const EdgeInsets.fromLTRB(272, 24, 40, 24),
              child: page,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> press(WidgetTester tester, Finder finder) async {
  // a focused field may still be scrolling into view, which blocks taps
  await tester.pumpAndSettle();
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'withdrawal can be undone and rejected rows show stored feedback',
    (tester) async {
      var writes = 0;
      final application = {
        'id': 'first',
        'job_title': 'Reporting analyst',
        'company_name': 'Example company',
        'applied_at': '2026-11-18T12:34:00Z',
        'status': 'under_review',
      };
      await show(tester, const ApplicationsPage(), (request) {
        if (request.method == 'POST') {
          expectSync(request.url.path, '/seeker/applications/first/withdraw');
          writes++;
          return payload({'id': 'first', 'status': 'withdrawn'});
        }
        expectSync(request.method, 'GET');
        expectSync(request.url.path, '/seeker/applications');
        return payload([
          application,
          {
            ...application,
            'id': 'second',
            'status': 'rejected',
            'job_title':
                'Database analyst for enterprise reporting and data operations',
            'company_name':
                'Example enterprise reporting and data services company',
            'rejection_reason': 'skills',
            'rejection_advice':
                'Try a short project that shows the requested skills.',
          },
        ]);
      });
      final cards = find.byType(FathiyahCard);
      final summary = List.generate(
        4,
        (index) => tester.getRect(cards.at(index)),
      );
      final table = find.byType(DataTable);
      final viewport = find.ancestor(
        of: table,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is SingleChildScrollView &&
              widget.scrollDirection == Axis.horizontal,
        ),
      );
      expect(
        summary.map((rect) => rect.width),
        everyElement(closeTo(summary.first.width, 0.01)),
      );
      expect(
        summary.map((rect) => rect.height),
        everyElement(summary.first.height),
      );
      expect(summary.first.left, tester.getRect(cards.at(4)).left);
      expect(summary.last.right, tester.getRect(cards.at(4)).right);
      final label = tester.widget<Text>(find.text('Total Applications'));
      expect(label.style?.color, GlassTokens.paper.textSub);
      final number = tester.widget<Text>(
        find.descendant(of: cards.first, matching: find.text('2')),
      );
      expect(number.style?.fontSize, 34);
      expect(number.style?.fontWeight, FontWeight.w700);
      expect(tester.getRect(table).right, tester.getRect(viewport).right);
      expect(
        tester.getRect(find.text('Action')).right,
        lessThan(tester.getRect(viewport).right),
      );
      expect(
        tester.getRect(find.text('Withdraw')).right,
        lessThan(tester.getRect(viewport).right),
      );
      expect(find.text('None'), findsOneWidget);
      expect(find.text('Reason: Skills'), findsOneWidget);
      expect(
        find.text('Try a short project that shows the requested skills.'),
        findsOneWidget,
      );
      final withdraw = find.widgetWithText(OutlinedButton, 'Withdraw');
      expect(withdraw, findsOneWidget);
      await tester.ensureVisible(withdraw);
      await tester.tap(withdraw);
      await tester.pump();
      expect(writes, 0);
      await tester.pump(const Duration(milliseconds: 600));
      expect(withdraw, findsNothing);
      // tapped straight away: settling first would let the countdown run out
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(writes, 0);
      expect(withdraw, findsOneWidget);
      await tester.tap(withdraw);
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      expect(writes, 0);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(writes, 1);
      expect(find.text('Withdrawn'), findsOneWidget);
      expect(find.text('Reporting analyst'), findsOneWidget);
      expect(withdraw, findsNothing);
    },
  );

  testWidgets('roadmap shows actual progress and sends the displayed version', (
    tester,
  ) async {
    var writes = 0;
    List<Map<String, dynamic>> plans() => [
      {
        'id': 'plan',
        'goal': 'Practise SQL',
        'status': 'active',
        'steps_version': 3,
        'steps': [
          {
            'n': 1,
            'task': 'Read a query',
            'status': 'done',
            'due': '2026-11-10',
          },
          {
            'n': 2,
            'task': 'Write a query',
            'status': writes == 1 ? 'done' : 'todo',
            'due': '2026-11-18',
          },
        ],
        'practice': {
          'state': 'ready',
          'skills': [
            {
              'skill': 'SQL',
              'questions': ['How do joins work?'],
              'tip': 'Describe one join you used.',
            },
          ],
        },
      },
    ];
    await show(tester, const MissionPage(), (request) {
      if (request.method == 'POST') {
        expectSync(request.url.path, '/seeker/missions/plan/steps/2/done');
        expectSync(jsonDecode(request.body), {'version': 3});
        writes++;
        return payload(plans().single);
      }
      expectSync(request.method, 'GET');
      expectSync(request.url.path, '/seeker/missions');
      return payload(plans());
    });
    double? progress() => tester
        .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
        .value;
    expect(progress(), 0.5);
    expect(find.text('Week 2'), findsOneWidget);
    expect(find.text('Describe one join you used.'), findsNothing);
    await press(tester, find.text('Show Interview Tip'));
    expect(find.text('Describe one join you used.'), findsOneWidget);
    await press(tester, find.text('Write a query'));
    expect(writes, 1);
    expect(progress(), 1);
  });

  testWidgets(
    'contact validates fields and refreshes previous reports after posting',
    (tester) async {
      Map<String, dynamic>? filed;
      await show(tester, const SeekerSupportPage(), (request) {
        expectSync(request.url.path, '/bug-reports');
        if (request.method == 'POST') {
          expectSync(filed, isNull);
          expectSync(jsonDecode(request.body), {
            'severity': 'medium',
            'subject': 'Resume upload',
            'description': 'The upload stopped.',
          });
          filed = {
            'id': 'report',
            ...jsonDecode(request.body) as Map<String, dynamic>,
            'status': 'open',
            'created_at': '2026-11-18',
          };
          return payload(filed!);
        }
        expectSync(request.method, 'GET');
        return payload([
          ?filed,
          {
            'id': 'previous',
            'subject': 'Profile help',
            'description': 'A field is missing.',
            'status': 'investigating',
            'created_at': '2026-11-17',
            'admin_note': 'We are checking.',
          },
        ]);
      });
      final submit = find.widgetWithText(FilledButton, 'Submit Report');
      await press(tester, submit);
      expect(find.text('Enter a subject.'), findsOneWidget);
      expect(find.text('Enter a message.'), findsOneWidget);
      expect(filed, isNull);
      await tester.enterText(
        find.byType(TextFormField).first,
        ' Resume upload ',
      );
      await tester.enterText(
        find.byType(TextFormField).last,
        'The upload stopped.',
      );
      await press(tester, submit);
      expect(
        find.text('Your report was submitted successfully.'),
        findsOneWidget,
      );
      expect(find.text('Resume upload'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);
      expect(find.text('In progress'), findsOneWidget);
      expect(find.text('Admin response\nWe are checking.'), findsOneWidget);
      expect(find.textContaining('Report ID'), findsNothing);
    },
  );

  testWidgets('twin displays catalog role coverage and both skill groups', (
    tester,
  ) async {
    final catalog = HttpTestingApi(
      'https://catalog.example.test',
      prefix: '/seeker',
      client: MockClient((request) async {
        expectSync(request.method, 'GET');
        expectSync(request.url.path, '/seeker/catalog');
        return payload({
          'fields': [
            {
              'field': 'Data',
              'roles': [
                {'id': 'accounts', 'title': 'Accounts Assistant'},
                {'id': 'analyst', 'title': 'Data Analyst'},
              ],
            },
          ],
          'levels': [
            {'id': 'junior', 'label': 'Junior'},
          ],
        });
      }),
    );
    await show(tester, const DigitalTwinPage(), (request) {
      expectSync(request.method, 'GET');
      if (request.url.path == '/seeker/missions') {
        return payload([
          {'target_role': 'analyst'},
          {'target_role': 'accounts'},
        ]);
      }
      if (request.url.path == '/seeker/profile') {
        return payload({'headline': 'Accounts Assistant'});
      }
      expectSync(request.url.path, '/seeker/twin/analyst');
      return payload({
        'matched': ['SQL', 'Excel'],
        'missing': ['Python'],
      });
    }, catalog: catalog);
    expect(find.text('Data Analyst'), findsOneWidget);
    expect(find.text('Accounts Assistant'), findsNothing);
    expect(find.text('67%'), findsOneWidget);
    expect(find.text('2 out of 3 required skills'), findsOneWidget);
    expect(find.text('SQL'), findsOneWidget);
    expect(find.text('Excel'), findsOneWidget);
    expect(find.text('Python'), findsOneWidget);
    expect(find.text('Learn Python basics'), findsOneWidget);
    expect(find.text('Prepared automatically'), findsOneWidget);
    expect(find.textContaining(RegExp(r'\bAI\b')), findsNothing);
  });

  for (final (target, headline, selected) in [
    ('removed', ' data ANALYST ', 'analyst'),
    ('removed', 'Outside the catalog', null),
    ('Data Analyst', 'Accounts Assistant', 'analyst'),
  ]) {
    testWidgets('twin picks ${selected ?? 'no role'} for headline $headline', (
      tester,
    ) async {
      final catalog = HttpTestingApi(
        'https://catalog.example.test',
        prefix: '/seeker',
        client: MockClient((request) async {
          expectSync(request.url.path, '/seeker/catalog');
          return payload({
            'fields': [
              {
                'field': 'Data',
                'roles': [
                  {'id': 'accounts', 'title': 'Accounts Assistant'},
                  {'id': 'analyst', 'title': 'Data Analyst'},
                ],
              },
            ],
            'levels': <Object>[],
          });
        }),
      );
      final coverageReads = <String>[];
      await show(tester, const DigitalTwinPage(), (request) {
        switch (request.url.path) {
          case '/seeker/missions':
            return payload([
              {'target_role': target},
              {'target_role': 'accounts'},
            ]);
          case '/seeker/profile':
            return payload({'headline': headline});
          default:
            expectSync(request.url.path, '/seeker/twin/$selected');
            coverageReads.add(request.url.path);
            return payload({
              'matched': ['SQL'],
              'missing': <String>[],
            });
        }
      }, catalog: catalog);
      if (selected == null) {
        expect(find.text('Choose a target job'), findsOneWidget);
        expect(find.text('Your Skill Coverage'), findsNothing);
        expect(coverageReads, isEmpty);
      } else {
        expect(find.text('Data Analyst'), findsOneWidget);
        expect(find.text('Your Skill Coverage'), findsOneWidget);
        expect(coverageReads, ['/seeker/twin/analyst']);
      }
    });
  }

  testWidgets('application counts sit two by two on a phone', (tester) async {
    await show(
      tester,
      const ApplicationsPage(),
      (_) => payload([
        {
          'id': 'first',
          'job_title': 'Reporting analyst',
          'company_name': 'Example company',
          'applied_at': '2026-11-18T12:34:00Z',
          'status': 'under_review',
        },
      ]),
      size: const Size(390, 844),
    );
    final total = tester.getRect(find.text('Total Applications'));
    final review = tester.getRect(find.text('Under Review'));
    final interview = tester.getRect(find.text('Interview'));
    expect(review.top, total.top);
    expect(interview.top, greaterThan(total.bottom));
    // each tile gets half the phone instead of a quarter
    final tile = tester.getRect(find.byType(FathiyahCard).first);
    expect(tile.width, greaterThan(150));
    expect(tester.takeException(), isNull);
  });
}
