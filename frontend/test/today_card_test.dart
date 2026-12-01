import 'dart:convert';

import 'package:careerbridge_ai/features/seeker/seeker_api.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/core/widgets/record_widgets.dart';
import 'package:careerbridge_ai/features/seeker/today_card.dart';
import 'package:careerbridge_ai/features/testing/skill_comparison.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';

void main() {
  Map<String, dynamic> content({bool loaded = false}) => {
    'marker': 'Prepared automatically',
    'suggestions': loaded
        ? [
            {
              'title': 'Synthetic engineer',
              'job_id': 'synthetic-job',
              'company': 'Fictional Studio',
              'reason': {
                'shared_skills': ['python'],
                'missing_skills': ['sql'],
                'coverage': 50,
              },
            },
          ]
        : [],
    'drafts': loaded
        ? [
            {'title': 'Synthetic engineer'},
          ]
        : [],
    'steps': loaded
        ? [
            {'task': 'Practise a short example', 'due': '2026-11-29'},
          ]
        : [],
    'updates': loaded
        ? [
            {'status': 'under_review'},
          ]
        : [],
    'advice': loaded
        ? [
            {'rejection_advice': 'Keep an example you are proud of.'},
          ]
        : [],
    'preferences': {'version': 1, 'ignored_skill_gaps': <String>[]},
  };

  Future<void> mount(
    WidgetTester tester,
    Future<http.Response> Function(http.Request) respond,
  ) async {
    tester.view.physicalSize = const Size(1366, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = SeekerApi(
      MockClient(respond),
      () => const String.fromEnvironment('TEST_ACCESS_TOKEN'),
    );
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: SingleChildScrollView(child: TodayCard(onViewDrafts: () {})),
          ),
        ),
        GoRoute(
          path: '/seeker/analyse',
          builder: (_, state) => Scaffold(
            body: Text("Analysis ${state.uri.queryParameters['analysis']}"),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [seekerApiProvider.overrideWithValue(api)],
        child: MaterialApp.router(
          theme: buildAppTheme(GlassTokens.paper),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('empty today is kind and has no preference action', (
    tester,
  ) async {
    await mount(tester, (request) async {
      expectSync(request.method, 'GET');
      expectSync(request.url.path, '/seeker/today');
      return http.Response(jsonEncode(content()), 200);
    });
    expect(find.text('Today'), findsOneWidget);
    expect(
      find.text('Nothing needs your attention today. Go at your own pace.'),
      findsOneWidget,
    );
    expect(find.text('Not for me'), findsNothing);
    expect(find.text('Analyse a resume'), findsOneWidget);
  });

  testWidgets('loaded today gives reasons and all preparation types', (
    tester,
  ) async {
    await mount(
      tester,
      (_) async => http.Response(jsonEncode(content(loaded: true)), 200),
    );
    expect(find.text('Synthetic engineer'), findsNWidgets(2));
    expect(find.text('Fictional Studio'), findsOneWidget);
    expect(find.text('Covers 1 of 2 skills: Python'), findsOneWidget);
    expect(find.text('1 application draft to review'), findsOneWidget);
    expect(find.text('Due 29 Nov 2026'), findsOneWidget);
    expect(find.text('Drafts ready'), findsOneWidget);
    expect(find.text('Steps due'), findsOneWidget);
    expect(find.text('Application update'), findsOneWidget);
    expect(find.widgetWithText(StatusChip, 'Under review'), findsOneWidget);
    expect(find.text('Keep an example you are proud of.'), findsOneWidget);
    final marker = find.widgetWithText(StatusChip, 'Prepared automatically');
    expect(
      tester.getCenter(marker).dy,
      tester.getCenter(find.text('Today')).dy,
    );
    expect(
      tester.getCenter(marker).dy,
      tester.getCenter(find.text('You decide what to do next.')).dy,
    );
    expect(
      tester.getTopLeft(marker).dx,
      greaterThan(tester.getTopRight(find.text('Today')).dx),
    );
  });

  testWidgets('today shows core proof states and opens the latest analysis', (
    tester,
  ) async {
    final entry = sampleEntryV2();
    await mount(tester, (request) async {
      expectSync(request.url.path, '/seeker/today');
      return http.Response(
        jsonEncode({
          ...content(),
          'latest_analysis': {
            'id': entry['id'],
            'role': entry['role']['title'],
            'skills': entry['assessment']['skills_detail'],
          },
        }),
        200,
      );
    });
    expect(
      find.text(
        'You show 2 of 3 core skills for Data Analyst. Showing Tableau is worth the most: +6 points.',
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widgetList<SkillProofSlot>(find.byType(SkillProofSlot))
          .map((slot) => slot.found),
      ['work', 'listed', null],
    );
    expect(find.text('Python'), findsNothing);
    await tester.tap(find.text('See the whole gap'));
    await tester.pumpAndSettle();
    expect(find.text("Analysis ${entry['id']}"), findsOneWidget);
  });

  for (final withAnalysis in [false, true]) {
    testWidgets('today fits its columns at 1366 with analysis: $withAnalysis', (
      tester,
    ) async {
      final entry = sampleEntryV2();
      await mount(
        tester,
        (_) async => http.Response(
          jsonEncode({
            ...content(loaded: true),
            if (withAnalysis)
              'latest_analysis': {
                'id': entry['id'],
                'role': entry['role']['title'],
                'skills': entry['assessment']['skills_detail'],
              },
          }),
          200,
        ),
      );
      final action = find.widgetWithText(
        OutlinedButton,
        withAnalysis ? 'See the whole gap' : 'Analyse a resume',
      );
      final headings = [
        'Steps due',
        'Suggested job',
        'Drafts ready',
      ].map(find.text).toList();
      final headingStyle = tester.widget<Text>(headings.first).style;
      expect(headingStyle?.fontSize, 14);
      expect(headingStyle?.fontWeight, FontWeight.w600);
      expect(headingStyle?.color, GlassTokens.paper.textSub);
      final columns = headings.map((heading) {
        expect(tester.widget<Text>(heading).style, headingStyle);
        return tester.getRect(
          find.ancestor(of: heading, matching: find.byType(Column)).first,
        );
      }).toList();
      expect(columns.first.top, greaterThan(tester.getRect(action).bottom));
      for (final column in columns) {
        expect(column.top, columns.first.top);
        expect(column.width, closeTo(columns.first.width, 0.01));
        expect(column.height, columns.first.height);
      }
      expect(columns.first.right, lessThan(columns[1].left));
      expect(columns[1].right, lessThan(columns.last.left));
      expect(find.byType(VerticalDivider), findsNWidgets(2));
      expect(tester.getTopLeft(find.byType(Checkbox)).dx, columns.first.left);
      final actions = [
        find.widgetWithText(OutlinedButton, 'View job'),
        find.widgetWithText(TextButton, 'Not for me'),
        find.widgetWithText(OutlinedButton, 'Review draft'),
      ];
      for (final button in actions) {
        expect(tester.getSize(button).height, 32);
        expect(tester.getRect(button).bottom, columns.first.bottom);
      }
      for (final slot in find.byType(SkillProofSlot).evaluate()) {
        expect((slot.renderObject! as RenderBox).size.height, 28);
        expect(
          (slot.widget as SkillProofSlot).radius,
          BorderRadius.circular(6),
        );
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final skills in [null, <Object>[]]) {
    testWidgets('basic analysis offers a fresh analysis with skills: $skills', (
      tester,
    ) async {
      final data = content(loaded: true)
        ..['suggestions'] = []
        ..['latest_analysis'] = {
          'id': 'basic-analysis',
          'role': 'Supply Chain Executive',
          'skills': skills,
        };
      await mount(tester, (_) async => http.Response(jsonEncode(data), 200));
      expect(
        find.text(
          'Your latest analysis for Supply Chain Executive has no skill-by-skill detail. Analyse again to see your gap.',
        ),
        findsOneWidget,
      );
      expect(find.byType(SkillProofSlot), findsNothing);
      expect(find.text('See the whole gap'), findsNothing);
      expect(find.text('Suggested job'), findsNothing);
      final drafts = find.text('Drafts ready');
      final steps = find.text('Steps due');
      expect(tester.getRect(drafts).top, tester.getRect(steps).top);
      final draftsColumn = find
          .ancestor(of: drafts, matching: find.byType(Column))
          .first;
      final stepsColumn = find
          .ancestor(of: steps, matching: find.byType(Column))
          .first;
      expect(
        tester.getSize(draftsColumn).width,
        closeTo(tester.getSize(stepsColumn).width, 0.01),
      );
      expect(tester.getSize(draftsColumn).width, greaterThan(600));
      await tester.tap(find.text('Analyse a resume'));
      await tester.pumpAndSettle();
      expect(find.text('Analysis null'), findsOneWidget);
    });
  }

  testWidgets('only the matching active plan step can be checked', (
    tester,
  ) async {
    var completed = false;
    await mount(tester, (request) async {
      switch ((request.method, request.url.path)) {
        case ('GET', '/seeker/today'):
          return http.Response(
            jsonEncode({
              ...content(),
              'steps': [
                if (!completed) {'id': 'due-step', 'task': 'Practise SQL'},
                {'id': 'unknown-step', 'task': 'Review notes'},
              ],
            }),
            200,
          );
        case ('GET', '/seeker/missions'):
          return http.Response(
            jsonEncode([
              {
                'id': 'plan',
                'status': 'active',
                'steps_version': 3,
                'steps': [
                  {
                    'id': 'due-step',
                    'n': 2,
                    'status': completed ? 'done' : 'todo',
                  },
                ],
              },
            ]),
            200,
          );
        case ('POST', '/seeker/missions/plan/steps/2/done'):
          expectSync(jsonDecode(request.body), {'version': 3});
          expectSync(completed, isFalse);
          completed = true;
          return http.Response('{}', 200);
        default:
          fail('Unexpected request: ${request.method} ${request.url.path}');
      }
    });
    final boxes = find.byType(Checkbox);
    expect(tester.widget<Checkbox>(boxes.last).onChanged, isNull);
    expect(completed, isFalse);
    await tester.tap(boxes.first);
    await tester.pumpAndSettle();
    expect(completed, isTrue);
    expect(find.text('Practise SQL.'), findsNothing);
    expect(boxes, findsOneWidget);
  });

  testWidgets('error retries without inventing an empty summary', (
    tester,
  ) async {
    var fail = true;
    await mount(
      tester,
      (_) async => fail
          ? http.Response('{}', 503)
          : http.Response(jsonEncode(content()), 200),
    );
    expect(find.text('Try again'), findsOneWidget);
    expect(find.textContaining('Nothing needs your attention'), findsNothing);
    fail = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nothing needs your attention'), findsOneWidget);
  });

  testWidgets('preview and cancel never save; confirm and undo are explicit', (
    tester,
  ) async {
    final writes = <String>[];
    var preferences = <String>[];
    var version = 1;
    await mount(tester, (request) async {
      if (request.method == 'GET') {
        final data = content(loaded: true);
        data['preferences'] = {
          'version': version,
          'ignored_skill_gaps': preferences,
        };
        return http.Response(jsonEncode(data), 200);
      }
      writes.add(request.url.path);
      if (request.url.path == '/seeker/helper-preferences') {
        expectSync(jsonDecode(request.body), {
          'skill': 'sql',
          'expected_version': 1,
          'confirmed': true,
        });
        preferences = ['sql'];
        version = 2;
        return http.Response(
          jsonEncode({'id': 'saved-edit', 'version': version}),
          200,
        );
      }
      expectSync(
        request.url.path,
        '/seeker/helper-preferences/saved-edit/undo',
      );
      preferences = [];
      version = 3;
      return http.Response(
        jsonEncode({'version': version, 'ignored_skill_gaps': preferences}),
        200,
      );
    });
    await tester.tap(find.text('Not for me'));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    expect(find.text('Review your preference'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    await tester.tap(find.text('Not for me'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm preference'));
    await tester.pumpAndSettle();
    expect(writes, ['/seeker/helper-preferences']);
    expect(find.text('Acknowledged skill gaps: SQL'), findsOneWidget);
    expect(find.text('Synthetic engineer'), findsNWidgets(2));
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(writes.length, 2);
    expect(find.text('Acknowledged skill gaps: SQL'), findsNothing);
    expect(find.text('Your previous preference was restored.'), findsOneWidget);
    expect(find.text('Synthetic engineer'), findsNWidgets(2));
  });
  testWidgets(
    'today uses sections without empty skill labels or double stops at 1280',
    (tester) async {
      await mount(tester, (request) async {
        expectSync(request.method, 'GET');
        expectSync(request.url.path, '/seeker/today');
        final data = content(loaded: true);
        ((data['suggestions'] as List).first['reason']
                as Map)['missing_skills'] =
            [];
        data['steps'] = [
          {
            'task': 'Write a fictional SQL practice example.',
            'due': '2026-11-30',
          },
        ];
        return http.Response(jsonEncode(data), 200);
      });
      tester.view.physicalSize = const Size(1280, 900);
      await tester.pumpAndSettle();
      for (final section in ['Suggested job', 'Drafts ready', 'Steps due']) {
        expect(find.text(section), findsOneWidget);
      }
      expect(find.text('Advice'), findsNothing);
      expect(find.text('Due 30 Nov 2026'), findsOneWidget);
      expect(find.byType(Checkbox), findsOneWidget);
      for (final text in tester.widgetList<Text>(find.byType(Text))) {
        expect(text.data ?? '', isNot(contains('..')));
      }
      expect(tester.takeException(), isNull);
    },
  );
}
