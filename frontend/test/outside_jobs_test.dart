import 'dart:convert';

import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/jobs/job_browse_page.dart';
import 'package:careerbridge_ai/features/jobs/jobs_api.dart';
import 'package:careerbridge_ai/features/jobs/outside_jobs.dart';
import 'package:careerbridge_ai/features/seeker/seeker_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const ours = {
  'id': '20000000-0000-4000-8000-000000000001',
  'company_id': '10000000-0000-4000-8000-000000000001',
  'company_name': 'Example company',
  'source': 'careerbridge',
  'title': 'Sample engineer',
  'location': 'Kuala Lumpur',
  'work_type': 'full_time',
  'work_mode': 'hybrid',
  'experience_level': 'junior',
  'required_skills': ['Dart', 'SQL'],
  'matched_skills': ['Dart'],
  'missing_skills': ['SQL'],
  'coverage': .5,
  'status': 'published',
};

const outside = [
  {
    'id': '70000000-0000-4000-8000-000000000001',
    'source': 'jooble',
    'url': 'https://jooble.org/desc/1',
    'title': 'Data Analyst',
    'company': 'Fictional Sdn Bhd',
    'location': 'Kuala Lumpur',
    'snippet': 'Build dashboards with SQL.',
    'salary': 'RM 4,000',
    'posted_at': null,
  },
  {
    'id': '70000000-0000-4000-8000-000000000002',
    'source': 'jooble',
    'url': null,
    'title': 'Chef',
    'company': null,
    'location': null,
    'snippet': null,
    'salary': null,
    'posted_at': null,
  },
];

class Server {
  final seen = <Uri>[];
  List<Object?> external = outside;
  int status = 200;

  Future<http.Response> respond(http.Request request) async {
    seen.add(request.url);
    final path = request.url.path;
    final Object body = switch (path) {
      '/seeker/jobs/recommended' => [ours],
      '/seeker/external-jobs' => external,
      _ when path.startsWith('/seeker/external-jobs/') => outside.first,
      _ => throw StateError(path),
    };
    final code = path.startsWith('/seeker/external') ? status : 200;
    return http.Response(
      jsonEncode(body),
      code,
      headers: {'content-type': 'application/json'},
    );
  }

  Iterable<Uri> calls(String path) => seen.where((u) => u.path == path);
}

