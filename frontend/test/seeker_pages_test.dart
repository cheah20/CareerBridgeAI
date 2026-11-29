import 'dart:convert';

import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/seeker/seeker_api.dart';
import 'package:careerbridge_ai/features/seeker/seeker_overview_page.dart';
import 'package:careerbridge_ai/features/auth/session.dart';
import 'package:careerbridge_ai/features/seeker/seeker_pages.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class FakeSeekerApi extends SeekerApi {
  FakeSeekerApi()
    : super(MockClient((_) async => http.Response('', 500)), () => null);
  final writes = <Map<String, dynamic>>[];
  bool fail = false;
  final profile = <String, dynamic>{
    'headline': 'Graduate',
    'summary': '',
    'skills': ['SQL'],
    'education': [],
    'experience': [],
    'years_experience': null,
    'preferred_locations': [],
  };
  final mission = <String, dynamic>{
    'id': 'mission',
    'goal': 'Learn SQL',
    'target_role': 'Analyst',
    'status': 'active',
    'version': 4,
    'steps_version': 2,
    'steps': [
      {'n': 1, 'task': 'Build a query', 'due': null, 'status': 'todo'},
    ],
    'practice': {
      'state': 'ready',
      'receipt': {'model_used': false},
      'skills': [
        {
          'skill': 'SQL',
          'questions': ['How do joins work?'],
          'practised_at': null,
        },
      ],
    },
  };

  @override
  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    if (fail) throw Exception('Please try again.');
    if (method != 'GET') {
      writes.add({'path': path, 'method': method, 'body': body});
      if (path == '/profile') {
        profile.addAll(body!);
        return Map<String, dynamic>.from(profile);
      }
      if (path.contains('/steps/')) {
        expect(body, {'version': 2});
        mission['steps'][0]['status'] = 'done';
      }
      if (path.contains('/practice/')) {
        mission['practice']['skills'][0]['practised_at'] = 'today';
      }
      return {};
    }
    if (path == '/profile') return Map<String, dynamic>.from(profile);
    if (path == '/resumes') {
      if (writes.any((w) => w['method'] == 'DELETE')) return [];
      return [
        {'id': 'resume', 'file_name': 'example.pdf'},
      ];
    }
    if (path == '/missions') return [mission];
    if (path == '/profile/diff') {
      return {
        'analysis_id': 'analysis',
        'fields': [
          {'field': 'headline', 'saved': 'Graduate', 'extracted': 'Analyst'},
          {
            'field': 'skills',
            'saved': ['SQL'],
            'extracted': ['Python'],
          },
        ],
      };
    }
    throw StateError('Unexpected request: $path');
  }
}

class GuestSession extends SessionNotifier {
  @override
  Session build() => const Session.guest();
}

Future<void> showPage(
  WidgetTester tester,
  FakeSeekerApi api,
  Widget page,
) async {
  tester.view.physicalSize = const Size(1200, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        seekerApiProvider.overrideWithValue(api),
        sessionProvider.overrideWith(GuestSession.new),
      ],
      child: MaterialApp(
        theme: ThemeData(extensions: const [GlassTokens.paper]),
        home: Scaffold(body: SingleChildScrollView(child: page)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('overview counts come from saved records', (tester) async {
    final api = FakeSeekerApi();
    await showPage(tester, api, const SeekerOverviewPage());
    expect(find.text('Saved resumes: 1'), findsOneWidget);
    expect(find.text('1 total steps'), findsOneWidget);
    expect(find.text('1 prepared skills'), findsOneWidget);
  });

  testWidgets('resume deletion needs confirmation and refreshes the list', (
    tester,
  ) async {
    final api = FakeSeekerApi();
    await showPage(tester, api, const ResumeProfilePage());
    await tester.tap(find.byTooltip('Delete resume'));
    await tester.pumpAndSettle();
    expect(api.writes, isEmpty);
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(api.writes, isEmpty);
    await tester.tap(find.byTooltip('Delete resume'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(api.writes.single['method'], 'DELETE');
    expect(api.writes.single['path'], '/resumes/resume');
    expect(find.text('No saved resumes yet.'), findsOneWidget);
  });

  testWidgets('diff saves only explicitly confirmed fields', (tester) async {
    final api = FakeSeekerApi();
    await showPage(tester, api, const ResumeProfilePage());
    await tester.ensureVisible(find.text('Compare latest analysis'));
    await tester.tap(find.text('Compare latest analysis'));
    await tester.pumpAndSettle();
    expect(api.writes, isEmpty);
    final confirm = find.text('Confirm selected changes');
    expect(
      tester
          .widget<FilledButton>(
            find.ancestor(of: confirm, matching: find.byType(FilledButton)),
          )
          .onPressed,
      isNull,
    );
    await tester.ensureVisible(find.byType(CheckboxListTile).first);
    await tester.tap(find.byType(CheckboxListTile).first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(api.writes.single['body'], {'headline': 'Analyst'});
    expect(api.profile['skills'], ['SQL']);
  });

  testWidgets('roadmap submits the displayed step version', (tester) async {
    final api = FakeSeekerApi();
    await showPage(tester, api, const MissionPage());
    expect(find.text('Build a query'), findsOneWidget);
    await tester.tap(find.text('Mark done'));
    await tester.pumpAndSettle();
    expect(api.writes.single['path'], '/missions/mission/steps/1/done');
    expect(find.text('Done'), findsOneWidget);
  });

  testWidgets('practice displays questions and records practice', (
    tester,
  ) async {
    final api = FakeSeekerApi();
    await showPage(tester, api, const MissionPage(interview: true));
    expect(find.text('Prepared automatically'), findsOneWidget);
    expect(find.text('How do joins work?'), findsOneWidget);
    await tester.tap(find.text('Mark practised'));
    await tester.pumpAndSettle();
    expect(
      api.writes.single['path'],
      '/agents/missions/mission/practice/SQL/done',
    );
    expect(find.text('Practised'), findsOneWidget);
  });

  testWidgets('failed reads can be retried', (tester) async {
    final api = FakeSeekerApi()..fail = true;
    await showPage(tester, api, const MissionPage());
    expect(find.textContaining('Please try again.'), findsOneWidget);
    api.fail = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Build a query'), findsOneWidget);
  });

  test('HTTP adapter refuses guests before making a request', () async {
    var called = false;
    final api = SeekerApi(
      MockClient((request) async {
        called = true;
        return http.Response(jsonEncode({}), 200);
      }),
      () => null,
    );
    await expectLater(api.request('/profile'), throwsException);
    expect(called, isFalse);
  });
}
