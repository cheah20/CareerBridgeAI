import 'dart:convert';
import 'dart:typed_data';

import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/app/theme/fathiyah_palette.dart';
import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/core/widgets/page_parts.dart';
import 'package:careerbridge_ai/core/widgets/glass.dart';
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
  bool empty = false;
  final profile = <String, dynamic>{
    'headline': 'Graduate',
    'summary': '',
    'skills': ['SQL'],
    'languages': [],
    'language_levels': [],
    'education': [],
    'experience': [],
    'certifications': [],
    'open_to_work': false,
    'years_experience': null,
    'preferred_locations': [],
    'name': 'Aina Rahman',
    'location': 'Kuala Lumpur',
  };
  final suggested = <String>[];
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
    if (path == '/today') {
      return {
        'marker': 'Prepared automatically',
        'suggestions': [],
        'drafts': [],
        'steps': [],
        'updates': [],
        'advice': [],
        'preferences': {'version': 1, 'ignored_skill_gaps': []},
      };
    }
    if (path == '/drafts') {
      if (empty || writes.any((w) => '${w['path']}'.endsWith('/dismiss'))) {
        return [];
      }
      return [
        {
          'id': 'draft',
          'job_title': 'Junior reporting analyst',
          'draft': 'Dear hiring team, I have used SQL at work.',
          'claims': [
            {
              'skill': 'SQL',
              'evidence': 'work',
              'source': 'your resume analysis',
            },
          ],
          'missing_skills': ['Python'],
          'marker': 'Prepared automatically',
          'state': 'stale',
        },
      ];
    }
    if (path == '/skills') {
      return {
        'names': [
          'Excel',
          'Flutter',
          'Node.js',
          'Power BI',
          'Python',
          'React',
          'SQL',
        ],
        'aliases': {
          'nodejs': 'Node.js',
          'powerbi': 'Power BI',
          'reactjs': 'React',
        },
      };
    }
    if (path == '/logbook') {
      return empty
          ? []
          : [
              {'id': 'analysis', 'score': 73},
            ];
    }
    if (path == '/logbook/analysis') {
      return {
        'profile': {'skills': suggested},
      };
    }
    if (path == '/jobs/recommended?limit=3') {
      return empty
          ? []
          : [
              {'id': 'job', 'title': 'Data analyst', 'location': 'Remote'},
            ];
    }
    if (path == '/applications?limit=100&offset=0') {
      return empty
          ? []
          : [
              {'id': 'application'},
            ];
    }
    if (path == '/profile') return Map<String, dynamic>.from(profile);
    if (path == '/resumes') {
      if (empty) return [];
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
  Widget page, {
  double width = 1280,
  double height = 1600,
  EdgeInsets padding = const EdgeInsets.fromLTRB(272, 28, 40, 48),
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        seekerApiProvider.overrideWithValue(api),
        sessionProvider.overrideWith(GuestSession.new),
      ],
      child: MaterialApp(
        theme: buildAppTheme(GlassTokens.paper),
        // the empty-state illustration loops; reduced motion lets pumpAndSettle finish
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Padding(padding: padding, child: page),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final (title, page) in <(String, Widget)>[
    ('Welcome back', const SeekerOverviewPage()),
    ('Resume profile', const ResumeProfilePage()),
    ('Your Learning Roadmap', const MissionPage()),
    ('Interview Practice Questions', const MissionPage(interview: true)),
  ]) {
    testWidgets('$title fits beside the sidebar at 1280 pixels', (
      tester,
    ) async {
      final api = FakeSeekerApi();
      await showPage(tester, api, page);
      expect(find.text(title), findsOneWidget);
      expect(appFont, 'Inter');
      final titleText = find.descendant(
        of: find.text(title),
        matching: find.byType(RichText),
      );
      expect(
        tester.widget<RichText>(titleText).text.style?.fontFamily,
        'Inter',
      );
      for (final element in find.byType(Text).evaluate()) {
        final paragraph = find.descendant(
          of: find.byWidget(element.widget),
          matching: find.byType(RichText),
        );
        for (final richText in tester.widgetList<RichText>(paragraph)) {
          expect(richText.text.style?.fontFamily, anyOf(isNull, 'Inter'));
        }
      }
      expect(tester.takeException(), isNull);
      expect(api.writes, isEmpty);
    });
  }

  testWidgets('overview counts come from saved records', (tester) async {
    final api = FakeSeekerApi();
    await showPage(tester, api, const SeekerOverviewPage());
    final strips = tester.widgetList<StatStrip>(find.byType(StatStrip));
    final activity = strips.singleWhere((strip) => strip.items.length == 4);
    expect(activity.items.map((item) => item.label), [
      'Active plans',
      'Steps done',
      'Skills practised',
      'Saved resumes',
    ]);
    expect(activity.items.last.value, '1');
    for (final link in [
      'My applications',
      'Browse jobs',
      'Resume profile',
      'Learning roadmap',
      'Interview prep',
    ]) {
      expect(find.widgetWithText(TextButton, link), findsNothing);
    }
    expect(find.text('Latest analysis'), findsOneWidget);
    expect(find.text('73'), findsOneWidget);
    expect(find.text('Applications'), findsOneWidget);
    expect(find.text('Data analyst'), findsOneWidget);
    expect(find.text('Upload a resume'), findsOneWidget);
    expect(api.writes, isEmpty);
    expect(find.text('1 total steps'), findsOneWidget);
    expect(find.text('1 prepared skills'), findsOneWidget);
  });

  testWidgets('home shows honest empty and error states', (tester) async {
    final api = FakeSeekerApi()..empty = true;
    await showPage(tester, api, const SeekerOverviewPage());
    expect(find.text('Applications'), findsOneWidget);
    expect(find.text('0'), findsWidgets);
    expect(find.text('Not analysed yet'), findsOneWidget);
    expect(find.textContaining('No recommendations yet.'), findsOneWidget);
    expect(find.text('Data analyst'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    api.fail = true;
    await showPage(tester, api, const SeekerOverviewPage());
    expect(find.textContaining('Please try again.'), findsWidgets);
    expect(find.text('Applications'), findsNothing);
    expect(api.writes, isEmpty);
  });

  testWidgets('profile cards and action row fit at 1366 pixels', (
    tester,
  ) async {
    final api = FakeSeekerApi();
    api.profile['experience'] = [
      {'title': 'Analyst', 'start': '2024-01', 'end': '2024-10'},
    ];
    api.profile['languages'] = ['Malay'];
    await showPage(tester, api, const ResumeProfilePage(), width: 1366);
    expect(find.text('Start date: Jan 2024'), findsOneWidget);
    expect(find.text('End date: Oct 2024'), findsOneWidget);
    expect(find.text('Malay'), findsOneWidget);
    await tester.ensureVisible(find.text('Edit experience'));
    await tester.tap(find.text('Edit experience'));
    await tester.pumpAndSettle();
    final add = find.widgetWithText(OutlinedButton, 'Add experience');
    final years = find.widgetWithText(TextField, 'Years of experience');
    expect(tester.getRect(add).bottom, lessThan(tester.getRect(years).top));
    final experience = find
        .ancestor(of: add, matching: find.byType(GlassCard))
        .first;
    final preferences = find
        .ancestor(of: years, matching: find.byType(GlassCard))
        .first;
    expect(
      tester.getRect(experience).bottom,
      lessThan(tester.getRect(preferences).top),
    );
    final remove = find.widgetWithText(OutlinedButton, 'Remove');
    final start = find.widgetWithText(OutlinedButton, 'Start date: Jan 2024');
    expect(tester.getRect(remove).bottom, lessThan(tester.getRect(start).top));
    await tester.ensureVisible(start);
    await tester.tap(start);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<int>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Feb').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose month'));
    await tester.pumpAndSettle();
    expect(find.text('Start date: Feb 2024'), findsOneWidget);
    expect(api.writes, isEmpty);
    final compare = find.widgetWithText(
      OutlinedButton,
      'Compare latest analysis',
    );
    final save = find.widgetWithText(FilledButton, 'Save profile');
    expect(tester.getCenter(compare).dy, tester.getCenter(save).dy);
    expect(tester.getRect(compare).right, lessThan(tester.getRect(save).left));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    final body = api.writes.single['body'] as Map;
    expect(body['experience'].single['start'], '2024-02');
    expect(body['experience'].single['end'], '2024-10');
    expect(body['languages'], ['Malay']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('profile view uses muted empty values and plain labels', (
    tester,
  ) async {
    final api = FakeSeekerApi();
    api.profile['education'] = [
      {'institution': 'Example College', 'end_year': null},
    ];
    api.profile['experience'] = [
      {
        'title': 'Analyst',
        'highlights': ['Built reports', 'Reviewed results'],
      },
    ];
    await showPage(tester, api, const ResumeProfilePage(), width: 1366);

    final graduation = tester.widget<Text>(
      find.text('Graduation year: Not added yet'),
    );
    final value = (graduation.textSpan! as TextSpan).children!.last;
    expect(value.style?.color, FathiyahPalette.muted);
    expect(find.text('Not added yet'), findsOneWidget);
    expect(find.textContaining('None'), findsNothing);
    expect(
      find.text('Highlights\nBuilt reports\nReviewed results'),
      findsOneWidget,
    );
    expect(find.textContaining('(one per line)'), findsNothing);

    await tester.ensureVisible(find.text('Edit experience'));
    await tester.tap(find.text('Edit experience'));
    await tester.pumpAndSettle();
    expect(find.text('Highlights (one per line)'), findsOneWidget);

    final compare = find.text('Compare latest analysis');
    await tester.ensureVisible(compare);
    await tester.tap(compare);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(CheckboxListTile, 'Skills'), findsOneWidget);
    expect(
      find.widgetWithText(CheckboxListTile, 'Skills (comma separated)'),
      findsNothing,
    );
    expect(api.writes, isEmpty);
  });

  testWidgets('profile shows empty sections and read errors without saves', (
    tester,
  ) async {
    final api = FakeSeekerApi()..empty = true;
    await showPage(tester, api, const ResumeProfilePage());
    expect(find.text('No saved resumes yet.'), findsOneWidget);
    expect(find.text('No education saved yet.'), findsOneWidget);
    expect(find.text('No experience saved yet.'), findsOneWidget);
    expect(api.writes, isEmpty);
    await tester.pumpWidget(const SizedBox());
    api.fail = true;
    await showPage(tester, api, const ResumeProfilePage());
    expect(find.textContaining('Please try again.'), findsWidgets);
    expect(find.text('Save profile'), findsNothing);
    expect(api.writes, isEmpty);
  });

  testWidgets(
    'a prepared draft shows its sources and is only dismissed by the seeker',
    (tester) async {
      final api = FakeSeekerApi();
      await showPage(tester, api, const SeekerOverviewPage());
      expect(find.text('Drafts ready for you'), findsOneWidget);
      expect(
        find.text('Dear hiring team, I have used SQL at work.'),
        findsOneWidget,
      );
      expect(
        find.text('SQL: used at work in your resume analysis'),
        findsOneWidget,
      );
      expect(
        find.text('These skills are not claimed as experience: Python'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Your profile or the job changed'),
        findsOneWidget,
      );
      expect(find.textContaining('Nothing is sent or applied'), findsOneWidget);
      expect(api.writes, isEmpty);
      await tester.ensureVisible(find.text('Dismiss'));
      await tester.tap(find.text('Dismiss'));
      await tester.pumpAndSettle();
      expect(api.writes.single, {
        'path': '/drafts/draft/dismiss',
        'method': 'POST',
        'body': null,
      });
      expect(
        find.text('Dear hiring team, I have used SQL at work.'),
        findsNothing,
      );
    },
  );

  testWidgets(
    'resume deletion can be undone, then goes out after the countdown',
    (tester) async {
      final api = FakeSeekerApi();
      await showPage(tester, api, const ResumeProfilePage());
      expect(
        find.textContaining('also removes its saved analyses'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Delete resume'));
      await tester.pump();
      expect(find.text('Undo'), findsOneWidget);
      expect(api.writes, isEmpty);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(api.writes, isEmpty);
      expect(find.text('No saved resumes yet.'), findsNothing);
      await tester.tap(find.byTooltip('Delete resume'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      expect(api.writes, isEmpty);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(api.writes.single['method'], 'DELETE');
      expect(api.writes.single['path'], '/resumes/resume');
      expect(find.text('No saved resumes yet.'), findsOneWidget);
      expect(find.text('Undo'), findsNothing);
    },
  );

  testWidgets(
    'a failed resume deletion shows the error and brings the row back',
    (tester) async {
      final api = FakeSeekerApi();
      await showPage(tester, api, const ResumeProfilePage());
      await tester.tap(find.byTooltip('Delete resume'));
      await tester.pump();
      api.fail = true;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.textContaining('Please try again.'), findsWidgets);
      expect(find.text('example.pdf'), findsOneWidget);
      expect(find.text('No saved resumes yet.'), findsNothing);
    },
  );

  testWidgets('leaving the page sends the pending resume deletion', (
    tester,
  ) async {
    final api = FakeSeekerApi();
    await showPage(tester, api, const ResumeProfilePage());
    await tester.tap(find.byTooltip('Delete resume'));
    await tester.pump();
    expect(api.writes, isEmpty);
    await tester.pumpWidget(const SizedBox());
    expect(api.writes.single['method'], 'DELETE');
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('a failed deletion after leaving the page is not uncaught', (
    tester,
  ) async {
    final api = FakeSeekerApi();
    await showPage(tester, api, const ResumeProfilePage());
    await tester.tap(find.byTooltip('Delete resume'));
    await tester.pump();
    api.fail = true;
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(tester.takeException(), isNull);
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

  testWidgets('skill search maps an alias and free text is marked', (
    tester,
  ) async {
    final api = FakeSeekerApi();
    api.profile['skills'] = [];
    await showPage(tester, api, const ResumeProfilePage(), width: 1366);
    await tester.ensureVisible(find.text('Edit skills'));
    await tester.tap(find.text('Edit skills'));
    await tester.pumpAndSettle();
    final search = find.widgetWithText(TextField, 'Search skills');
    await tester.enterText(search, 'reactj');
    await tester.pump();
    expect(find.text('React'), findsOneWidget);
    await tester.tap(find.text('React'));
    await tester.pumpAndSettle();
    expect(find.text('React'), findsOneWidget);

    await tester.enterText(search, 'reactjs');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('React'), findsOneWidget);

    await tester.enterText(search, 'quantum knitting');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('quantum knitting'), findsOneWidget);
    expect(find.text('Not in catalogue'), findsOneWidget);
    expect(find.textContaining('not used for matching'), findsOneWidget);

    await tester.ensureVisible(find.text('Save profile'));
    await tester.tap(find.text('Save profile'));
    await tester.pumpAndSettle();
    final body = api.writes.single['body'] as Map;
    expect(body['skills'], ['React', 'quantum knitting']);
  });

  testWidgets('done editing saves the section', (tester) async {
    final api = FakeSeekerApi();
    api.profile['skills'] = [];
    await showPage(tester, api, const ResumeProfilePage(), width: 1366);
    await tester.ensureVisible(find.text('Edit skills'));
    await tester.tap(find.text('Edit skills'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Search skills'),
      'reactj',
    );
    await tester.pump();
    await tester.tap(find.text('React'));
    await tester.pumpAndSettle();
    expect(api.writes, isEmpty);
    await tester.tap(find.text('Done editing'));
    await tester.pumpAndSettle();
    expect((api.writes.single['body'] as Map)['skills'], ['React']);
  });

  testWidgets('language picker sets levels and accepts free text', (
    tester,
  ) async {
    final api = FakeSeekerApi();
    await showPage(tester, api, const ResumeProfilePage(), width: 1366);
    await tester.ensureVisible(find.text('Edit languages'));
    await tester.tap(find.text('Edit languages'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ActionChip, 'Mandarin'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Professional').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Add a language'),
      'Klingon',
    );
    await tester.tap(find.byTooltip('Add language'));
    await tester.pumpAndSettle();
    expect(find.text('Klingon'), findsOneWidget);
    await tester.ensureVisible(find.text('Save profile'));
    await tester.tap(find.text('Save profile'));
    await tester.pumpAndSettle();
    final body = api.writes.single['body'] as Map;
    expect(body['languages'], ['Mandarin', 'Klingon']);
    expect(body['language_levels'], [
      {'name': 'Mandarin', 'level': 'Professional'},
      {'name': 'Klingon', 'level': null},
    ]);
    await tester.tap(find.text('Done editing'));
    await tester.pumpAndSettle();
    expect(find.text('Mandarin'), findsOneWidget);
    expect(find.text('Professional'), findsOneWidget);
    expect(find.text('Klingon'), findsOneWidget);
  });

  testWidgets('suggested skills can all be added', (tester) async {
    final api = FakeSeekerApi();
    api.suggested.addAll(['Python', 'Excel', 'SQL']);
    await showPage(tester, api, const ResumeProfilePage(), width: 1366);
    expect(find.text('Suggested from your resume'), findsOneWidget);
    expect(find.text('Python'), findsOneWidget);
    expect(find.text('Excel'), findsOneWidget);
    expect(find.text('SQL'), findsOneWidget);
    await tester.ensureVisible(find.text('Add all'));
    await tester.tap(find.text('Add all'));
    await tester.pumpAndSettle();
    expect(find.text('Python'), findsOneWidget);
    expect(find.text('Excel'), findsOneWidget);
    expect(find.text('Add all'), findsNothing);
    await tester.ensureVisible(find.text('Save profile'));
    await tester.tap(find.text('Save profile'));
    await tester.pumpAndSettle();
    final body = api.writes.single['body'] as Map;
    expect(body['skills'], ['SQL', 'Python', 'Excel']);
  });

  testWidgets('headline and certifications save from their sections', (
    tester,
  ) async {
    final api = FakeSeekerApi();
    api.profile['certifications'] = [
      {'name': 'Cloud certificate', 'issuer': 'Example', 'year': 2025},
    ];
    await showPage(tester, api, const ResumeProfilePage(), width: 1366);
    expect(find.text('Cloud certificate'), findsOneWidget);
    expect(find.text('Example · 2025'), findsOneWidget);
    await tester.ensureVisible(find.text('Edit headline'));
    await tester.tap(find.text('Edit headline'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Headline'),
      'Junior analyst',
    );
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('Open to work'), findsOneWidget);
    await tester.tap(find.text('Done editing'));
    await tester.pumpAndSettle();
    expect(find.text('Open to work'), findsOneWidget);
    await tester.ensureVisible(find.text('Edit certifications'));
    await tester.tap(find.text('Edit certifications'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Year'), '2026');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save profile'));
    await tester.tap(find.text('Save profile'));
    await tester.pumpAndSettle();
    final body = api.writes.last['body'] as Map;
    expect(body['headline'], 'Junior analyst');
    expect(body['open_to_work'], isTrue);
    expect(body['certifications'], [
      {'name': 'Cloud certificate', 'issuer': 'Example', 'year': 2026},
    ]);
  });

  testWidgets('profile is one column on a phone without overflow', (
    tester,
  ) async {
    final api = FakeSeekerApi();
    api.profile.addAll({
      'name': 'Aina Rahman',
      'location': 'Kuala Lumpur',
      'summary': 'Graduate analyst who likes clean data.',
      'open_to_work': true,
      'skills': ['SQL', 'React'],
      'language_levels': [
        {'name': 'Malay', 'level': 'Native'},
      ],
      'languages': ['Malay'],
      'education': [
        {'level': 'Diploma', 'institution': 'Example College'},
      ],
      'experience': [
        {'title': 'Analyst', 'organisation': 'Example Corp'},
      ],
      'certifications': [
        {'name': 'Cloud certificate', 'issuer': 'Example', 'year': 2025},
      ],
      'years_experience': 2,
      'preferred_locations': ['Kuala Lumpur'],
    });
    await showPage(
      tester,
      api,
      const ResumeProfilePage(),
      width: 390,
      height: 844,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
    );
    final header = find.ancestor(
      of: find.text('Aina Rahman'),
      matching: find.byType(GlassCard),
    );
    final completeness = find.ancestor(
      of: find.text('Profile completeness'),
      matching: find.byType(GlassCard),
    );
    expect(
      tester.getRect(header).left,
      closeTo(tester.getRect(completeness).left, 0.5),
    );
    expect(
      tester.getTopLeft(completeness).dy,
      greaterThan(tester.getRect(header).bottom),
    );
    expect(find.text('Open to work'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('profile is two columns on desktop', (tester) async {
    final api = FakeSeekerApi();
    await showPage(
      tester,
      api,
      const ResumeProfilePage(),
      width: 1280,
      height: 800,
    );
    final header = find.ancestor(
      of: find.text('Aina Rahman'),
      matching: find.byType(GlassCard),
    );
    final completeness = find.ancestor(
      of: find.text('Profile completeness'),
      matching: find.byType(GlassCard),
    );
    expect(
      tester.getRect(completeness).left,
      greaterThan(tester.getRect(header).right),
    );
    expect(
      tester.getTopLeft(completeness).dy,
      closeTo(tester.getTopLeft(header).dy, 1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('roadmap submits the displayed step version', (tester) async {
    final api = FakeSeekerApi();
    await showPage(tester, api, const MissionPage());
    expect(find.text('Build a query'), findsOneWidget);
    await tester.ensureVisible(find.text('Build a query'));
    await tester.tap(find.text('Build a query'));
    await tester.pumpAndSettle();
    expect(api.writes.single['path'], '/missions/mission/steps/1/done');
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      isTrue,
    );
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

  test(
    'proof adapter scopes multipart writes and refuses invalid files',
    () async {
      final seen = <http.Request>[];
      final api = SeekerApi(
        MockClient((request) async {
          seen.add(request);
          expect(request.url.path, '/recruiter/company/proof');
          expect(request.url.queryParameters, {'company_id': 'company'});
          expect(request.headers['Authorization'], isNotNull);
          expect(
            request.headers['content-type'],
            contains('multipart/form-data'),
          );
          expect(request.body, contains('application/pdf'));
          return http.Response('{}', 200);
        }),
        () => const String.fromEnvironment('TEST_ACCESS_TOKEN'),
      );
      await expectLater(
        api.uploadProof('company', Uint8List.fromList([1]), 'html'),
        throwsException,
      );
      await expectLater(
        api.uploadProof('company', Uint8List.fromList([1]), 'webp'),
        throwsException,
      );
      await expectLater(
        api.uploadProof('company', Uint8List(5 * 1024 * 1024 + 1), 'pdf'),
        throwsException,
      );
      expect(seen, isEmpty);
      await api.uploadProof(
        'company',
        Uint8List.fromList(utf8.encode('%PDF-1.7')),
        'pdf',
      );
      expect(seen, hasLength(1));
    },
  );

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
