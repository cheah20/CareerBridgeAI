import 'dart:convert';

import 'package:careerbridge_ai/features/admin/brain_page.dart';
import 'package:careerbridge_ai/features/auth/session.dart';
import 'package:careerbridge_ai/features/seeker/seeker_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class SignedIn extends SessionNotifier {
  SignedIn(this.role);
  final UserRole role;

  @override
  Session build() => Session(status: SessionStatus.signedIn, role: role, superAdmin: true);
}

Map run(
  String id,
  String agent,
  String role,
  String lane,
  List<String> steps,
) => {
  'id': id,
  'short': id.substring(0, 8),
  'kind': 'run',
  'agent': agent,
  'role': role,
  'lane': lane,
  'status': 'running',
  'started_at': '2026-12-12T08:00:00+00:00',
  'updated_at': '2026-12-12T08:0${steps.length}:00+00:00',
  'model_calls': 1,
  'tokens': 10,
  'steps': [
    for (final (i, tool) in steps.indexed)
      {
        'n': i + 1,
        'tool': tool,
        'status': i == steps.length - 1 ? 'waiting' : 'ok',
        'ms': 100 * (i + 1),
        'tries': 1,
        'at': '2026-12-12T08:00:0$i+00:00',
        'summary': i == steps.length - 1
            ? 'Waiting for a person'
            : 'Step completed',
      },
  ],
};

Map graph(List<Map> runs, {String now = '2026-12-12T08:10:00+00:00'}) => {
  'now': now,
  'online': true,
  'roles': [
    {'id': 'job_seeker', 'title': 'Job seeker'},
    {'id': 'recruiter', 'title': 'Recruiter'},
  ],
  'runs': runs,
  'events': [],
  'needs_review': [
    {
      'id': 'r1',
      'short': 'r1',
      'kind': 'run',
      'agent': 'recruitment',
      'reason': 'approval',
      'at': now,
    },
  ],
  'stats': {'runs_today': runs.length, 'waiting': 1, 'failed_today': 0},
};

final coach = run('coach0001aaaa', 'career_coach', 'job_seeker', 'coach', [
  'read_resume',
  'find_role',
]);
final recruit = run(
  'recruit001bbbb',
  'recruitment',
  'recruiter',
  'recruitment',
  ['read_application', 'extract_job_skills', 'check_evidence', 'approval'],
);

Future<List<Uri>> pumpBrain(
  WidgetTester tester,
  Map Function(Uri) reply,
) async {
  final requests = <Uri>[];
  tester.view.physicalSize = const Size(1440, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final client = MockClient((request) async {
    requests.add(request.url);
    return http.Response(jsonEncode(reply(request.url)), 200);
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sessionProvider.overrideWith(() => SignedIn(UserRole.admin)),
        seekerApiProvider.overrideWithValue(SeekerApi(client, () => 'token')),
      ],
      child: const MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: BrainPage())),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return requests;
}

BrainPageState page(WidgetTester tester) =>
    tester.state<BrainPageState>(find.byType(BrainPage));

Future<void> finish(WidgetTester tester) => tester.pumpWidget(const SizedBox());

void main() {
  testWidgets('renders roles, runs and dots from the data', (tester) async {
    final requests = await pumpBrain(tester, (_) => graph([coach, recruit]));
    expect(requests.single.path, '/admin/brain');
    expect(requests.single.queryParameters, isEmpty);
    final layout = page(tester).layout;
    expect(layout.blocks.map((b) => b.role['title']), [
      'Job seeker',
      'Recruiter',
    ]);
    expect(layout.blocks.expand((b) => b.rows).map((r) => r.item['id']), [
      'coach0001aaaa',
      'recruit001bbbb',
    ]);
    expect(layout.dot('recruit001bbbb', 3), isNotNull);
    expect(find.text('Needs your review'), findsOneWidget);
    expect(find.textContaining('recruitment r1'), findsOneWidget);
    expect(find.byKey(const ValueKey('brain-canvas')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('clicking a dot shows that step', (tester) async {
    await pumpBrain(tester, (_) => graph([coach, recruit]));
    final dot = page(tester).layout.dot('recruit001bbbb', 2)!;
    final canvas = find.byKey(const ValueKey('brain-canvas'));
    await tester.tapAt(tester.getTopLeft(canvas) + dot);
    await tester.pump();
    expect(find.textContaining('3. check evidence'), findsOneWidget);
    expect(find.textContaining('300 ms'), findsOneWidget);
    expect(find.textContaining('Step completed'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('new activity appears after a poll', (tester) async {
    final later = run('newrun0001cccc', 'career_coach', 'job_seeker', 'coach', [
      'read_resume',
    ]);
    final requests = await pumpBrain(
      tester,
      (url) => url.queryParameters.containsKey('since')
          ? graph([later], now: '2026-12-12T08:11:00+00:00')
          : graph([coach]),
    );
    expect(page(tester).layout.label('newrun0001cccc'), isNull);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(requests.last.queryParameters['since'], '2026-12-12T08:10:00+00:00');
    expect(page(tester).layout.label('newrun0001cccc'), isNotNull);
    expect(page(tester).layout.label('coach0001aaaa'), isNotNull);
    await finish(tester);
  });

  testWidgets('non admins do not see the page', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith(() => SignedIn(UserRole.recruiter)),
        ],
        child: const MaterialApp(home: Scaffold(body: BrainPage())),
      ),
    );
    await tester.pump();
    expect(find.text('You do not have access to this page.'), findsOneWidget);
  });
}
