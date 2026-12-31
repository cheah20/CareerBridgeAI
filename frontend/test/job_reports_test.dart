import 'dart:convert';

import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/admin/reported_jobs_page.dart';
import 'package:careerbridge_ai/features/jobs/job_report.dart';
import 'package:careerbridge_ai/features/seeker/seeker_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

final reported = {
  'id': 'j1',
  'title': 'Easy Online Job',
  'company_name': 'Demo Co',
  'risk': 'high',
  'report_count': 2,
  'reasons': {'asks_for_money': 2},
  'notes': ['They wanted RM50 first'],
  'signals': ['Applicants may be asked to pay a fee or buy a starter kit.'],
};

Future<List<http.Request>> pump(
  WidgetTester tester,
  http.Response Function(http.Request) answer,
  Widget child,
) async {
  final seen = <http.Request>[];
  tester.view.physicalSize = const Size(1280, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final client = MockClient((request) async {
    seen.add(request);
    return answer(request);
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        seekerApiProvider.overrideWithValue(SeekerApi(client, () => 'token')),
      ],
      child: MaterialApp(
        theme: buildAppTheme(GlassTokens.paper),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Padding(padding: const EdgeInsets.all(24), child: child),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return seen;
}

void main() {
  testWidgets('report dialog needs a reason and sends the note', (
    tester,
  ) async {
    Map<String, dynamic>? body;
    await pump(
      tester,
      (_) => json([]),
      Builder(
        builder: (context) => TextButton(
          onPressed: () async =>
              body = await askJobReport(context, {'title': 'Sales Assistant'}),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Report Sales Assistant'), findsOneWidget);
    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();
    expect(body, isNull, reason: 'no reason chosen yet');
    await tester.tap(find.byKey(const Key('reason-asks_for_money')));
    await tester.enterText(
      find.byKey(const Key('report-note')),
      ' wants RM50 ',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();
    expect(body, {'reason': 'asks_for_money', 'note': 'wants RM50'});
  });

  testWidgets('admin sees risk, reasons and takes a job down with a note', (
    tester,
  ) async {
    var taken = false;
    final seen = await pump(tester, (request) {
      if (request.method == 'POST') {
        taken = true;
        return json({'id': 'j1', 'status': 'rejected'});
      }
      return json(taken ? [] : [reported]);
    }, const ReportedJobsPage());
    expect(seen.first.url.path, '/admin/job-reports');
    expect(seen.first.url.queryParameters['view'], 'open');
    expect(find.text('High risk'), findsOneWidget);
    expect(find.text('2 reports'), findsOneWidget);
    expect(
      find.text('• ${reportReasons['asks_for_money']} (2)'),
      findsOneWidget,
    );
    expect(find.text('“They wanted RM50 first”'), findsOneWidget);
    await tester.tap(find.text('Take down'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).first,
      'Asks applicants to pay a fee.',
    );
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    final post = seen.firstWhere((r) => r.method == 'POST');
    expect(post.url.path, '/admin/jobs/j1/take-down');
    expect(jsonDecode(post.body), {'note': 'Asks applicants to pay a fee.'});
    expect(find.textContaining('was taken down'), findsOneWidget);
    expect(find.text('No open reports. Nice and quiet.'), findsOneWidget);
  });

  testWidgets('taken down tab lists jobs with a restore button', (
    tester,
  ) async {
    final seen = await pump(
      tester,
      (request) => request.url.queryParameters['view'] == 'taken_down'
          ? json([
              {
                'id': 'j2',
                'title': 'Data Clerk',
                'company_name': 'Demo Co',
                'review_note': 'Fake company details.',
                'taken_down_at': '2026-12-31T03:00:00Z',
              },
            ])
          : json([]),
      const ReportedJobsPage(),
    );
    await tester.tap(find.text('Taken down'));
    await tester.pumpAndSettle();
    expect(seen.last.url.queryParameters['view'], 'taken_down');
    expect(find.text('Reason: Fake company details.'), findsOneWidget);
    expect(find.text('Restore'), findsOneWidget);
  });
}