Future<List<String>> pump(
  WidgetTester tester,
  Server server, {
  Widget page = const JobBrowsePage(),
}) async {
  tester.view.physicalSize = const Size(1400, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final opened = <String>[];
  final client = MockClient(server.respond);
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
        home: Scaffold(body: SingleChildScrollView(child: page)),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return opened;
}

Future<void> choose(WidgetTester tester, String label, String option) async {
  final field = find.byWidgetPredicate(
    (w) =>
        w is Column && w.children.whereType<Text>().any((t) => t.data == label),
  );
  await tester.tap(
    find.descendant(
      of: field,
      matching: find.byType(DropdownButtonFormField<String>),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}

Future<void> applyFilters(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Apply Filters'));
  await tester.tap(find.text('Apply Filters'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('one list shows our jobs first, then unscored Jooble jobs', (
    tester,
  ) async {
    final server = Server();
    await pump(tester, server);
    expect(server.calls('/seeker/external-jobs').single.queryParameters, {
      'limit': '50',
      'offset': '0',
    });
    expect(find.text('CareerBridge company'), findsOneWidget);
    expect(find.text('From Jooble'), findsNWidgets(2));
    expect(find.text(notScored), findsNWidgets(2));
    // Only the CareerBridge job carries an AI match score.
    expect(find.text('50%'), findsOneWidget);
    expect(find.textContaining('%'), findsOneWidget);
    expect(find.text('Showing 3 open jobs'), findsOneWidget);
    expect(find.text('Show Jobs From Other Sites'), findsNothing);
    final ourTop = tester.getTopLeft(find.text('Sample engineer')).dy;
    expect(
      tester.getTopLeft(find.text('Data Analyst')).dy,
      greaterThan(ourTop),
    );
    expect(find.text('Link unavailable'), findsOneWidget);
  });

  testWidgets('apply confirms, then opens the Jooble page', (tester) async {
    final server = Server();
    final opened = await pump(tester, server);
    await tester.tap(find.text('Apply on Jooble'));
    await tester.pumpAndSettle();
    expect(
      find.text('You will leave CareerBridge to apply on Jooble.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    await tester.tap(find.text('Apply on Jooble'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(opened, ['https://jooble.org/desc/1']);
    // No application or tracking call is made for outside jobs.
    expect(server.seen.where((u) => u.path.contains('application')), isEmpty);
  });

  testWidgets('source filter limits the list to one side', (tester) async {
    final server = Server();
    await pump(tester, server);
    await choose(tester, 'Source', 'Jooble');
    await applyFilters(tester);
    expect(find.text('Sample engineer'), findsNothing);
    expect(find.text('Data Analyst'), findsOneWidget);
    expect(server.calls('/seeker/jobs/recommended'), hasLength(1));

    await choose(tester, 'Source', 'CareerBridge');
    await applyFilters(tester);
    expect(find.text('Sample engineer'), findsOneWidget);
    expect(find.text('Data Analyst'), findsNothing);
    expect(server.calls('/seeker/external-jobs'), hasLength(2));
    expect(
      server.calls('/seeker/jobs/recommended').last.queryParameters,
      isNot(contains('source')),
    );
  });

  testWidgets('keyword and location reach both sources', (tester) async {
    final server = Server();
    await pump(tester, server);
    await tester.enterText(find.byType(TextField), 'data, analyst');
    await choose(tester, 'Location', 'Penang');
    await applyFilters(tester);
    final query = server.calls('/seeker/external-jobs').last.queryParameters;
    expect(query['search'], 'data  analyst');
    expect(query['location'], 'Penang');
    expect(
      server.calls('/seeker/jobs/recommended').last.queryParameters['location'],
      'Penang',
    );
    // Our job does not mention the keyword, so only Jooble rows stay.
    expect(find.text('Sample engineer'), findsNothing);
  });

  testWidgets('filters Jooble cannot answer hide its listings', (tester) async {
    final server = Server();
    await pump(tester, server);
    await choose(tester, 'Work Type', 'Internship');
    await applyFilters(tester);
    expect(server.calls('/seeker/external-jobs'), hasLength(1));
    expect(find.text('From Jooble'), findsNothing);
    expect(find.textContaining('Jooble listings are hidden'), findsOneWidget);
  });

  testWidgets('a full Jooble page offers the next one', (tester) async {
    final server = Server()..external = List.filled(50, outside.first);
    await pump(tester, server);
    await tester.ensureVisible(find.text('Show More From Jooble'));
    await tester.tap(find.text('Show More From Jooble'));
    await tester.pumpAndSettle();
    expect(
      server.calls('/seeker/external-jobs').last.queryParameters['offset'],
      '50',
    );
    expect(find.text('Showing 101 open jobs'), findsOneWidget);
  });

  testWidgets('a Jooble outage keeps our jobs', (tester) async {
    final server = Server()..status = 503;
    await pump(tester, server);
    expect(find.text('Sample engineer'), findsOneWidget);
    expect(
      find.text('Jooble listings are unavailable right now.'),
      findsOneWidget,
    );
  });

  testWidgets('Jooble detail is labelled, unscored and links out', (
    tester,
  ) async {
    final server = Server();
    final opened = await pump(
      tester,
      server,
      page: const OutsideJobPage(jobId: '70000000-0000-4000-8000-000000000001'),
    );
    expect(
      server.seen.single.path,
      '/seeker/external-jobs/70000000-0000-4000-8000-000000000001',
    );
    expect(find.text('From Jooble'), findsOneWidget);
    expect(find.text(notScored), findsOneWidget);
    expect(find.textContaining('Skill Fit'), findsNothing);
    await tester.tap(find.text('Apply on Jooble'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(opened, ['https://jooble.org/desc/1']);
    await tester.tap(
      find.text('Jooble not opening? Search this job on Google'),
    );
    await tester.pump();
    expect(Uri.parse(opened.last).host, 'www.google.com');
  });

  test('only http(s) Jooble links can open', () {
    expect(joobleUrl('https://jooble.org/desc/1'), isTrue);
    expect(joobleUrl('http://my.jooble.org/x'), isTrue);
    for (final bad in [
      'javascript:alert(1)',
      'https://jooble.org.evil.test/x',
      'ftp://jooble.org/x',
      'https://evil.test/?jooble.org',
      '',
      null,
    ]) {
      expect(joobleUrl(bad), isFalse, reason: '$bad');
    }
  });
}
