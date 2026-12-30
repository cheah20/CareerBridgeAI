import 'dart:async';
import 'dart:convert';

import 'package:careerbridge_ai/app/router.dart';
import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/core/widgets/first_run.dart';
import 'package:careerbridge_ai/core/widgets/record_widgets.dart';
import 'package:careerbridge_ai/core/widgets/skeleton.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/auth/session.dart';
import 'package:careerbridge_ai/features/jobs/applications_page.dart';
import 'package:careerbridge_ai/features/jobs/job_browse_page.dart';
import 'package:careerbridge_ai/features/jobs/job_detail_page.dart';
import 'package:careerbridge_ai/features/jobs/talent_pool_page.dart';
import 'package:careerbridge_ai/features/shell/nav_items.dart';
import 'package:careerbridge_ai/features/jobs/jobs_api.dart';
import 'package:careerbridge_ai/features/jobs/job_widgets.dart';
import 'package:careerbridge_ai/features/jobs/record_form.dart';
import 'package:careerbridge_ai/features/jobs/recruiter_workspace.dart';
import 'package:careerbridge_ai/features/recruiter/job_form_page.dart';
import 'package:careerbridge_ai/features/seeker/seeker_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const companyId = '10000000-0000-4000-8000-000000000001';
const jobId = '20000000-0000-4000-8000-000000000001';
const applicationId = '30000000-0000-4000-8000-000000000001';
const secondApplicationId = '30000000-0000-4000-8000-000000000002';
const resumeId = '40000000-0000-4000-8000-000000000001';
const requestId = '50000000-0000-4000-8000-000000000001';
const runId = '60000000-0000-4000-8000-000000000001';

class SignedSession extends SessionNotifier {
  SignedSession([this.role = UserRole.recruiter]);
  final UserRole role;
  void changeAccount() => state = const Session(
    status: SessionStatus.signedIn,
    role: UserRole.recruiter,
    email: 'another@example.test',
  );
  @override
  Session build() => Session(status: SessionStatus.signedIn, role: role);
}

Map<String, dynamic> job({String status = 'published'}) => {
  'id': jobId,
  'company_id': companyId,
  'title': 'Sample engineer',
  'description': 'Build accessible tools.',
  'location': 'Singapore',
  'work_type': 'full_time',
  'work_mode': 'hybrid',
  'experience_level': 'junior',
  'required_skills': ['Dart'],
  'education_requirement': null,
  'industry': null,
  'vacancy_count': 1,
  'application_deadline': '2090-12-15',
  'status': status,
};
Map<String, dynamic> application({String status = 'applied'}) => {
  'id': applicationId,
  'job_id': jobId,
  'applicant_name': 'Synthetic Rowan',
  'job_title': 'Sample engineer',
  'company_name': 'Example company',
  'status': status,
  'applied_at': '2026-11-10T08:00:00Z',
};
Map<String, dynamic> question({bool shared = false}) => {
  'id': requestId,
  'application_id': applicationId,
  'skill': 'Dart',
  'draft': 'Describe a Dart project.',
  'version': 3,
  'shared_at': shared ? '2026-11-10T08:30:00Z' : null,
  'replied_at': null,
  'reply': null,
};

class ContractServer {
  final seen = <http.Request>[];
  int memberships = 1;
  bool fail = false;
  String? failPath;
  int failCode = 403;
  String failBody = '{}';
  bool empty = false;
  bool shared = false;
  String status = 'applied';
  String? rejectionReason;
  String jobStatus = 'draft';
  String companyStatus = 'verified';
  int resumes = 1;
  bool appliesWithNote = false;
  double coverage = .5;
  bool autoReports = false;
  bool emailConfigured = true;
  bool emailed = false;
  String resumeMime = 'text/plain';
  List<int> resumeBytes = utf8.encode('Sample resume text');
  bool resumeFails = false;
  bool unscored = false;
  Map<String, dynamic>? closeMatch;
  String description = 'Build accessible tools.';
  Map<String, dynamic> resumeText = {
    'text': 'Sample resume text',
    'mime_type': 'text/plain',
    'file_removed': false,
  };
  Map<String, dynamic> get emailDraft => {
    'available': emailConfigured,
    'history_id': status == 'applied' ? null : 7,
    'kind': status == 'interview' ? 'interview_arranged' : 'status_changed',
    'subject': 'An update on your application for Sample engineer',
    'body':
        'Hi Aina,\n\nYour application is now ${status.replaceAll('_', ' ')}.',
    'sent': emailed,
  };
  Completer<http.Response>? pending;
  Future<http.Response> respond(http.Request request) async {
    seen.add(request);
    if (pending != null) return pending!.future;
    if (fail) return http.Response('unavailable', 503);
    final path = request.url.path;
    final method = request.method;
    expectSync(request.url.toString().contains('Bearer'), isFalse);
    expectSync(
      request.url.queryParameters.containsKey('access_token'),
      isFalse,
    );
    if (!path.startsWith('/jobs')) {
      expectSync(request.headers['Authorization'], isNotEmpty);
    }
    if (path == failPath) return http.Response(failBody, failCode);
    dynamic value;
    if (path.startsWith('/recruiter/') && path != '/recruiter/companies') {
      expectSync(request.url.queryParameters['company_id'], companyId);
    }
    if (path == '/recruiter/companies') {
      value = [
        for (var i = 0; i < memberships; i++)
          {
            'id': i == 0 ? companyId : secondApplicationId,
            'name': i == 0 ? 'Example company' : 'Second company',
            'verification_status': 'pending',
          },
      ];
    } else if (path == '/jobs' || path == '/seeker/jobs/recommended') {
      expectSync(request.url.queryParameters['limit'], '100');
      expectSync(request.url.queryParameters['offset'], '0');
      value = empty || request.url.queryParameters['location'] == 'Penang'
          ? []
          : [path == '/jobs' ? job() : seekerJob()];
    } else if (path == '/seeker/external-jobs') {
      value = [];
    } else if (path == '/jobs/$jobId') {
      value = job();
    } else if (path == '/seeker/jobs/$jobId') {
      value = seekerJob();
    } else if (path == '/recruiter/talent-pool') {
      expectSync(method, 'POST');
      final body = jsonDecode(request.body) as Map;
      expectSync(body['experience_level'], 'junior');
      expectSync(body['location'], 'Singapore');
      final skills = body['skills'] as List;
      expectSync(skills, anyOf(isEmpty, equals(['Dart'])));
      value = {
        'pool': {'count': 20, 'hidden': false},
        'matching': {
          'count': skills.isEmpty ? 6 : null,
          'hidden': skills.isNotEmpty,
        },
        'per_requirement': [
          if (skills.isNotEmpty)
            {'kind': 'skill', 'value': 'Dart', 'count': 8, 'hidden': false},
          {
            'kind': 'experience',
            'value': 'junior',
            'count': null,
            'hidden': true,
          },
          {
            'kind': 'location',
            'value': 'Singapore',
            'count': 0,
            'hidden': false,
          },
        ],
        'breakdown': [
          for (final (kind, name) in [
            if (skills.isNotEmpty) ('skill', 'Dart'),
            ('experience', 'junior'),
            ('location', 'Singapore'),
          ])
            {
              'kind': kind,
              'value': name,
              'shut_out_alone': {'count': null, 'hidden': true},
              'fit_without': {'count': null, 'hidden': true},
              'unlocked': kind == 'skill'
                  ? {'count': 7, 'hidden': false}
                  : {'count': null, 'hidden': true},
            },
        ],
      };
    } else if (path == '/seeker/resumes') {
      value = [
        if (resumes > 0) {'id': resumeId, 'file_name': 'Sample resume'},
        {
          'id': 'incomplete',
          'file_name': 'Not ready',
          'upload_state': 'pending',
        },
      ];
    } else if (path == '/seeker/applications') {
      if (method == 'POST') {
        expectSync(jsonDecode(request.body), {
          'job_id': jobId,
          'resume_id': resumeId,
          if (appliesWithNote) 'note': 'I built a small Flutter app.',
        });
      }
      value = method == 'POST'
          ? application()
          : empty
          ? []
          : [application(status: status)];
    } else if (path == '/seeker/applications/$applicationId') {
      value = {
        ...application(status: status),
        if (status == 'interview') ...{
          'interview_at': '2026-12-01T09:00:00Z',
          'interview_mode': 'video',
        },
        if (rejectionReason != null)
          'rejection_advice':
              'Try a short project showing the requested skills.',
      };
    } else if (path == '/seeker/applications/$applicationId/history') {
      value = [
        {'to_status': status, 'changed_at': '2026-11-10T08:00:00Z'},
      ];
    } else if (path == '/seeker/applications/$applicationId/withdraw') {
      expectSync(method, 'POST');
      status = 'withdrawn';
      value = application(status: status);
    } else if (path == '/seeker/applications/$applicationId/requests') {
      value = [question(shared: true)];
    } else if (path ==
        '/seeker/applications/$applicationId/requests/$requestId/reply') {
      expectSync(jsonDecode(request.body), {'response': 'Built a sample app.'});
      value = question(shared: true);
    } else if (path == '/recruiter/company') {
      value = {
        'id': companyId,
        'name': 'Example company',
        'verification_status': companyStatus,
        if (method == 'PUT') ...jsonDecode(request.body) as Map,
      };
    } else if (path == '/recruiter/jobs') {
      if (method == 'POST') {
        expectSync(jsonDecode(request.body)['title'], 'New draft');
        value = job(status: 'draft');
      } else {
        value = empty ? [] : [job(status: jobStatus)];
      }
    } else if (path == '/recruiter/jobs/$jobId') {
      value = job(status: jobStatus);
    } else if (path == '/recruiter/jobs/$jobId/check') {
      value = {
        'findings': [
          {
            'level': 'fix',
            'text': 'Add a clear description.',
            'why': 'Help applicants understand the work.',
          },
        ],
        'receipt': {},
      };
    } else if (path == '/recruiter/jobs/$jobId/submit') {
      jobStatus = 'pending_review';
      value = job(status: jobStatus);
    } else if (path == '/recruiter/jobs/$jobId/applicant-match') {
      value = empty
          ? []
          : [
              {
                ...application(status: status),
                'match': 0,
                'education': 'bachelor',
                'years_experience': 0.5,
                'profile_skills': ['Flutter'],
                'skills': [
                  {'skill': 'Dart', 'evidence_level': 'missing', 'proof': null},
                ],
                if (status == 'interview') 'interview_at': '2026-12-01T09:00:00Z',
              },
              {
                ...application(status: status),
                'id': secondApplicationId,
                'applicant_name': 'Synthetic Willow',
                'applied_at': '2026-11-09T09:00:00Z',
                'match': unscored ? null : 100,
                'education': 'diploma',
                'years_experience': 3.5,
                'profile_skills': ['Dart', 'SQL'],
                'skills': [
                  {
                    'skill': 'Dart',
                    'evidence_level': 'documented',
                    'proof': 'Built a Dart app',
                    'source': 'Example Studio',
                  },
                ],
              },
            ];
    } else if (path == '/recruiter/applications/$applicationId') {
      value = {
        'application': {
          ...application(status: status),
          if (status == 'interview') 'interview_at': '2026-12-01T09:00:00Z',
        },
        'skills': [
          {
            'skill': 'Dart',
            'evidence_level': 'missing',
            'proof': null,
            'related': ?closeMatch,
          },
        ],
        'match': 0,
      };
    } else if (path == '/recruiter/applications/$applicationId/history') {
      expectSync(request.method, 'GET');
      value = [
        {
          'id': 1,
          'to_status': 'applied',
          'changed_at': '2026-11-09T10:00:00Z',
          'changed_by': 'candidate',
        },
        {
          'id': 2,
          'from_status': 'applied',
          'to_status': 'under_review',
          'changed_at': '2026-11-10T10:00:00Z',
          'changed_by': 'recruiter',
        },
      ];
    } else if (path == '/recruiter/applications/$applicationId/status') {
      final body = jsonDecode(request.body) as Map;
      status = body['status'] as String;
      if (status == 'rejected') {
        expectSync(body.keys.toSet(), {'status', 'rejection_reason'});
        expectSync(body['rejection_reason'], 'skills');
        rejectionReason = body['rejection_reason'] as String;
      }
      value = application(status: status);
    } else if (path == '/recruiter/applications/$applicationId/interview') {
      final body = jsonDecode(request.body);
      expectSync(body['interview_mode'], 'video');
      // Picked as 9:00 on the local clock and sent with the local offset.
      final at = DateTime.parse(body['interview_at']).toLocal();
      expectSync([at.hour, at.minute], [9, 0]);
      expectSync(
        RegExp(r'^\d{4}-\d{2}-\d{2}T09:00:00[+-]\d{2}:\d{2}$')
            .hasMatch(body['interview_at']),
        isTrue,
      );
      status = 'interview';
      value = application(status: status);
    } else if (path == '/recruiter/company/auto-reports') {
      if (method == 'PUT') {
        autoReports = (jsonDecode(request.body) as Map)['enabled'] as bool;
      }
      value = {'enabled': autoReports, 'by_me': autoReports, 'version': 1};
    } else if (path == '/recruiter/applications/$applicationId/email') {
      if (method == 'POST') {
        final draft = emailDraft;
        expectSync(jsonDecode(request.body), {
          'history_id': draft['history_id'],
          'subject': draft['subject'],
          'body': draft['body'],
        });
        emailed = true;
        value = {'id': 'queued', 'kind': draft['kind'], 'state': 'queued'};
      } else {
        value = emailDraft;
      }
    } else if (path == '/recruiter/applications/$applicationId/resume/text') {
      value = resumeText;
    } else if (path == '/recruiter/applications/$applicationId/resume') {
      if (resumeFails) return http.Response('gone', 404);
      return http.Response.bytes(
        resumeBytes,
        200,
        headers: {'content-type': resumeMime},
      );
    } else if (path == '/recruiter/applications/$applicationId/report' ||
        path == '/recruiter/applications/$applicationId/report/$runId') {
      value = {
        'id': runId,
        'status': 'done',
        'version': 2,
        'marker': 'Prepared automatically',
        'report': {
          'skills': [
            {'skill': 'Dart', 'evidence_level': 'missing'},
          ],
        },
        'draft': null,
      };
    } else if (path == '/recruiter/applications/$applicationId/requests') {
      value = [question(shared: shared)];
    } else if (path ==
        '/recruiter/applications/$applicationId/requests/$requestId/approve') {
      final body = jsonDecode(request.body);
      expectSync(body['expected_version'], 3);
      expectSync(body['exact_draft'], question()['draft']);
      expectSync(
        DateTime.parse(body['expiry']).isAfter(DateTime.now().toUtc()),
        isTrue,
      );
      value = {'id': requestId, 'version': 3};
    } else if (path ==
        '/recruiter/applications/$applicationId/requests/$requestId/share') {
      expectSync(jsonDecode(request.body), {'approval_id': requestId});
      shared = true;
      value = question(shared: true);
    } else {
      throw StateError('Unexpected contract: $method $path');
    }
    return http.Response(
      jsonEncode(value),
      200,
      headers: {'content-type': 'application/json'},
    );
  }

