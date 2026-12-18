import 'dart:convert';

import 'package:careerbridge_ai/features/jobs/job_widgets.dart';
import 'package:careerbridge_ai/app/router.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/core/widgets/motion.dart';
import 'package:careerbridge_ai/features/testing/analysis_result_view.dart';
import 'package:careerbridge_ai/features/testing/resume_analysis_page.dart';
import 'package:careerbridge_ai/features/testing/testing_api.dart';
import 'package:careerbridge_ai/features/testing/skill_comparison.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';
import 'helpers.dart';

const wide = Size(1440, 1000);

void main() {
  test('coach requests use the existing routes and JSON fields', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response('{}', 200);
    });
    addTearDown(client.close);
    final api = HttpTestingApi('http://localhost:8000', client: client);
    await api.startCoach('entry-1', 'Junior Data Analyst within 3 months');
    await api.replyCoach('run-1', 'Projects please.');
    await api.reviseCoach('run-1', 'Smaller steps please.');
    await api.confirmCoach('run-1');
    expect(requests.map((r) => r.method), everyElement('POST'));
    expect(requests.map((r) => r.url.path), [
      '/testing/agents/coach',
      '/testing/agents/runs/run-1/reply',
      '/testing/agents/runs/run-1/revise',
      '/testing/agents/runs/run-1/confirm',
    ]);
    expect(jsonDecode(requests[0].body), {
      'entry_id': 'entry-1',
      'goal': 'Junior Data Analyst within 3 months',
    });
    expect(jsonDecode(requests[1].body), {'text': 'Projects please.'});
    expect(jsonDecode(requests[2].body), {'text': 'Smaller steps please.'});
  });

  test(
    'saved coach lookup uses the signed-in path and leaves local mode alone',
    () async {
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        return http.Response(jsonEncode({'run': null, 'mission': null}), 200);
      });
      addTearDown(client.close);
      final signedIn = HttpTestingApi(
        'http://localhost:8000',
        prefix: '/seeker',
        client: client,
      );
      expect(await signedIn.restoreCoach('analysis-1'), {
        'run': null,
        'mission': null,
      });
      expect(requests.single.method, 'GET');
      expect(
        requests.single.url.path,
        '/seeker/agents/entries/analysis-1/coach',
      );
      final local = HttpTestingApi('http://localhost:8000', client: client);
      expect(await local.restoreCoach('analysis-1'), {
        'run': null,
        'mission': null,
      });
      expect(requests.length, 1);
    },
  );

  test('practice calls keep the mission and encode the skill', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response('{}', 200);
    });
    addTearDown(client.close);
    final api = HttpTestingApi('http://localhost:8000', client: client);
    await api.practicePack('mission-1');
    await api.practiseSkill('mission-1', 'CI/CD');
    expect(requests[0].method, 'GET');
    expect(requests[0].url.path, '/testing/agents/missions/mission-1/practice');
    expect(requests[1].method, 'POST');
    expect(requests[1].url.toString(), contains('/practice/CI%2FCD/done'));
    expect(jsonDecode(requests[1].body), {});
  });

  test('coach errors keep the readable server message', () async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({'detail': 'This run is waiting for a plan confirmation.'}),
        409,
      ),
    );
    addTearDown(client.close);
    final api = HttpTestingApi('http://localhost:8000', client: client);
    await expectLater(
      api.replyCoach('run-1', 'Hello'),
      throwsA(
        isA<TestingFailure>().having(
          (e) => e.message,
          'message',
          'This run is waiting for a plan confirmation.',
        ),
      ),
    );
  });

  testWidgets('Testing mode opens the resume analysis page without login', (
    tester,
  ) async {
    final container = await pumpApp(tester, const Size(1280, 1000));
    container.read(routerProvider).go('/');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('testing-mode')));
    await tester.pumpAndSettle();

    // The title and menu item both show this text.
    expect(
      find.text('Resume analysis'),
      findsWidgets,
    );
    expect(find.text('Choose a resume'), findsOneWidget);
    // This sidebar item sits under the Developer group.
    expect(
      find.text('Test logbook (dev)'),
      findsOneWidget,
    );
  });

  testWidgets('an analysis shows the score, skills and directions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [testingApiProvider.overrideWithValue(FakeTestingApi())],
        child: MaterialApp(
          theme: buildAppTheme(GlassTokens.paper),
          home: Scaffold(
            body: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(272, 28, 40, 48),
                child: AnalysisResultView(entry: sampleEntry()),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('82%, Strong match'), findsOneWidget);
    expect(find.text('SQL'), findsOneWidget);
    expect(find.text('Tableau'), findsOneWidget);
    expect(find.text('Data Science'), findsWidgets);
    expect(find.textContaining('Not requested'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  Future<FakeTestingApi> pumpResult(
    WidgetTester tester, {
    VoidCallback? onTips,
    ValueChanged<Map<String, dynamic>>? onChanged,
    Map<String, dynamic>? entry,
    Map<String, dynamic>? digest,
    Map<String, dynamic>? restoredCoach,
    String? restoreError,
  }) async {
    tester.view.physicalSize = wide;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final shown = entry ?? sampleEntryV2();
    final api = FakeTestingApi(entries: [shown]);
    if (digest != null) api.digestData = digest;
    if (restoredCoach != null) api.restoredCoach = restoredCoach;
    api.restoreError = restoreError;
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: SingleChildScrollView(
              child: AnalysisResultView(
                entry: shown,
                onRequestAdvice: onTips,
                onEntryChanged: onChanged,
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/seeker/resume',
          builder: (_, _) =>
              const Scaffold(body: Text('Resume editor fixture')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [testingApiProvider.overrideWithValue(api)],
        child: MaterialApp.router(
          theme: buildAppTheme(GlassTokens.paper),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return api;
  }

  testWidgets(
    'a format 2 result opens on the score, next steps and the tips button',
    (tester) async {
      var asked = false;
      await pumpResult(tester, onTips: () => asked = true);

      expect(find.text('You are a good match'), findsOneWidget);
      // Unreadable experience dates are shown as not counted.
      expect(
        find.textContaining('Not counted'),
        findsOneWidget,
      );
      // The biggest gain improvement tip is shown first.
      expect(
        find.text('Show Tableau on your resume'),
        findsOneWidget,
      );
      expect(find.text('Business Analyst'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('get-tips')));
      await tester.tap(find.byKey(const Key('get-tips')));
      expect(asked, isTrue);
    },
  );

  testWidgets('a single related role gets no glow', (tester) async {
    await pumpResult(tester);
    await tester.tap(find.byKey(const Key('tab-jobs')));
    await tester.pumpAndSettle();
    expect(find.text('Business Analyst'), findsOneWidget);
    expect(find.byType(GlowBorder), findsNothing);
  });

  testWidgets('only the best related role gets the glow', (tester) async {
    final entry = sampleEntryV2()
      ..['related_roles'] = [
        {
          'id': 'ba',
          'title': 'Business Analyst',
          'score': 68,
          'label': 'Good match',
          'to_add': [],
        },
        {
          'id': 'de',
          'title': 'Data Engineer',
          'score': 77,
          'label': 'Strong match',
          'to_add': [],
        },
      ];
    await pumpResult(tester, entry: entry);
    await tester.tap(find.byKey(const Key('tab-jobs')));
    await tester.pumpAndSettle();
    expect(find.byType(GlowBorder), findsOneWidget);
    expect(
      find.ancestor(
        of: find.text('Data Engineer'),
        matching: find.byType(GlowBorder),
      ),
      findsOneWidget,
    );
    expect(find.text('77%'), findsOneWidget);
  });

  testWidgets('ticking a missing skill previews the new score', (tester) async {
    final api = await pumpResult(tester);
    await tester.tap(find.byKey(const Key('tab-skills')));
    await tester.pumpAndSettle();

    expect(find.text('Maybank: Built SQL reports'), findsOneWidget);
    final preview = find.text('Preview skills you already know');
    await tester.ensureVisible(preview);
    await tester.tap(preview);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('have-Tableau')));
    await tester.tap(find.byKey(const Key('have-Tableau')));
    await tester.pumpAndSettle();

    expect(api.whatIfCalls.single.skills, ['Tableau']);
    expect(find.text('Preview +6'), findsOneWidget);
    expect(find.text('80%', findRichText: true), findsOneWidget);
  });

  testWidgets('compares every ask and only offers points for missing proof', (
    tester,
  ) async {
    final entry = sampleEntryV2();
    final skills = entry['assessment']['skills_detail'] as List;
    skills.last['share'] = null;
    await pumpResult(tester, entry: entry);
    await tester.tap(find.byKey(const Key('tab-skills')));
    await tester.pumpAndSettle();

    expect(find.text('Data Analyst: 74 of 100, Good match.'), findsNothing);
    expect(
      find.text(
        '2 of 4 asks are answered; the empty slots on the right are your gap.',
      ),
      findsOneWidget,
    );
    final table = tester.widget<Table>(
      find.descendant(
        of: find.byType(SkillComparison),
        matching: find.byType(Table),
      ),
    );
    expect(table.children.skip(1).map((row) => row.key), [
      for (final skill in skills) ValueKey('comparison-${skill['name']}'),
    ]);
    expect(find.byType(SkillDemandBar), findsNWidgets(3));
    expect(find.text('Showing it would add 6 points.'), findsOneWidget);
    expect(find.text('Showing it would add 3 points.'), findsOneWidget);
    expect(find.textContaining('Showing it would add'), findsNWidgets(2));
    expect(find.text('Skills: Excel'), findsOneWidget);

    final gaps = find.text('Show gaps only');
    await tester.ensureVisible(gaps);
    await tester.tap(gaps);
    await tester.pumpAndSettle();
    expect(find.text('Used at work'), findsNothing);
    expect(find.text('Listed only, never shown in use'), findsOneWidget);
    expect(find.text('Add proof'), findsNWidgets(2));

    final add = find.text('Add proof').first;
    final emptySlot = find.text('Nothing yet').first;
    expect(
      tester.getTopLeft(add).dx,
      greaterThan(tester.getTopRight(emptySlot).dx),
    );
    expect(
      (tester.getCenter(add).dy - tester.getCenter(emptySlot).dy).abs(),
      lessThan(28),
    );
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('Resume editor fixture'), findsOneWidget);
  });

  testWidgets('the plan action scrolls to the coach and makes no request', (
    tester,
  ) async {
    final entry = sampleEntryV2();
    final skills = entry['assessment']['skills_detail'] as List;
    skills.insert(2, skills.removeLast());
    final api = await pumpResult(tester, entry: entry);
    await tester.tap(find.byKey(const Key('tab-skills')));
    tester.view.physicalSize = const Size(1440, 720);
    await tester.pumpAndSettle();
    final coach = find.text('Talk to your coach');
    expect(coach.hitTestable(), findsNothing);
    final plan = find.text('Plan to learn Tableau');
    expect(find.text('Plan to learn Python'), findsNothing);
    await tester.ensureVisible(plan);
    await tester.tap(plan);
    await tester.pumpAndSettle();
    expect(coach.hitTestable(), findsOneWidget);
    expect(api.coachCalls, isEmpty);
  });

  testWidgets('basic results and empty skill lists keep their own states', (
    tester,
  ) async {
    final entry = sampleEntryV2();
    final assessment = entry['assessment'] as Map;
    assessment.remove('skills_detail');
    assessment['basic_mode'] = true;
    await pumpResult(tester, entry: entry);
    expect(find.textContaining('Basic mode:'), findsOneWidget);
    await tester.tap(find.byKey(const Key('tab-skills')));
    await tester.pumpAndSettle();
    expect(find.byType(SkillComparison), findsNothing);
    expect(find.text('This job title has no skill list yet.'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    final empty = sampleEntryV2();
    empty['assessment']['skills_detail'] = [];
    empty['assessment']['parts'] = <String, dynamic>{};
    await pumpResult(tester, entry: empty);
    await tester.tap(find.byKey(const Key('tab-skills')));
    await tester.pumpAndSettle();
    expect(find.text('This role has no listed skills.'), findsOneWidget);
    expect(
      find.text('No score was recorded for Data Analyst.'),
      findsOneWidget,
    );
    expect(find.textContaining('Plan to learn'), findsNothing);
  });

  testWidgets('switching level and sending feedback', (tester) async {
    final api = await pumpResult(tester);
    await tester.tap(find.byKey(const Key('level-mid')));
    await tester.pumpAndSettle();
    expect(api.whatIfCalls.single.level, 'mid');

    await tester.ensureVisible(find.byKey(const Key('feedback-no')));
    await tester.tap(find.byKey(const Key('feedback-no')));
    await tester.pumpAndSettle();
    expect(api.feedbackSent, [false]);
    expect(find.textContaining('saved in the test logbook'), findsOneWidget);
  });

  testWidgets('the logbook lists past analyses and opens one', (tester) async {
    final container = await pumpApp(tester, wide);
    container.read(routerProvider).go('/');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('testing-mode')));
    await tester.pumpAndSettle();
    container.read(routerProvider).go('/seeker/logbook');
    await tester.pumpAndSettle();

    expect(find.text('1 analyses'), findsOneWidget);
    await tester.tap(find.text('Data Analyst, junior'));
    await tester.pumpAndSettle();
    expect(find.text('82%, Strong match'), findsOneWidget);
  });

  testWidgets('corrected details are saved and the new result is passed up', (
    tester,
  ) async {
    Map<String, dynamic>? updated;
    final api = await pumpResult(tester, onChanged: (e) => updated = e);
    await tester.tap(find.byKey(const Key('tab-edit')));
    await tester.pumpAndSettle();

    expect(find.text('Check your details'), findsOneWidget);
    expect(find.byKey(const Key('tag-skills-SQL')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('add-skills')), 'Tableau');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('save-profile')));
    await tester.tap(find.byKey(const Key('save-profile')));
    await tester.pumpAndSettle();

    expect(api.savedProfiles.single['skills'], ['SQL', 'Tableau']);
    expect(api.savedProfiles.single['experience'][0]['end'], 'present');
    expect(updated?['assessment']['score'], 81);
    expect(find.text('Saved. Your score has been updated.'), findsOneWidget);
  });

  testWidgets('a wrongly written date is explained and not sent', (
    tester,
  ) async {
    final api = await pumpResult(tester, onChanged: (_) {});
    await tester.tap(find.byKey(const Key('tab-edit')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('job-0-start')), 'Jan 2023');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('save-profile')));
    await tester.tap(find.byKey(const Key('save-profile')));
    await tester.pumpAndSettle();

    expect(api.savedProfiles, isEmpty);
    expect(find.textContaining('Write dates like 2023-01'), findsOneWidget);
  });

  testWidgets('without a callback there is no edit tab', (tester) async {
    await pumpResult(tester);
    expect(find.byKey(const Key('tab-edit')), findsNothing);
  });

  testWidgets('old tips after an edit offer new tips', (tester) async {
    var asked = false;
    await pumpResult(
      tester,
      onTips: () => asked = true,
      entry: {
        ...sampleEntryV2(),
        'advice': {'summary': 'Nice work.'},
        'advice_stale': true,
      },
    );
    expect(find.textContaining('changed your details'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('refresh-tips')));
    await tester.tap(find.byKey(const Key('refresh-tips')));
    expect(asked, isTrue);
  });

  testWidgets('away digest shows lines and hides after mark as read', (
    tester,
  ) async {
    final api = await pumpResult(
      tester,
      digest: {
        'items': [
          {
            'sentence': 'A practice pack is ready.',
            'count': 2,
            'at': '2026-11-08T10:00:00Z',
          },
        ],
        'window': 'The last 7 days',
        'from': '2026-11-01T12:00:00Z',
        'to': '2026-11-08T12:00:00Z',
        'notice': 'Older items may have been cleaned up.',
      },
    );
    expect(find.text('While you were away'), findsOneWidget);
    expect(find.text('Prepared automatically'), findsOneWidget);
    expect(
      find.text(
        'A practice pack is ready. (2) · ${displayDate('2026-11-08T10:00:00Z')}',
      ),
      findsOneWidget,
    );
    expect(
      find.text('The last 7 days, from ${displayDate('2026-11-01T12:00:00Z')}'),
      findsOneWidget,
    );
    expect(find.textContaining('The last 7 days'), findsOneWidget);
    await tester.ensureVisible(find.text('Why this appeared'));
    await tester.tap(find.text('Why this appeared'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No AI was used.'), findsOneWidget);
    expect(api.digestReads, 0);
    await tester.ensureVisible(find.text('Mark as read'));
    await tester.tap(find.text('Mark as read'));
    await tester.pumpAndSettle();
    expect(api.digestReads, 1);
    expect(find.byKey(const Key('away-digest')), findsNothing);
  });

  testWidgets('private job note shows the title and overlapping skills', (
    tester,
  ) async {
    await pumpResult(
      tester,
      digest: {
        'items': [
          {
            'type': 'job_alert',
            'sentence': 'A new job fits skills you already have: SQL, Excel. Take a look at Example Analyst when you like.',
            'count': 1,
            'at': '2026-11-09T10:00:00Z',
          },
        ],
        'window': 'The last 7 days',
        'from': '2026-11-02T10:00:00Z',
        'notice': 'Older items may have been cleaned up.',
      },
    );
    final note = find.descendant(
      of: find.byKey(const Key('away-digest')),
      matching: find.textContaining('Example Analyst'),
    );
    expect(note, findsOneWidget);
    final text = tester.widget<Text>(note).data!;
    expect(text, contains('SQL, Excel'));
    expect(text, isNot(contains('Python')));
    expect(text, isNot(contains('missing skills')));
  });

  testWidgets('empty away digest stays hidden', (tester) async {
    await pumpResult(tester);
    expect(find.byKey(const Key('away-digest')), findsNothing);
  });

  test('digest requests keep the seeker viewer and read method', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response('{}', 200);
    });
    addTearDown(client.close);
    final api = HttpTestingApi('http://localhost:8000', client: client);
    await api.digest();
    await api.markDigestRead();
    expect(requests.map((request) => request.method), ['GET', 'POST']);
    expect(requests.map((request) => request.url.path), [
      '/testing/agents/digest',
      '/testing/agents/digest/read',
    ]);
    expect(
      requests.map((request) => request.url.queryParameters['viewer']),
      everyElement('seeker'),
    );
  });

  Future<void> startCoach(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Start'));
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
  }

  testWidgets('reopening a saved coach restores its pending question', (
    tester,
  ) async {
    final api = await pumpResult(
      tester,
      restoredCoach: {'run': sampleCoachRun(), 'mission': null},
    );
    expect(api.restoredEntries, [sampleEntryV2()['id']]);
    expect(find.byKey(const Key('coach-goal')), findsNothing);
    expect(find.byKey(const Key('coach-answer')), findsOneWidget);
    expect(api.coachCalls, isEmpty);
    await tester.enterText(
      find.byKey(const Key('coach-answer')),
      'A SQL project',
    );
    await tester.ensureVisible(find.text('Send'));
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(api.coachCalls.single['id'], 'coach-1');
    expect(api.coachCalls.single['action'], 'reply');
  });

  testWidgets(
    'failed restoration waits for a retry before starting a new coach',
    (tester) async {
      final api = await pumpResult(tester, restoreError: 'Unavailable');
      expect(find.byKey(const Key('coach-goal')), findsNothing);
      expect(api.coachCalls, isEmpty);
      api.restoreError = null;
      await tester.ensureVisible(find.text('Try again'));
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('coach-goal')), findsOneWidget);
      expect(api.restoredEntries.length, 2);
    },
  );

  testWidgets('starting the coach shows its steps and reply', (tester) async {
    final api = await pumpResult(tester);
    expect(
      find.widgetWithText(TextField, 'Junior Data Analyst within 3 months'),
      findsOneWidget,
    );
    await startCoach(tester);
    expect(api.coachCalls.single['id'], sampleEntryV2()['id']);
    expect(
      api.coachCalls.single['text'],
      'Junior Data Analyst within 3 months',
    );
    expect(find.text('assess_fit'), findsOneWidget);
    expect(find.text('SQL is covered.'), findsOneWidget);
    expect(
      find.text('Why: Check which skill to practise next.'),
      findsOneWidget,
    );
    expect(find.text('ok'), findsOneWidget);
    expect(find.text('Try a small Tableau project.'), findsOneWidget);
  });

  testWidgets('the coach result says who prepared it and what waits', (
    tester,
  ) async {
    final api = await pumpResult(tester);
    api.coachRun = sampleCoachRun(waiting: 'plan');
    await startCoach(tester);
    expect(find.text('AI-assisted preparation · Career coach'), findsOneWidget);
    expect(
      find.textContaining('Waiting for you to confirm the plan'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Why this appeared'));
    await tester.tap(find.text('Why this appeared'));
    await tester.pumpAndSettle();
    expect(
      find.text('Your goal: Junior Data Analyst within 3 months'),
      findsOneWidget,
    );
  });

  testWidgets('a run without the AI is not labelled as AI', (tester) async {
    final api = await pumpResult(tester);
    api.coachRun = sampleCoachRun(modelCalls: 0);
    await startCoach(tester);
    expect(find.text('Prepared automatically · Career coach'), findsOneWidget);
    expect(find.textContaining('AI-assisted'), findsNothing);
  });

  testWidgets('failed model attempts are not labelled as AI work', (
    tester,
  ) async {
    final api = await pumpResult(tester);
    api.coachRun = sampleCoachRun(failedTurns: true);
    await startCoach(tester);
    expect(find.text('Prepared automatically · Career coach'), findsOneWidget);
    expect(find.textContaining('AI-assisted'), findsNothing);
  });

  testWidgets('a plan can be reviewed and saved', (tester) async {
    final api = await pumpResult(tester);
    api.coachRun = sampleCoachRun(waiting: 'plan');
    await startCoach(tester);
    expect(find.text('Build a Tableau project (2 weeks)'), findsOneWidget);
    expect(find.text('Ask for changes'), findsOneWidget);
    await tester.ensureVisible(find.text('Save this plan'));
    await tester.tap(find.text('Save this plan'));
    await tester.pumpAndSettle();
    expect(api.coachCalls.last['action'], 'confirm');
    expect(api.coachCalls.last['id'], 'coach-1');
    expect(find.text('Your plan is saved.'), findsOneWidget);
    expect(find.text('Mission deadline: 2027-02-06'), findsOneWidget);
    expect(find.text('Save this plan'), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('coach-receipt')));
    await tester.tap(find.byKey(const Key('coach-receipt')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Your plan is saved'), findsWidgets);
    expect(find.textContaining('only after you confirm'), findsNothing);
  });

  for (final modelUsed in [true, false]) {
    testWidgets('practice polling, marker and progress with model $modelUsed', (
      tester,
    ) async {
      final api = await pumpResult(tester);
      api.coachRun = sampleCoachRun(waiting: 'plan');
      api.pack = {'state': 'preparing', 'skills': [], 'receipt': null};
      await startCoach(tester);
      await tester.ensureVisible(find.text('Save this plan'));
      await tester.tap(find.text('Save this plan'));
      await tester.pumpAndSettle();
      expect(find.text('Your practice pack is being prepared'), findsOneWidget);
      api.pack = {
        'state': 'ready',
        'skills': [
          {
            'skill': 'SQL',
            'questions': [
              'Describe a task?',
              'How would you test it?',
              'What could you improve?',
            ],
            'practised_at': null,
          },
        ],
        'receipt': {
          'model_used': modelUsed,
          'trigger': 'plan saved',
          'finished_at': '2026-11-08T12:34:56+00:00',
          'next_decision': 'You choose when to practise',
        },
      };
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('Describe a task?'), findsOneWidget);
      final card = find.byKey(const Key('practice-pack'));
      expect(
        find.descendant(
          of: card,
          matching: find.text(
            modelUsed
                ? 'AI-assisted preparation · Career coach'
                : 'Prepared automatically · Career coach',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: card,
          matching: find.text(
            modelUsed
                ? 'Prepared automatically · Career coach'
                : 'AI-assisted preparation · Career coach',
          ),
        ),
        findsNothing,
      );
      await tester.ensureVisible(find.byKey(const Key('practice-receipt')));
      await tester.tap(find.byKey(const Key('practice-receipt')));
      await tester.pumpAndSettle();
      expect(find.text('You choose when to practise'), findsOneWidget);
      expect(find.text('Started when you saved your plan'), findsOneWidget);
      expect(find.text('Started by plan saved'), findsNothing);
      expect(
        find.text('Prepared: ${displayDate('2026-11-08T12:34:56+00:00')}'),
        findsOneWidget,
      );
      expect(find.textContaining('12:34:56'), findsNothing);
      await tester.ensureVisible(find.text('Mark as practised'));
      await tester.tap(find.text('Mark as practised'));
      await tester.pumpAndSettle();
      expect(api.practised, ['SQL']);
      expect(find.text('Practised'), findsOneWidget);
      final calls = api.practiceCalls;
      await tester.pump(const Duration(seconds: 9));
      expect(api.practiceCalls, calls);
    });
  }

  testWidgets(
    'practice errors stop polling and try again starts a fresh attempt',
    (tester) async {
      final api = await pumpResult(tester);
      api.coachRun = sampleCoachRun(waiting: 'plan');
      api.practiceFails = true;
      await startCoach(tester);
      await tester.ensureVisible(find.text('Save this plan'));
      await tester.tap(find.text('Save this plan'));
      await tester.pumpAndSettle();
      expect(api.practiceCalls, 1);
      expect(find.text('Try again'), findsNothing);
      for (var i = 0; i < 2; i++) {
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
      }
      expect(api.practiceCalls, 3);
      expect(
        find.text('Your practice pack could not be loaded. Please try again.'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 30));
      expect(api.practiceCalls, 3);
      api.practiceFails = false;
      api.pack = {'state': 'preparing', 'skills': [], 'receipt': null};
      await tester.ensureVisible(find.text('Try again'));
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(api.practiceCalls, 4);
      expect(find.text('Try again'), findsNothing);
      api.pack = {'state': 'ready', 'skills': [], 'receipt': null};
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(api.practiceCalls, 5);
      expect(find.text('Your practice pack'), findsOneWidget);
      await tester.pump(const Duration(seconds: 30));
      expect(api.practiceCalls, 5);
    },
  );

  testWidgets('practice polling stops when the coach is disposed', (
    tester,
  ) async {
    final api = await pumpResult(tester);
    api.coachRun = sampleCoachRun(waiting: 'plan');
    api.pack = {'state': 'preparing', 'skills': [], 'receipt': null};
    await startCoach(tester);
    await tester.ensureVisible(find.text('Save this plan'));
    await tester.tap(find.text('Save this plan'));
    await tester.pumpAndSettle();
    final calls = api.practiceCalls;
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 9));
    expect(api.practiceCalls, calls);
  });

  testWidgets('answers and requested changes go to the coach', (tester) async {
    final api = await pumpResult(tester);
    await startCoach(tester);
    await tester.enterText(
      find.byKey(const Key('coach-answer')),
      'I prefer projects.',
    );
    api.coachRun = sampleCoachRun(waiting: 'plan');
    await tester.ensureVisible(find.text('Send'));
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(api.coachCalls.last['action'], 'reply');
    expect(api.coachCalls.last['text'], 'I prefer projects.');
    await tester.ensureVisible(find.text('Ask for changes'));
    await tester.tap(find.text('Ask for changes'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('coach-changes')),
      'Use smaller steps.',
    );
    await tester.ensureVisible(find.text('Send changes'));
    await tester.tap(find.text('Send changes'));
    await tester.pumpAndSettle();
    expect(api.coachCalls.last['action'], 'revise');
    expect(api.coachCalls.last['text'], 'Use smaller steps.');
  });

  testWidgets('a coach API error is readable and can be retried', (
    tester,
  ) async {
    final api = await pumpResult(tester);
    api.coachError = 'The coach is unavailable. Please try again later.';
    await startCoach(tester);
    expect(find.text(api.coachError!), findsOneWidget);
    api.coachError = null;
    await startCoach(tester);
    expect(find.text('Try a small Tableau project.'), findsOneWidget);
  });

  testWidgets('a failed save keeps the plan ready to try again', (
    tester,
  ) async {
    final api = await pumpResult(tester);
    api.coachRun = sampleCoachRun(waiting: 'plan');
    await startCoach(tester);
    api.coachError = 'Please try saving again.';
    await tester.ensureVisible(find.text('Save this plan'));
    await tester.tap(find.text('Save this plan'));
    await tester.pumpAndSettle();
    expect(find.text('Please try saving again.'), findsOneWidget);
    expect(find.text('Save this plan'), findsOneWidget);
    expect(find.text('Your plan is saved.'), findsNothing);
  });

  Future<void> pumpStatus(
    WidgetTester tester,
    Map<String, dynamic> task, {
    VoidCallback? onRetry,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(GlassTokens.paper),
      home: Scaffold(
        body: TaskStatusCard(task: task, onRetry: onRetry),
      ),
    ),
  );

  testWidgets('task status shows the step while processing', (tester) async {
    await pumpStatus(tester, {
      'status': 'processing',
      'step': 'Reading the details with AI',
    });
    expect(find.text('Reading the details with AI'), findsOneWidget);
    expect(find.text('Reading the file'), findsOneWidget);
    expect(find.text('Scoring the fit'), findsOneWidget);
    expect(find.text('Working'), findsOneWidget);
    expect(find.text('Failed'), findsNothing);
  });

  testWidgets('a failed task explains why and can be tried again', (
    tester,
  ) async {
    var retried = false;
    await pumpStatus(tester, {
      'status': 'failed',
      'error': 'This file type is not supported.',
    }, onRetry: () => retried = true);
    expect(find.text('We could not finish this analysis'), findsOneWidget);
    expect(find.text('This file type is not supported.'), findsOneWidget);
    expect(find.text('Failed'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    expect(retried, isTrue);
  });

  testWidgets('the analysis page shows no daily limit in testing mode', (
    tester,
  ) async {
    final container = await pumpApp(tester, wide);
    container.read(routerProvider).go('/');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('testing-mode')));
    await tester.pumpAndSettle();
    expect(find.text('No daily limit in testing mode'), findsOneWidget);
  });
}
