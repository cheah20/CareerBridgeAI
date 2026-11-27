import 'dart:convert';

import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/jobs/applications_page.dart';
import 'package:careerbridge_ai/features/seeker/digital_twin_page.dart';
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
}) async {
  tester.view.physicalSize = const Size(1280, 900);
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
            child: Padding(padding: const EdgeInsets.all(24), child: page),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> press(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'withdrawal confirms once and rejected rows show stored feedback',
    (tester) async {
      var writes = 0;
      final application = {
        'id': 'first',
        'job_title': 'Reporting analyst',
        'company_name': 'Example company',
        'applied_at': '2026-11-18',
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
            'job_title': 'Database analyst',
            'rejection_reason': 'skills',
            'rejection_advice':
                'Try a short project that shows the requested skills.',
          },
        ]);
      });
      expect(find.text('Reason: Skills'), findsOneWidget);
      expect(
        find.text('Try a short project that shows the requested skills.'),
        findsOneWidget,
      );
      final withdraw = find.widgetWithText(OutlinedButton, 'Withdraw');
      expect(withdraw, findsOneWidget);
      await press(tester, withdraw);
      expect(writes, 0);
      await press(tester, find.text('Cancel'));
      expect(writes, 0);
      await press(tester, withdraw);
      await press(tester, find.text('Confirm'));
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
      expectSync(request.url.path, '/seeker/twin/analyst');
      return payload({
        'matched': ['SQL', 'Excel'],
        'missing': ['Python'],
      });
    }, catalog: catalog);
    expect(find.text('Data Analyst'), findsOneWidget);
    expect(find.text('67%'), findsOneWidget);
    expect(find.text('2 out of 3 required skills'), findsOneWidget);
    expect(find.text('SQL'), findsOneWidget);
    expect(find.text('Excel'), findsOneWidget);
    expect(find.text('Python'), findsOneWidget);
    expect(find.text('Learn Python basics'), findsOneWidget);
    expect(find.text('Prepared automatically'), findsOneWidget);
    expect(find.textContaining(RegExp(r'\bAI\b')), findsNothing);
  });
}
