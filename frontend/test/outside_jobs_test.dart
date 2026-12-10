import 'dart:convert';

import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/jobs/jobs_api.dart';
import 'package:careerbridge_ai/features/jobs/outside_jobs.dart';
import 'package:careerbridge_ai/features/seeker/seeker_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const rows = [
  {
    'id': '70000000-0000-4000-8000-000000000001',
    'source': 'jooble',
    'url': 'https://jooble.org/desc/1',
    'title': 'Data Analyst',
    'company': 'Fictional Sdn Bhd',
    'location': 'Kuala Lumpur',
    'snippet': 'Build dashboards with SQL.',
    'estimated_match': 50,
  },
  {
    'id': '70000000-0000-4000-8000-000000000002',
    'source': 'jooble',
    'url': 'https://jooble.org/desc/2',
    'title': 'Chef',
    'company': null,
    'location': null,
    'snippet': null,
    'estimated_match': null,
  },
];

Future<(List<http.Request>, List<String>)> pump(
  WidgetTester tester, {
  int status = 200,
  List<Map<String, Object?>> body = rows,
}) async {
  tester.view.physicalSize = const Size(1400, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final seen = <http.Request>[];
  final opened = <String>[];
  final client = MockClient((request) async {
    seen.add(request);
    return http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );
  });
  addTearDown(client.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        jobsApiProvider.overrideWithValue(
          JobsApi(SeekerApi(client, () => UniqueKey().toString())),
        ),
        openLinkProvider.overrideWithValue((url) async => opened.add(url)),
      ],
      child: MaterialApp(
        theme: buildAppTheme(GlassTokens.paper),
        home: const Scaffold(body: SingleChildScrollView(child: OutsideJobs())),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (seen, opened);
}

void main() {
  testWidgets('outside jobs are labelled and link out', (tester) async {
    final (seen, opened) = await pump(tester);
    expect(seen.single.url.path, '/seeker/external-jobs');
    expect(seen.single.headers['Authorization'], isNotEmpty);
    expect(find.text('From Jooble'), findsNWidgets(2));
    expect(find.text('Estimated match 50%'), findsOneWidget);
    expect(find.text('Estimated match unavailable'), findsOneWidget);
    expect(
      find.text('Company not stated • Location not stated'),
      findsOneWidget,
    );
    expect(find.text('Apply'), findsNothing);
    await tester.tap(find.text('Open on Jooble').first);
    expect(opened, ['https://jooble.org/desc/1']);
  });

  testWidgets('outside jobs show an empty state', (tester) async {
    await pump(tester, body: []);
    expect(
      find.text('No outside jobs right now. Check again tomorrow.'),
      findsOneWidget,
    );
  });

  testWidgets('a failed load can be retried', (tester) async {
    final (seen, _) = await pump(tester, status: 503);
    expect(
      find.text('Outside jobs are unavailable. Please try again.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(seen, hasLength(2));
  });
}