  Map<String, dynamic> seekerJob() => {
    ...job(),
    'description': description,
    'coverage': coverage,
    'required_skills': ['Dart', 'SQL'],
    'matched_skills': ['Dart'],
    'missing_skills': ['SQL'],
  };

  Iterable<http.Request> get writes => seen.where((r) => r.method != 'GET');
}

Future<ProviderContainer> pumpPage(
  WidgetTester tester,
  Widget page,
  ContractServer server, {
  bool company = true,
  double textScale = 1,
  bool desktopLayout = false,
  Size? viewport,
  UserRole role = UserRole.recruiter,
}) async {
  tester.view.physicalSize =
      viewport ?? Size(desktopLayout ? 1280 : 1400, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final client = MockClient(server.respond);
  addTearDown(client.close);
  final container = ProviderContainer(
    overrides: [
      sessionProvider.overrideWith(() => SignedSession(role)),
      jobsApiProvider.overrideWithValue(
        JobsApi(SeekerApi(client, () => UniqueKey().toString())),
      ),
    ],
  );
  addTearDown(container.dispose);
  if (company) {
    container.read(companySelectionProvider.notifier).select(companyId);
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildAppTheme(GlassTokens.paper),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            // Empty-state illustrations loop, so reduced motion lets pumpAndSettle finish.
            disableAnimations: true,
          ),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: desktopLayout
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(272, 28, 40, 48),
                    child: page,
                  )
                : page,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

final tinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

Future<void> pickFilter(
  WidgetTester tester,
  String label,
  String option,
) async {
  await tester.tap(
    find.widgetWithText(DropdownButtonFormField<String>, label),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}

Future<void> press(WidgetTester tester, String text) async {
  final finder = find.widgetWithText(TextButton, text).evaluate().isNotEmpty
      ? find.widgetWithText(TextButton, text).last
      : find.widgetWithText(OutlinedButton, text).evaluate().isNotEmpty
      ? find.widgetWithText(OutlinedButton, text).last
      : find.widgetWithText(FilledButton, text).last;
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Widget recruiter(String page) => RecruiterWorkspace(
  page: page,
  id: page == 'edit'
      ? jobId
      : ['detail', 'manage'].contains(page)
      ? applicationId
      : null,
  preview: const Text('Preview sample'),
);

Future<void> choose(WidgetTester tester, Finder menu, String option) async {
  await tester.tap(menu);
  await tester.pumpAndSettle();
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}

void main() {
  for (final page in [
    'home',
    'jobs',
    'new',
    'edit',
    'interviews',
    'applicants',
    'detail',
    'company',
  ]) {
    testWidgets('$page fits the content beside the sidebar at 1280 pixels', (
      tester,
    ) async {
      final server = ContractServer();
      await pumpPage(tester, recruiter(page), server, desktopLayout: true);
      if (page == 'jobs') {
        await press(tester, 'Post a job');
        expect(
          find.widgetWithText(FilledButton, 'Save changes'),
          findsOneWidget,
        );
      }
      expect(tester.takeException(), isNull);
      expect(server.writes, isEmpty);
      expect(find.text('Preview sample'), findsNothing);
    });
  }

  testWidgets(
    'job details open from the list and return to it at 1366 pixels',
    (tester) async {
      tester.view.physicalSize = const Size(1366, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final server = ContractServer();
      final client = MockClient(server.respond);
      addTearDown(client.close);
      final container = ProviderContainer(
        overrides: [
          sessionProvider.overrideWith(() => SignedSession(UserRole.jobSeeker)),
          jobsApiProvider.overrideWithValue(
            JobsApi(SeekerApi(client, () => UniqueKey().toString())),
          ),
        ],
      );
      addTearDown(container.dispose);
      final router = container.read(routerProvider);
      router.go('/seeker/jobs');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: buildAppTheme(GlassTokens.paper),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await press(tester, 'View Detail');
      expect(router.state.uri.path, '/seeker/jobs/$jobId');
      expect(find.text('Skill Fit Breakdown'), findsOneWidget);
      // Already on screen; scrolling to top would hide it under the app bar.
      await tester.tap(find.text('← Back to Job List'));
      await tester.pumpAndSettle();
      expect(router.state.uri.path, '/seeker/jobs');
      expect(find.text('Recommended Open Jobs'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('job details fit at 1280 pixels', (tester) async {
    await pumpPage(
      tester,
      const JobDetailPage(jobId: jobId),
      ContractServer(),
      role: UserRole.jobSeeker,
      desktopLayout: true,
    );
    expect(find.text('Matching Skills (1)'), findsOneWidget);
    expect(find.text('Missing Skills (1)'), findsOneWidget);
    expect(find.text('Dart'), findsOneWidget);
    expect(find.text('SQL'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('applications and application details fit at 1280 pixels', (
    tester,
  ) async {
    await pumpPage(
      tester,
      const ApplicationsPage(),
      ContractServer(),
      role: UserRole.jobSeeker,
      desktopLayout: true,
    );
    await tester.tap(find.text('Sample engineer').first);
    await tester.pumpAndSettle();
    expect(find.text('Status history'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final role in [UserRole.jobSeeker, UserRole.recruiter]) {
    testWidgets('$role desktop page supports enlarged text', (tester) async {
      final server = ContractServer()..status = 'interview';
      await pumpPage(
        tester,
        role == UserRole.recruiter
            ? recruiter('applicants')
            : const ApplicationsPage(),
        server,
        textScale: 2,
        role: role,
      );
      expect(tester.takeException(), isNull);
      if (role == UserRole.recruiter) {
        expect(
          find.widgetWithText(FilledButton, 'Open application'),
          findsWidgets,
        );
        expect(find.text('Interview'), findsWidgets);
        expect(find.textContaining('Showing 1–2 of 2'), findsOneWidget);
      }
      expect(server.writes, isEmpty);
    });
  }

  for (final state in [
    'draft',
    'rejected',
    'pending_review',
    'published',
    'closed',
  ]) {
    testWidgets('job actions match $state without invalid disabled actions', (
      tester,
    ) async {
      final server = ContractServer()..jobStatus = state;
      await pumpPage(tester, recruiter('jobs'), server);
      final expected = {
        'Edit job': ['draft', 'rejected'].contains(state),
        'Check draft': ['draft', 'rejected'].contains(state),
        'Submit for review': ['draft', 'rejected'].contains(state),
        'Delete draft': state == 'draft',
        'Close job': state == 'published',
        'Reopen job': state == 'closed',
      };
      for (final entry in expected.entries) {
        expect(
          find.text(entry.key),
          entry.value ? findsOneWidget : findsNothing,
        );
      }
      final card = find
          .ancestor(
            of: find.text('Sample engineer'),
            matching: find.byType(Card),
          )
          .first;
      expect(
        find.descendant(of: card, matching: find.byType(FilledButton)),
        findsOneWidget,
      );
      expect(server.writes, isEmpty);
    });
  }
  testWidgets(
    'interview facts are absent until scheduled and history uses chips',
    (tester) async {
      final server = ContractServer();
      await pumpPage(tester, const ApplicationsPage(), server);
      await tester.tap(find.text('Sample engineer'));
      await tester.pumpAndSettle();
      expect(find.text('Interview mode'), findsNothing);
      expect(find.textContaining('Interview: Not recorded'), findsNothing);
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);
      expect(
        find.widgetWithText(OutlinedButton, 'Withdraw application'),
        findsOneWidget,
      );
      expect(find.widgetWithText(FilledButton, 'Answer'), findsOneWidget);
      expect(find.textContaining('applied ·'), findsNothing);
      expect(find.widgetWithText(StatusChip, 'Applied'), findsNWidgets(2));
      await press(tester, 'Back to applications');
      server.status = 'interview';
      await tester.tap(find.text('Sample engineer'));
      await tester.pumpAndSettle();
      expect(find.text('Interview mode'), findsOneWidget);
      expect(find.text('Video'), findsOneWidget);
    },
  );

  testWidgets('changing accounts clears company selection and old data', (
    tester,
  ) async {
    final server = ContractServer();
    final container = await pumpPage(
      tester,
      recruiter('home'),
      server,
      company: false,
    );
    expect(container.read(companySelectionProvider), companyId);
    server.memberships = 0;
    (container.read(sessionProvider.notifier) as SignedSession).changeAccount();
    await tester.pumpAndSettle();
    expect(container.read(companySelectionProvider), isNull);
    expect(find.text('Sample engineer'), findsNothing);
    expect(
      find.text(
        'Your account is not linked to a company yet. Ask your administrator.',
      ),
      findsOneWidget,
    );
    expect(server.writes, isEmpty);
  });

  testWidgets('zero memberships shows guidance without company reads', (
    tester,
  ) async {
    final server = ContractServer()..memberships = 0;
    await pumpPage(tester, recruiter('home'), server, company: false);
    expect(
      find.text(
        'Your account is not linked to a company yet. Ask your administrator.',
      ),
      findsOneWidget,
    );
    expect(server.seen.map((request) => request.url.path), [
      '/recruiter/companies',
    ]);
    expect(find.byType(TextField), findsNothing);
  });
  testWidgets('several memberships show names and wait for a choice', (
    tester,
  ) async {
    final server = ContractServer()..memberships = 2;
    await pumpPage(tester, recruiter('home'), server, company: false);
    expect(server.seen, hasLength(1));
    expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    expect(find.text('Second company'), findsWidgets);
    await tester.tap(find.text('Example company').last);
    await tester.pumpAndSettle();
    expect(
      server.seen.any((request) => request.url.path == '/recruiter/company'),
      isTrue,
    );
    expect(find.text('Company ID'), findsNothing);
  });
  testWidgets('membership load failure is distinct from no memberships', (
    tester,
  ) async {
    final server = ContractServer()..failPath = '/recruiter/companies';
    await pumpPage(tester, recruiter('home'), server, company: false);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.textContaining('not linked'), findsNothing);
    expect(server.writes, isEmpty);
  });

  for (final page in ['applicants', 'interviews']) {
    testWidgets(
      '$page table fits beside the applicant preview at 1366 pixels',
      (tester) async {
        final server = ContractServer();
        if (page == 'interviews') server.status = 'interview';
        await pumpPage(
          tester,
          recruiter(page),
          server,
          desktopLayout: true,
          viewport: const Size(1366, 900),
        );
        final viewport = find.ancestor(
          of: find.byType(DataTable),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is SingleChildScrollView &&
                widget.scrollDirection == Axis.horizontal,
          ),
        );
        final bounds = tester.getRect(viewport);
        final table = find.byType(DataTable);
        final columns = tester.widget<DataTable>(table).columns;
        final expectedHeadings = [
          'Applicant',
          'Applied',
          'Stage',
          if (page == 'applicants')
            ...['AI match', 'Skill evidence']
          else
            'Interview date',
        ];
        expect(
          columns.map((column) => (column.label as Text).data),
          expectedHeadings,
        );
        for (final text in [
          for (final column in columns) find.byWidget(column.label),
          find.descendant(
            of: table,
            matching: find.text(
              page == 'applicants'
                  ? '1 of 1 skills shown'
                  : displayDate('2026-12-01T09:00:00Z'),
            ),
          ),
        ]) {
          expect(text, findsOneWidget);
          final rect = tester.getRect(text);
          expect(rect.left, greaterThanOrEqualTo(bounds.left));
          expect(rect.right, lessThanOrEqualTo(bounds.right));
          expect(rect.bottom, lessThanOrEqualTo(900));
        }
        // DataTable spreads spare width across columns and may overshoot by a fraction.
        expect(
          tester.getRect(table).right,
          lessThanOrEqualTo(bounds.right + 1),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('interviews load company applicants with interview status only', (
    tester,
  ) async {
    final server = ContractServer()..status = 'interview';
    await pumpPage(tester, recruiter('interviews'), server);
    expect(find.text('Interviews'), findsOneWidget);
    expect(find.text('Interview date'), findsOneWidget);
    expect(find.text(displayDate('2026-12-01T09:00:00Z')), findsWidgets);
    expect(find.text('Synthetic Rowan'), findsWidgets);
    final reads = server.seen.where(
      (r) => r.url.path == '/recruiter/jobs/$jobId/applicant-match',
    );
    expect(reads, hasLength(1));
    expect(reads.single.url.queryParameters['status'], isNull);
    expect(find.text('Interview 2'), findsOneWidget);
    expect(find.text('Applied 0'), findsOneWidget);
    expect(reads.single.url.queryParameters['company_id'], companyId);
    expect(server.writes, isEmpty);
    expect(find.text('Preview sample'), findsNothing);
  });

  testWidgets('one membership opens without typing an ID', (tester) async {
    // The interviews page lists applicants from the interview stage only.
    final server = ContractServer()..status = 'interview';
    await pumpPage(tester, recruiter('interviews'), server, company: false);
    expect(find.text('Company ID'), findsNothing);
    expect(find.text('Synthetic Rowan'), findsWidgets);
    expect(server.seen.first.url.path, '/recruiter/companies');
    expect(find.text('Preview sample'), findsNothing);
  });

  for (final code in [403, 404]) {
    testWidgets('interviews clear data on refused access $code', (
      tester,
    ) async {
      final server = ContractServer()..status = 'interview';
      await pumpPage(tester, recruiter('interviews'), server);
      expect(find.text('Synthetic Rowan'), findsWidgets);
      server.failPath = '/recruiter/jobs/$jobId/applicant-match';
      server.failCode = code;
      // A fresh page reloads through the refused path.
      await tester.pumpWidget(const SizedBox());
      await pumpPage(tester, recruiter('interviews'), server);
      expect(find.text('Synthetic Rowan'), findsNothing);
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Preview sample'), findsNothing);
      expect(server.writes, isEmpty);
    });
  }

  testWidgets('rejection needs a fixed reason and explicit confirmation', (
    tester,
  ) async {
    final server = ContractServer();
    await pumpPage(tester, recruiter('manage'), server);
    await press(tester, 'Reject…');
    expect(server.writes, isEmpty);
    expect(
      find.widgetWithText(SimpleDialogOption, 'Missing certificate'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(SimpleDialogOption, 'Skills'));
    await tester.pumpAndSettle();
    expect(server.writes, isEmpty);
    await press(tester, 'Cancel');
    expect(server.writes, isEmpty);
    await press(tester, 'Reject…');
    await tester.tap(find.widgetWithText(SimpleDialogOption, 'Skills'));
    await tester.pumpAndSettle();
    expect(server.writes, isEmpty);
    await press(tester, 'Confirm');
    expect(server.writes.single.method, 'PUT');
    expect(server.rejectionReason, 'skills');
  });

  testWidgets('rejected application shows advice only when supplied', (
    tester,
  ) async {
    final server = ContractServer()..status = 'rejected';
    await pumpPage(tester, const ApplicationsPage(), server, company: false);
    await tester.tap(find.text('Sample engineer'));
    await tester.pumpAndSettle();
    expect(
      find.text('Try a short project showing the requested skills.'),
      findsNothing,
    );
    server.rejectionReason = 'skills';
    await press(tester, 'Back to applications');
    await tester.tap(find.text('Sample engineer'));
    await tester.pumpAndSettle();
    expect(
      find.text('Try a short project showing the requested skills.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'public listings and detail use the public API without credentials',
    (tester) async {
      final server = ContractServer();
      await pumpPage(tester, const JobBrowsePage(public: true), server);
      expect(find.text('Sample engineer'), findsOneWidget);
      expect(find.text('View Detail'), findsOneWidget);
      expect(find.textContaining('skills covered'), findsNothing);
      expect(server.seen.single.headers.containsKey('Authorization'), isFalse);
      expect(find.text('Show Jobs From Other Sites'), findsNothing);
      await pumpPage(
        tester,
        const JobDetailPage(jobId: jobId, public: true),
        server,
      );
      expect(find.text('Sign in to apply'), findsOneWidget);
      expect(find.textContaining('Build accessible tools.'), findsOneWidget);
      expect(server.seen.last.url.path, '/jobs/$jobId');
      expect(server.seen.last.headers.containsKey('Authorization'), isFalse);
      expect(server.writes, isEmpty);
    },
  );

  testWidgets('job filters apply on the server and reset an empty result', (
    tester,
  ) async {
    final server = ContractServer();
    await pumpPage(
      tester,
      const JobBrowsePage(),
      server,
      role: UserRole.jobSeeker,
    );
    Uri ours() => server.seen
        .lastWhere((r) => r.url.path == '/seeker/jobs/recommended')
        .url;
    expect(server.seen.map((r) => r.url.path), [
      '/seeker/jobs/recommended',
      '/seeker/external-jobs',
    ]);
    await choose(
      tester,
      find.byType(DropdownButtonFormField<String>).first,
      'Penang',
    );
    expect(server.seen, hasLength(2));
    await press(tester, 'Apply Filters');
    expect(ours().queryParameters['location'], 'Penang');
    expect(find.text('No open jobs match these filters'), findsOneWidget);
    await tester.tap(find.text('Reset All').last);
    await tester.pumpAndSettle();
    expect(ours().queryParameters, isNot(contains('location')));
    expect(find.text('Showing 1 open job'), findsOneWidget);
    expect(find.text('CareerBridge company'), findsOneWidget);
  });

  testWidgets('empty search lists the set filters and removes one at a time', (
    tester,
  ) async {
    final server = ContractServer();
    await pumpPage(
      tester,
      const JobBrowsePage(),
      server,
      role: UserRole.jobSeeker,
    );
    Uri ours() => server.seen
        .lastWhere((r) => r.url.path == '/seeker/jobs/recommended')
        .url;
    await choose(
      tester,
      find.byType(DropdownButtonFormField<String>).first,
      'Penang',
    );
    await press(tester, 'Apply Filters');
    expect(find.text('No open jobs match these filters'), findsOneWidget);
    expect(find.bySemanticsLabel('Remove Penang filter'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Remove Penang filter'));
    await tester.pumpAndSettle();
    expect(ours().queryParameters, isNot(contains('location')));
    expect(find.text('No open jobs match these filters'), findsNothing);
  });

  testWidgets('industry filter sends the chosen industry and clears on reset', (
    tester,
  ) async {
    final server = ContractServer();
    await pumpPage(
      tester,
      const JobBrowsePage(),
      server,
      role: UserRole.jobSeeker,
    );
    Uri ours() => server.seen
        .lastWhere((r) => r.url.path == '/seeker/jobs/recommended')
        .url;
    // The industry dropdown is fifth in the fixed filter order.
    final industry = find.byType(DropdownButtonFormField<String>).at(4);
    expect(find.text('Industry'), findsOneWidget);
    await choose(tester, industry, 'FinTech & Banking');
    await press(tester, 'Apply Filters');
    expect(ours().queryParameters['industry'], 'FinTech');
    await tester.tap(find.text('Reset All').last);
    await tester.pumpAndSettle();
    expect(ours().queryParameters, isNot(contains('industry')));
  });

  for (final (coverage, label) in [
    (0.8, 'Strong Fit'),
    (.79, 'Partial Fit'),
    (.5, 'Partial Fit'),
    (.49, 'Low Fit'),
  ]) {
    testWidgets('coverage $coverage uses $label and profile wording', (
      tester,
    ) async {
      final server = ContractServer()..coverage = coverage;
      await pumpPage(tester, const JobBrowsePage(), server);
      expect(find.text(label), findsOneWidget);
      expect(find.text('1 of 2 skills covered'), findsOneWidget);
      expect(find.textContaining('AI Match'), findsNothing);
    });
  }

  testWidgets('seeker applies only after choosing a resume and confirming', (
    tester,
  ) async {
    final server = ContractServer()..appliesWithNote = true;
    await pumpPage(
      tester,
      const JobDetailPage(jobId: jobId),
      server,
      role: UserRole.jobSeeker,
    );
    await press(tester, 'Apply Now');
    final confirm = find.widgetWithText(
      OutlinedButton,
      'Confirm & Submit Application',
    );
    expect(tester.widget<OutlinedButton>(confirm).onPressed, isNull);
    expect(find.text('Not ready'), findsNothing);
    await choose(
      tester,
      find.byType(DropdownButtonFormField<String>),
      'Sample resume',
    );
    await press(tester, 'Cancel');
    expect(server.writes, isEmpty);
    await press(tester, 'Apply Now');
    await choose(
      tester,
      find.byType(DropdownButtonFormField<String>),
      'Sample resume',
    );
    await tester.enterText(
      find.byType(TextField),
      'I built a small Flutter app.',
    );
    await press(tester, 'Confirm & Submit Application');
    expect(server.writes.single.url.path, '/seeker/applications');
    expect(find.text('Applied'), findsNWidgets(2));
  });

  testWidgets('job detail lists the role, responsibilities and requirements as bullets', (
    tester,
  ) async {
    final server = ContractServer()
      ..description =
          'Build accessible tools for analysts.\n'
          'Key Responsibilities:\n'
          '- Write SQL reports\n'
          '- Present results\n'
          'Requirements:\n'
          '• Two years of analysis';
    await pumpPage(tester, const JobDetailPage(jobId: jobId), server);
    for (final heading in [
      'Role Description',
      'Key Responsibilities',
      'Minimum Qualifications',
    ]) {
      expect(find.text(heading), findsOneWidget, reason: heading);
    }
    expect(find.text('Build accessible tools for analysts.'), findsOneWidget);
    expect(find.text('Write SQL reports'), findsOneWidget);
    expect(find.text('Present results'), findsOneWidget);
    expect(find.text('Two years of analysis'), findsOneWidget);
    // Each item gets one bullet and heading lines are not repeated.
    expect(find.text('•'), findsNWidgets(4));
    expect(find.textContaining('Key Responsibilities:'), findsNothing);
  });

  testWidgets('a plain description shows only the role section', (tester) async {
    final server = ContractServer();
    await pumpPage(tester, const JobDetailPage(jobId: jobId), server);
    expect(find.text('Role Description'), findsOneWidget);
    expect(find.text('Build accessible tools.'), findsOneWidget);
    expect(find.text('Key Responsibilities'), findsNothing);
    expect(find.text('Minimum Qualifications'), findsNothing);
  });

  testWidgets('missing completed resumes disable applying', (tester) async {
    final server = ContractServer()..resumes = 0;
    await pumpPage(tester, const JobDetailPage(jobId: jobId), server);
    await press(tester, 'Apply Now');
    expect(
      find.text('Upload a completed resume before applying.'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Confirm & Submit Application'),
          )
          .onPressed,
      isNull,
    );
    expect(server.writes, isEmpty);
  });

  testWidgets('shut-out bars: one per requirement, sized by count, small counts hidden', (
    tester,
  ) async {
    final server = ContractServer();
    await pumpPage(tester, const TalentPoolPage(initialJob: jobId), server);
    expect(find.text('Seekers Shut Out per Requirement'), findsOneWidget);
    // Dart shuts out 8 of 20, experience is hidden, Singapore shuts out none.
    expect(
      find.textContaining('/ 20 shut out (40%)', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('shut out', findRichText: true),
      findsNWidgets(2),
    );
    expect(find.text('Fewer than 5'), findsWidgets);
    final bars = tester
        .widgetList<FractionallySizedBox>(find.byType(FractionallySizedBox))
        .map((bar) => bar.widthFactor)
        .toList();
    // Bars follow count order, and a hidden count draws no bar.
    expect(bars, [0.4, 0.0, 0.0]);
    expect(server.writes, hasLength(1));
  });

  testWidgets(
    'talent pool shows aggregate counts and debounces requirement changes',
    (tester) async {
      final server = ContractServer();
      await pumpPage(tester, const TalentPoolPage(initialJob: jobId), server);
      expect(find.text('Talent Pool Simulator'), findsOneWidget);
      expect(find.text('20'), findsOneWidget);
      expect(find.text('Fewer than 5'), findsWidgets);
      expect(find.text('-8 profiles'), findsOneWidget);
      expect(find.text('0 profiles'), findsOneWidget);
      expect(find.text('7 more people fit without Dart'), findsOneWidget);
      expect(find.textContaining('fit without Experience'), findsNothing);
      expect(find.textContaining('fit without Location'), findsNothing);
      expect(find.text('Sample data'), findsNothing);
      expect(server.writes, hasLength(1));
      expect(jsonDecode(server.writes.single.body)['skills'], ['Dart']);
      final dartToggle = find.widgetWithText(InkWell, 'Skill: Dart');
      await tester.ensureVisible(dartToggle);
      await tester.tap(dartToggle);
      await tester.pump(const Duration(milliseconds: 249));
      expect(server.writes, hasLength(1));
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pumpAndSettle();
      expect(server.writes, hasLength(2));
      expect(jsonDecode(server.writes.last.body)['skills'], isEmpty);
      expect(find.text('6'), findsOneWidget);
      expect(find.textContaining('more people fit without'), findsNothing);
      final item = navItemsFor(UserRole.recruiter)
          .singleWhere((item) => item.path == '/recruiter/talent-pool');
      expect((item.label, item.group), ('Talent pool', 'Hiring'));
      expect(
        navItemsFor(UserRole.jobSeeker)
            .any((item) => item.path == '/recruiter/talent-pool'),
        isFalse,
      );
    },
  );

  testWidgets(
    'applications show history and answer requests, withdrawal can be undone',
    (tester) async {
      final server = ContractServer();
      await pumpPage(tester, const ApplicationsPage(), server);
      await tester.tap(find.text('Sample engineer'));
      await tester.pumpAndSettle();
      expect(find.text('Status history'), findsOneWidget);
      await press(tester, 'Answer');
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Send response'),
            )
            .onPressed,
        isNull,
      );
      await tester.enterText(find.byType(TextField), 'Built a sample app.');
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Send response'),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Send response'),
            )
            .onPressed,
        isNotNull,
      );
      await press(tester, 'Send response');
      expect(server.writes.length, 1);
      await tester.tap(find.text('Withdraw application'));
      await tester.pump();
      expect(server.writes.length, 1);
      expect(find.text('Undo'), findsOneWidget);
      expect(find.text('Withdraw application'), findsNothing);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(server.writes.length, 1);
      expect(find.text('Withdraw application'), findsOneWidget);
      await tester.tap(find.text('Withdraw application'));
      await tester.pumpAndSettle();
      expect(server.status, 'withdrawn');
      expect(find.text('Withdraw application'), findsNothing);
      expect(server.writes.length, 2);
    },
  );

  testWidgets('evidence reply shows the ask and the consent gate', (
    tester,
  ) async {
    final server = ContractServer();
    await pumpPage(
      tester,
      const ApplicationsPage(),
      server,
      role: UserRole.jobSeeker,
    );
    await tester.tap(find.text('Sample engineer').first);
    await tester.pumpAndSettle();
    expect(find.text('Awaiting answer'), findsOneWidget);
    expect(find.text('Question from Example company'), findsOneWidget);
    await press(tester, 'Answer');
    expect(find.text('What is being asked'), findsOneWidget);
    expect(find.text('Your reply'), findsOneWidget);
    expect(find.text('Describe a Dart project.'), findsWidgets);
    expect(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('Dart')),
      findsOneWidget,
    );
    expect(find.text('Asked by'), findsOneWidget);
    expect(find.text('Example company'), findsWidgets);
    expect(find.textContaining('Nov 2026'), findsWidgets);
    expect(
      find.text(
        'Only share what this job needs. Do not send IC numbers, addresses or bank details.',
      ),
      findsOneWidget,
    );
    expect(
      find.text('I agree to share this reply with the recruiter for this job.'),
      findsOneWidget,
    );
    final send = find.widgetWithText(FilledButton, 'Send response');
    await tester.enterText(find.byType(TextField), 'Built a sample app.');
    await tester.pump();
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    expect(tester.widget<FilledButton>(send).onPressed, isNotNull);
    expect(server.writes, isEmpty);
  });

  for (final (name, size, wide) in [
    ('wide', const Size(1400, 1800), true),
    ('narrow', const Size(390, 844), false),
  ]) {
    testWidgets('evidence reply is $name laid out', (tester) async {
      final server = ContractServer();
      await pumpPage(
        tester,
        const ApplicationsPage(),
        server,
        role: UserRole.jobSeeker,
        viewport: size,
      );
      await tester.tap(find.text('Sample engineer').first);
      await tester.pumpAndSettle();
      await press(tester, 'Answer');
      final left = tester.getRect(find.text('What is being asked'));
      final right = tester.getRect(find.text('Your reply'));
      if (wide) {
        expect(right.left, greaterThan(left.right));
        expect((right.top - left.top).abs(), lessThan(4));
      } else {
        expect(right.top, greaterThan(left.bottom));
        expect(right.left, closeTo(left.left, 1));
      }
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'company opens from membership and profile edits use scoped API',
    (tester) async {
      final server = ContractServer();
      await pumpPage(tester, recruiter('company'), server, company: false);
      expect(find.text('Company ID'), findsNothing);
      expect(find.text('Example company'), findsWidgets);
      expect(find.byIcon(Icons.verified), findsOneWidget);
      expect(find.text('Registration number'), findsOneWidget);
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.text('Registration number'), findsNothing);
      await press(tester, 'Edit company');
      await tester.enterText(find.widgetWithText(TextFormField, 'name'), '');
      await press(tester, 'Save changes');
      expect(find.text('Please complete this field.'), findsOneWidget);
      expect(server.writes, isEmpty);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'name'),
        'Example company updated',
      );
      await press(tester, 'Save changes');
      expect(server.writes.single.method, 'PUT');
    },
  );
  testWidgets('verified mark shows only for an approved company', (
    tester,
  ) async {
    final server = ContractServer()..companyStatus = 'pending';
    await pumpPage(tester, recruiter('company'), server, company: false);
    expect(find.text('Example company'), findsWidgets);
    expect(find.byIcon(Icons.verified), findsNothing);
    expect(find.text('Verified'), findsNothing);
  });
  testWidgets(
    'job form saves draft, checks it and submits only on confirmation',
    (tester) async {
      final server = ContractServer();
      await pumpPage(tester, recruiter('jobs'), server);
      expect(find.text('Close job'), findsNothing);
      await press(tester, 'Post a job');
      await press(tester, 'Save changes');
      expect(find.text('Please complete this field.'), findsOneWidget);
      expect(server.writes, isEmpty);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Job title'),
        'New draft',
      );
      await press(tester, 'Save changes');
      // The saved draft is checked without another click.
      expect(server.writes.map((r) => r.url.path), [
        '/recruiter/jobs',
        '/recruiter/jobs/$jobId/check',
      ]);
      expect(find.textContaining('Add a clear description.'), findsOneWidget);
      expect(server.jobStatus, 'draft');
      await press(tester, 'Submit for review');
      await press(tester, 'Cancel');
      expect(server.jobStatus, 'draft');
      await press(tester, 'Submit for review');
      await press(tester, 'Confirm');
      expect(server.jobStatus, 'pending_review');
      expect(find.text('Submit for review'), findsNothing);
    },
  );
  testWidgets('check draft shows the result inside that job card', (
    tester,
  ) async {
    final server = ContractServer()..jobStatus = 'draft';
    await pumpPage(tester, recruiter('jobs'), server);
    await press(tester, 'Check draft');
    final result = find.byKey(const Key('draft-check'));
    expect(
      find.ancestor(of: result, matching: find.byType(Card)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: result,
        matching: find.textContaining('Add a clear description.'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Hide check'));
    await tester.pumpAndSettle();
    expect(result, findsNothing);
  });
  testWidgets(
    'job submit shows the API message while the company is unverified',
    (tester) async {
      final server = ContractServer()
        ..failPath = '/recruiter/jobs/$jobId/submit'
        ..failBody = jsonEncode({
          'error': {
            'code': 'forbidden',
            'message': 'Your company must be verified before you can submit a job for review.',
          },
        });
      await pumpPage(tester, recruiter('jobs'), server);
      await press(tester, 'Post a job');
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Job title'),
        'New draft',
      );
      await press(tester, 'Save changes');
      await press(tester, 'Submit for review');
      await press(tester, 'Confirm');
      expect(
        find.text(
          'Your company must be verified before you can submit a job for review.',
        ),
        findsOneWidget,
      );
    },
  );
  testWidgets('applicants keep arrival order unless sorted by AI match, and can be filtered', (
    tester,
  ) async {
    final server = ContractServer();
    await pumpPage(tester, recruiter('applicants'), server);
    expect(find.text('0 of 1 skills shown'), findsOneWidget);
    expect(find.text('1 of 1 skills shown'), findsOneWidget);
    expect(find.text('AI Match 100%'), findsWidgets);
    expect(find.text('AI Match 0%'), findsWidgets);
    // Default order is arrival, even though Willow scores higher.
    expect(
      tester.getTopLeft(find.text('Synthetic Rowan').first).dy,
      lessThan(tester.getTopLeft(find.text('Synthetic Willow').first).dy),
    );
    expect(find.text('Skill'), findsNothing);
    expect(find.textContaining('coverage'), findsNothing);
    await tester.tap(find.text('Sort by AI match'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Synthetic Willow').first).dy,
      lessThan(tester.getTopLeft(find.text('Synthetic Rowan').first).dy),
    );
    await tester.tap(find.text('Arrival order'));
    await tester.pumpAndSettle();

    // Filter by score band
    await pickFilter(tester, 'AI match', '80% and above');
    expect(find.text('Synthetic Willow'), findsWidgets);
    expect(find.text('Synthetic Rowan'), findsNothing);
    await pickFilter(tester, 'AI match', 'Below 60%');
    expect(find.text('Synthetic Willow'), findsNothing);
    expect(find.text('Synthetic Rowan'), findsWidgets);
    await pickFilter(tester, 'AI match', 'All scores');

    // Education and experience filters read values from the resume.
    await pickFilter(tester, 'Education', 'Diploma or below');
    expect(find.text('Synthetic Rowan'), findsNothing);
    await pickFilter(tester, 'Education', 'All levels');
    await pickFilter(tester, 'Experience', 'Fresh graduate');
    expect(find.text('Synthetic Willow'), findsNothing);
    expect(find.text('Synthetic Rowan'), findsWidgets);
    await pickFilter(tester, 'Experience', '3+ years');
    expect(find.text('Synthetic Willow'), findsWidgets);
    expect(find.text('Synthetic Rowan'), findsNothing);
    await pickFilter(tester, 'Experience', 'All experience');

    // Skill keyword checks profile skills and skills with evidence.
    await tester.enterText(find.widgetWithText(TextField, 'Key skill keyword'), 'flutter');
    await tester.pumpAndSettle();
    expect(find.text('Synthetic Rowan'), findsWidgets);
    expect(find.text('Synthetic Willow'), findsNothing);
    await tester.enterText(find.widgetWithText(TextField, 'Key skill keyword'), 'dart, sql');
    await tester.pumpAndSettle();
    expect(find.text('Synthetic Willow'), findsWidgets);
    expect(find.text('Synthetic Rowan'), findsNothing);
    await press(tester, 'Reset filters');
    expect(find.text('Synthetic Rowan'), findsWidgets);
    expect(find.text('Synthetic Willow'), findsWidgets);

    await tester.tap(find.text('Shortlisted 0'));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic Rowan'), findsNothing);
    expect(find.text('Synthetic Willow'), findsNothing);
    expect(find.text('No applicants for this selection.'), findsOneWidget);
    // Sorting and filtering never ask the server again.
    expect(
      server.seen.where((r) => r.url.path.endsWith('/applicant-match')),
      hasLength(1),
    );
    expect(server.writes, isEmpty);
  });
  testWidgets('applicant without a score says so and sorts last', (
    tester,
  ) async {
    final server = ContractServer()..unscored = true;
    await pumpPage(tester, recruiter('applicants'), server);
    expect(find.text('AI Match not available'), findsWidgets);
    // Willow applied first but has no score, so Rowan at 0% ranks above.
    expect(
      tester.getTopLeft(find.text('Synthetic Rowan').first).dy,
      lessThan(tester.getTopLeft(find.text('Synthetic Willow').first).dy),
    );
  });

  testWidgets('applicants board menu changes status through the same endpoint', (
    tester,
  ) async {
    final server = ContractServer();
    await pumpPage(tester, recruiter('applicants'), server);
    await tester.tap(find.text('Board'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('board-column-under_review')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('board-menu-$applicationId')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(PopupMenuItem<String>),
        matching: find.text('Under review'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Change application status?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();
    expect(server.status, 'under_review');
    expect(
      server.writes.where(
        (r) => r.url.path == '/recruiter/applications/$applicationId/status',
      ),
      hasLength(1),
    );
    final matchPath = '/recruiter/jobs/$jobId/applicant-match';
    final writeAt = server.seen.indexWhere(
      (r) =>
          r.method == 'PUT' &&
          r.url.path == '/recruiter/applications/$applicationId/status',
    );
    final reloadAt = server.seen.lastIndexWhere(
      (r) => r.url.path == matchPath,
    );
    expect(reloadAt, greaterThan(writeAt));
    expect(
      server.seen.where((r) => r.url.path == matchPath),
      hasLength(2),
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('board-column-under_review')),
        matching: find.text('Synthetic Rowan'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('board-column-applied')),
        matching: find.text('Synthetic Rowan'),
      ),
      findsNothing,
    );
  });

  testWidgets('applicants board opens the interview schedule from the menu', (
    tester,
  ) async {
    final server = ContractServer()..status = 'shortlisted';
    await pumpPage(tester, recruiter('applicants'), server);
    await tester.tap(find.text('Board'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('board-menu-$applicationId')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(PopupMenuItem<String>),
        matching: find.text('Interview'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Schedule interview'), findsOneWidget);
    expect(server.writes, isEmpty);
    await press(tester, 'Cancel');
  });

  testWidgets('applicants board opens the rejection reason from the menu', (
    tester,
  ) async {
    final server = ContractServer()..status = 'shortlisted';
    await pumpPage(tester, recruiter('applicants'), server);
    await tester.tap(find.text('Board'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('board-menu-$applicationId')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(PopupMenuItem<String>),
        matching: find.text('Rejected'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Choose a rejection reason'), findsOneWidget);
    expect(server.writes, isEmpty);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('Choose a rejection reason'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('board-column-shortlisted')),
        matching: find.text('Synthetic Rowan'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('cancelled rejection keeps the card in its column', (
    tester,
  ) async {
    final server = ContractServer()..status = 'shortlisted';
    await pumpPage(tester, recruiter('applicants'), server);
    await tester.tap(find.text('Board'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('board-menu-$applicationId')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(PopupMenuItem<String>),
        matching: find.text('Rejected'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SimpleDialogOption, 'Skills'));
    await tester.pumpAndSettle();
    expect(find.text('Change application status?'), findsOneWidget);
    await press(tester, 'Cancel');
    expect(server.writes, isEmpty);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('board-column-shortlisted')),
        matching: find.text('Synthetic Rowan'),
      ),
      findsOneWidget,
    );
  });
  testWidgets('resume shows beside the evidence and stacks on a narrow screen', (
    tester,
  ) async {
    final server = ContractServer();
    await pumpPage(
      tester,
      recruiter('detail'),
      server,
      desktopLayout: true,
      viewport: const Size(1366, 1400),
    );
    expect(find.text('Submitted resume'), findsOneWidget);
    expect(find.text('Skill evidence'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'View resume'), findsNothing);
    final resume = tester.getRect(find.text('Submitted resume'));
    final evidence = tester.getRect(find.text('AI Match Breakdown'));
    expect(resume.left, lessThan(evidence.left));
    expect((resume.top - evidence.top).abs(), lessThan(8));
    expect(find.text('Download original file'), findsOneWidget);
    expect(
      server.seen.map((r) => r.url.path),
      containsAll([
        '/recruiter/applications/$applicationId/resume/text',
        '/recruiter/applications/$applicationId/resume',
      ]),
    );
    expect(server.writes, isEmpty);
  });
  for (final (name, size) in [
    ('desktop', const Size(1366, 1400)),
    ('phone', const Size(390, 2400)),
  ]) {
    testWidgets('a close match stays missing and quotes the line on $name', (
      tester,
    ) async {
      final server = ContractServer()
        ..closeMatch = {
          'where': 'Synthetic Studio',
          'text': 'Built mobile screens in Flutter',
          'similarity': 0.52,
        };
      await pumpPage(
        tester,
        recruiter('detail'),
        server,
        desktopLayout: size.width > 760,
        viewport: size,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Missing'), findsOneWidget);
      expect(find.text('Missing - close match'), findsOneWidget);
      expect(find.text("'Built mobile screens in Flutter'"), findsOneWidget);
      expect(find.text('Synthetic Studio · not counted as shown'), findsOneWidget);
      expect(find.text('Not in the resume or profile'), findsNothing);
      expect(
        find.byTooltip('Worded differently in the resume. Check it yourself.'),
        findsOneWidget,
      );
    });
  }
  testWidgets('without a close match the row reads as before', (tester) async {
    await pumpPage(tester, recruiter('detail'), ContractServer());
    expect(find.text('Not in the resume or profile'), findsOneWidget);
    expect(find.text('Missing - close match'), findsNothing);
  });
  testWidgets('resume stacks above the evidence on a narrow screen', (
    tester,
  ) async {
    final server = ContractServer();
    await pumpPage(
      tester,
      recruiter('detail'),
      server,
      desktopLayout: true,
      viewport: const Size(900, 1800),
    );
    final resume = tester.getRect(find.text('Submitted resume'));
    final evidence = tester.getRect(find.text('Skill evidence'));
    expect(resume.top, lessThan(evidence.top));
  });
  testWidgets('applicant detail shows the match breakdown and who moved it', (
    tester,
  ) async {
    final server = ContractServer();
    await pumpPage(
      tester,
      recruiter('detail'),
      server,
      desktopLayout: true,
      viewport: const Size(1366, 2400),
    );
    expect(find.text('AI Match Breakdown'), findsOneWidget);
    expect(find.text('Weak match'), findsOneWidget);
    expect(find.text('Missing skills'), findsOneWidget);
    expect(find.text('Matching skills'), findsNothing);
    expect(find.text('Decision support only · the recruiter decides.'), findsOneWidget);
    expect(find.text('Changed by'), findsOneWidget);
    expect(find.text('Candidate'), findsOneWidget);
    expect(find.text('Applied → Under review'), findsOneWidget);
    expect(server.writes, isEmpty);
  });
  testWidgets('image resumes show as an image', (tester) async {
    final server = ContractServer()
      ..resumeMime = 'image/png'
      ..resumeBytes = tinyPng
      ..resumeText = {'text': '', 'mime_type': 'image/png', 'file_removed': false};
    await pumpPage(tester, recruiter('detail'), server);
    expect(find.byType(Image), findsOneWidget);
    expect(find.textContaining('extracted'), findsNothing);
  });
  testWidgets('word resumes show the extracted text', (tester) async {
    final server = ContractServer()
      ..resumeMime =
          'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
      ..resumeText = {
        'text': '## Skills\nSQL and Dart',
        'mime_type':
            'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'file_removed': false,
      };
    await pumpPage(tester, recruiter('detail'), server);
    expect(find.textContaining('This file type cannot be shown here'), findsOneWidget);
    expect(find.textContaining('SQL and Dart'), findsOneWidget);
    expect(find.text('Download original file'), findsOneWidget);
  });
  testWidgets('a removed file shows the extracted text and says so', (
    tester,
  ) async {
    final server = ContractServer()
      ..resumeText = {
        'text': 'Kept text of the resume',
        'mime_type': 'application/pdf',
        'file_removed': true,
      };
    await pumpPage(tester, recruiter('detail'), server);
    expect(find.textContaining('original file was removed after analysis'), findsOneWidget);
    expect(find.text('Kept text of the resume'), findsOneWidget);
    expect(find.text('Download original file'), findsNothing);
    expect(
      server.seen.map((r) => r.url.path),
      isNot(contains('/recruiter/applications/$applicationId/resume')),
    );
  });
  testWidgets('an unreadable file keeps the page and the extracted text', (
    tester,
  ) async {
    final server = ContractServer()..resumeFails = true;
    await pumpPage(tester, recruiter('detail'), server);
    expect(find.text('Skill evidence'), findsOneWidget);
    // Dart appears as an evidence row and a missing pill.
    expect(find.text('Dart'), findsNWidgets(2));
    expect(find.text('Sample resume text'), findsOneWidget);
    expect(find.text('Download original file'), findsNothing);
  });
  testWidgets(
    'detail loads resume, prepares report and requires exact approval before sharing',
    (tester) async {
      final server = ContractServer();
      await pumpPage(tester, recruiter('detail'), server);
      expect(find.text('Dart'), findsNWidgets(2));
      expect(find.text('Missing'), findsOneWidget);
      expect(find.text('Submitted resume'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      final file = server.seen.lastWhere(
        (r) => r.url.path == '/recruiter/applications/$applicationId/resume',
      );
      expect(file.url.queryParameters.keys, ['company_id']);
      await press(tester, 'Prepare evidence report');
      expect(find.text('Evidence report'), findsOneWidget);
      expect(find.text('Prepared automatically'), findsOneWidget);
      expect(find.text('AI-assisted preparation'), findsNothing);
      await press(tester, 'Approve and share');
      expect(find.text('Describe a Dart project.\nVersion 3'), findsOneWidget);
      await press(tester, 'Cancel');
      expect(server.shared, isFalse);
      await press(tester, 'Approve and share');
      await press(tester, 'Confirm');
      expect(server.shared, isTrue);
      expect(server.writes.map((r) => r.url.path).toList(), [
        '/recruiter/applications/$applicationId/report',
        '/recruiter/applications/$applicationId/requests/$requestId/approve',
        '/recruiter/applications/$applicationId/requests/$requestId/share',
      ]);
      expect(find.text('Approve and share'), findsNothing);
    },
  );
  testWidgets('applied status cannot skip stages or schedule an interview', (
    tester,
  ) async {
    final server = ContractServer();
    await pumpPage(tester, recruiter('manage'), server);
    for (final label in [
      'Move to Shortlisted',
      'Move to Offer',
      'Move to Hired',
      'Schedule interview',
    ]) {
      expect(find.text(label), findsNothing);
    }
    expect(
      find.widgetWithText(FilledButton, 'Move to Under review'),
      findsOneWidget,
    );
    expect(find.widgetWithText(OutlinedButton, 'Reject…'), findsOneWidget);
    expect(server.writes, isEmpty);
  });

  testWidgets(
    'manage status is manual and terminal states disable changes and interviews',
    (tester) async {
      final server = ContractServer()..status = 'offer';
      await pumpPage(tester, recruiter('manage'), server);
      await press(tester, 'Move to Hired');
      expect(server.writes, isEmpty);
      await press(tester, 'Cancel');
      expect(server.status, 'offer');
      await press(tester, 'Move to Hired');
      await press(tester, 'Confirm');
      expect(server.status, 'hired');
      expect(find.text('Schedule interview'), findsNothing);
      expect(find.text('Reject…'), findsNothing);
      expect(find.text('Move to Hired'), findsNothing);
    },
  );
  testWidgets(
    'a status change shows the exact email and sends it only on approval',
    (tester) async {
      final server = ContractServer();
      await pumpPage(tester, recruiter('manage'), server);
      await press(tester, 'Move to Under review');
      await press(tester, 'Confirm');
      expect(server.status, 'under_review');
      expect(find.text('Send this email?'), findsOneWidget);
      expect(find.textContaining('Hi Aina'), findsOneWidget);
      await press(tester, 'Do not send');
      expect(server.writes.map((r) => r.method), ['PUT']);
      expect(server.emailed, isFalse);
      await press(tester, 'Email candidate');
      await press(tester, 'Send this email');
      expect(server.emailed, isTrue);
      expect(server.writes.last.method, 'POST');
      expect(
        server.writes.last.url.path,
        '/recruiter/applications/$applicationId/email',
      );
      expect(find.text('The email is on its way.'), findsOneWidget);
      await press(tester, 'Email candidate');
      expect(find.text('Send this email?'), findsNothing);
      expect(
        find.text('An email about this change was already sent.'),
        findsOneWidget,
      );
      expect(server.writes.where((r) => r.method == 'POST').length, 1);
    },
  );

  testWidgets('without server email a status change sends nothing', (
    tester,
  ) async {
    final server = ContractServer()..emailConfigured = false;
    await pumpPage(tester, recruiter('manage'), server);
    await press(tester, 'Move to Under review');
    await press(tester, 'Confirm');
    expect(find.text('Send this email?'), findsNothing);
    expect(find.textContaining('Email is not set up'), findsOneWidget);
    expect(server.writes.map((r) => r.method), ['PUT']);
  });

  testWidgets('a member turns on automatic reports only after confirming', (
    tester,
  ) async {
    final server = ContractServer();
    await pumpPage(tester, recruiter('company'), server);
    final toggle = find.byType(SwitchListTile);
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('never ranks, filters or contacts'),
      findsOneWidget,
    );
    await press(tester, 'Cancel');
    expect(server.writes, isEmpty);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await press(tester, 'Confirm');
    expect(server.writes.single.method, 'PUT');
    expect(server.autoReports, isTrue);
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
  });

  testWidgets('interview form validates date and confirms before saving', (
    tester,
  ) async {
    final server = ContractServer()..status = 'shortlisted';
    await pumpPage(tester, recruiter('manage'), server);
    await press(tester, 'Schedule interview');
    await press(tester, 'Save changes');
    expect(server.writes, isEmpty);
    expect(find.text('Choose a date.'), findsOneWidget);
    expect(find.text('Enter a time.'), findsOneWidget);
    final day = DateTime.now().add(const Duration(days: 10));
    await tester.tap(find.byKey(const Key('interview_at-day')));
    await tester.pumpAndSettle();
    // The calendar opens on today's month; the day may sit in the next one.
    final dayKey = Key('day-${day.year}-${day.month}-${day.day}');
    if (find.byKey(dayKey).evaluate().isEmpty) {
      await tester.tap(find.byTooltip('Next month'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(dayKey));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('interview_at-time')), '9 am');
    final notes = find.widgetWithText(
      TextFormField,
      'Notes for candidate (optional, included in the email)',
    );
    expect(notes, findsOneWidget);
    await tester.enterText(notes, 'Bring a laptop');
    await press(tester, 'Save changes');
    expect(server.writes, isEmpty);
    await press(tester, 'Confirm');
    expect(server.status, 'interview');
    final saved = server.writes.singleWhere(
      (r) => r.url.path.endsWith('/interview'),
    );
    expect(jsonDecode(saved.body)['interview_note'], 'Bring a laptop');
    expect(find.text('Send this email?'), findsOneWidget);
    await press(tester, 'Send this email');
    expect(server.emailed, isTrue);
  });
  for (final page in [
    'company',
    'jobs',
    'new',
    'edit',
    'applicants',
    'detail',
    'manage',
  ]) {
    testWidgets(
      '$page service failure never falls back to samples and retry recovers',
      (tester) async {
        final server = ContractServer()..fail = true;
        await pumpPage(tester, recruiter(page), server);
        expect(
          find.textContaining('The service could not complete'),
          findsOneWidget,
        );
        final content = switch (page) {
          'new' => find.byType(JobFormPage),
          'detail' || 'manage' => find.text('Synthetic Rowan'),
          _ => find.text('Example company'),
        };
        expect(find.text('Preview sample'), findsNothing);
        expect(content, findsNothing);
        server.fail = false;
        await press(tester, 'Try again');
        expect(content, findsWidgets);
        if (page == 'new') {
          expect(tester.widget<JobFormPage>(content).companyId, companyId);
        }
        expect(server.writes, isEmpty);
      },
    );
  }
  for (final public in [true, false]) {
    testWidgets('browse public=$public empty and unavailable states', (
      tester,
    ) async {
      final server = ContractServer()..empty = true;
      await pumpPage(tester, JobBrowsePage(public: public), server);
      expect(find.text('No open jobs match these filters'), findsOneWidget);
      server.fail = true;
      await press(tester, 'Apply Filters');
      expect(
        find.text('Jobs are unavailable. Please try again.'),
        findsOneWidget,
      );
      expect(find.text('Sample engineer'), findsNothing);
      server.fail = false;
      server.empty = false;
      await press(tester, 'Try again');
      expect(find.text('Sample engineer'), findsOneWidget);
    });
  }
  testWidgets('pending API request shows loading and disables actions', (
    tester,
  ) async {
    final server = ContractServer()..pending = Completer<http.Response>();
    final client = MockClient(server.respond);
    addTearDown(client.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          jobsApiProvider.overrideWithValue(
            JobsApi(SeekerApi(client, () => null)),
          ),
        ],
        child: MaterialApp(
          theme: buildAppTheme(GlassTokens.paper),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: const Scaffold(
            body: SingleChildScrollView(child: JobBrowsePage(public: true)),
          ),
        ),
      ),
    );
    await tester.pump();
    // First load shows no bar and no skeleton for one second.
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.byType(Bone), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(Bone), findsWidgets);
    expect(
      find
          .byType(AbsorbPointer)
          .evaluate()
          .any((element) => (element.widget as AbsorbPointer).absorbing),
      isTrue,
    );
    server.pending!.complete(http.Response('[]', 200));
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });
  testWidgets('a refused approval never shares candidate contact', (
    tester,
  ) async {
    final server = ContractServer()
      ..failPath =
          '/recruiter/applications/$applicationId/requests/$requestId/approve';
    await pumpPage(tester, recruiter('detail'), server);
    await press(tester, 'Approve and share');
    await press(tester, 'Confirm');
    expect(server.shared, isFalse);
    expect(server.writes.single.url.path, server.failPath);
    expect(
      find.textContaining('The service could not complete'),
      findsOneWidget,
    );
    expect(find.text('Approve and share'), findsNothing);
  });
  testWidgets('failed application does not report success', (tester) async {
    final server = ContractServer()..failPath = '/seeker/applications';
    await pumpPage(tester, const JobDetailPage(jobId: jobId), server);
    await press(tester, 'Apply Now');
    await choose(
      tester,
      find.byType(DropdownButtonFormField<String>),
      'Sample resume',
    );
    await press(tester, 'Confirm & Submit Application');
    expect(find.text('Applied'), findsNothing);
    expect(
      find.text('Your application could not be submitted. Please try again.'),
      findsOneWidget,
    );
  });
  testWidgets('applications empty, unavailable and recovery states', (
    tester,
  ) async {
    final server = ContractServer()..empty = true;
    await pumpPage(tester, const ApplicationsPage(), server);
    expect(find.text('You have no applications yet.'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(FirstRun),
        matching: find.text('Browse jobs'),
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    server.fail = true;
    await pumpPage(tester, const ApplicationsPage(), server);
    expect(
      find.text('Applications are unavailable. Please try again.'),
      findsOneWidget,
    );
    server.fail = false;
    server.empty = false;
    await press(tester, 'Try again');
    expect(find.text('Sample engineer'), findsOneWidget);
  });
  for (final page in ['jobs', 'applicants']) {
    testWidgets('$page has an empty state', (tester) async {
      final server = ContractServer()..empty = true;
      await pumpPage(tester, recruiter(page), server);
      expect(
        find.text(
          page == 'jobs' ? 'No jobs yet.' : 'No applicants for this selection.',
        ),
        findsOneWidget,
      );
      if (page == 'jobs') {
        expect(
          find.descendant(
            of: find.byType(FirstRun),
            matching: find.text('Post a job'),
          ),
          findsOneWidget,
        );
      }
      expect(server.writes, isEmpty);
    });
  }
  for (final code in [403, 404]) {
    testWidgets(
      'company response $code leaves no company data or sample fallback',
      (tester) async {
        final server = ContractServer()
          ..failPath = '/recruiter/company'
          ..failCode = code;
        await pumpPage(tester, recruiter('company'), server);
        expect(find.text('Example company'), findsNothing);
        expect(find.text('Edit company'), findsNothing);
        expect(find.text('Preview sample'), findsNothing);
        expect(
          find.textContaining('The service could not complete'),
          findsOneWidget,
        );
      },
    );
  }
  test('signed requests refuse missing credentials before HTTP and malformed success is handled', () async {
    var called = false;
    final client = MockClient((request) async {
      called = true;
      return http.Response('not json', 200);
    });
    addTearDown(client.close);
    final api = JobsApi(SeekerApi(client, () => null));
    await expectLater(
      api.call('/recruiter/company', company: companyId),
      throwsException,
    );
    expect(called, isFalse);
    await expectLater(api.call('/jobs'), throwsException);
    expect(called, isTrue);
  });
  testWidgets(
    'a saved report reference restores without starting another preparation',
    (tester) async {
      final server = ContractServer();
      await pumpPage(
        tester,
        const RecruiterWorkspace(
          page: 'detail',
          id: applicationId,
          reportId: runId,
          preview: Text('Preview sample'),
        ),
        server,
      );
      expect(find.text('Prepared automatically'), findsOneWidget);
      expect(server.writes, isEmpty);
      expect(
        server.seen.map((r) => r.url.path),
        contains('/recruiter/applications/$applicationId/report/$runId'),
      );
    },
  );

  test('interview times read the way people type them', () {
    expect(parseTime('14:30'), const TimeOfDay(hour: 14, minute: 30));
    expect(parseTime('9'), const TimeOfDay(hour: 9, minute: 0));
    expect(parseTime('2:30 pm'), const TimeOfDay(hour: 14, minute: 30));
    expect(parseTime('11AM'), const TimeOfDay(hour: 11, minute: 0));
    expect(parseTime('12 am'), const TimeOfDay(hour: 0, minute: 0));
    expect(parseTime('12pm'), const TimeOfDay(hour: 12, minute: 0));
    expect(parseTime('9.15'), const TimeOfDay(hour: 9, minute: 15));
    for (final bad in ['25:00', '13 pm', '10:75', 'noon', '']) {
      expect(parseTime(bad), isNull, reason: bad);
    }
    final stamp = localStamp(
      DateTime(2027, 1, 5),
      const TimeOfDay(hour: 9, minute: 5),
    );
    expect(stamp, startsWith('2027-01-05T09:05:00'));
    expect(
      DateTime.parse(stamp).isAtSameMomentAs(DateTime(2027, 1, 5, 9, 5)),
      isTrue,
    );
  });
}
