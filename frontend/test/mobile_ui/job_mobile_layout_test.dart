import 'dart:convert';

import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/auth/session.dart';
import 'package:careerbridge_ai/features/jobs/job_browse_page.dart';
import 'package:careerbridge_ai/features/jobs/jobs_api.dart';
import 'package:careerbridge_ai/features/jobs/recruiter_workspace.dart';
import 'package:careerbridge_ai/features/jobs/talent_pool_page.dart';
import 'package:careerbridge_ai/features/recruiter/company_profile_page.dart';
import 'package:careerbridge_ai/features/recruiter/recruiter_sample.dart';
import 'package:careerbridge_ai/features/seeker/seeker_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const companyId = '10000000-0000-4000-8000-000000000001';
const jobId = '20000000-0000-4000-8000-000000000001';

class SignedSession extends SessionNotifier {
  SignedSession(this.role);
  final UserRole role;

  @override
  Session build() => Session(status: SessionStatus.signedIn, role: role);
}

Map<String, dynamic> job() => {
  'id': jobId,
  'company_id': companyId,
  'title': 'Aircraft Maintenance Technician',
  'description': 'Maintain aircraft.',
  'location': 'Johor Bahru',
  'work_type': 'full_time',
  'work_mode': 'on_site',
  'experience_level': 'junior',
  'required_skills': ['Autodesk AutoCAD', 'C', 'C++'],
  'industry': 'Logistics',
  'status': 'published',
  'salary_min': 3500,
  'salary_max': 6000,
  'currency': 'MYR',
  'published_at': '2026-12-10T00:00:00Z',
  'company_name': 'Kilat Jaya Technical Services Sdn Bhd',
};

Map<String, dynamic> seekerJob() => {
  ...job(),
  'coverage': 0.5,
  'matched_skills': ['C'],
  'missing_skills': ['C++'],
};

Map<String, dynamic> applicant() => {
  'id': '30000000-0000-4000-8000-000000000001',
  'job_id': jobId,
  'applicant_name': 'Synthetic Rowan',
  'job_title': 'Aircraft Maintenance Technician',
  'company_name': 'Teratai Insight Sdn Bhd',
  'status': 'applied',
  'applied_at': '2026-11-10T08:00:00Z',
  'match': 75,
  'education': 'bachelor',
  'years_experience': 2.0,
  'profile_skills': ['Dart'],
  'skills': [
    {'skill': 'Dart', 'evidence_level': 'documented', 'proof': 'Built app'},
  ],
};

class FakeServer {
  Future<http.Response> respond(http.Request request) async {
    final path = request.url.path;
    dynamic value;
    if (path == '/jobs' || path == '/seeker/jobs/recommended') {
      value = [path == '/jobs' ? job() : seekerJob()];
    } else if (path == '/seeker/external-jobs') {
      value = [];
    } else if (path == '/recruiter/companies') {
      value = [
        {
          'id': companyId,
          'name': 'Teratai Insight Sdn Bhd',
          'verification_status': 'verified',
        },
      ];
    } else if (path == '/recruiter/company') {
      value = {
        'id': companyId,
        'name': 'Teratai Insight Sdn Bhd',
        'verification_status': 'verified',
        'industry': 'Technology',
        'location': 'Kuala Lumpur',
        'website': 'https://example.test',
        'registration_no': '200501380507',
        'description':
            'Retail analytics team in Kuala Lumpur that helps shops read their sales data.',
      };
    } else if (path == '/recruiter/company/auto-reports') {
      value = {'enabled': false, 'by_me': false, 'version': 1};
    } else if (path == '/recruiter/jobs') {
      value = [job()];
    } else if (path == '/recruiter/jobs/$jobId/applicant-match') {
      value = [applicant()];
    } else if (path == '/recruiter/talent-pool') {
      value = {
        'pool': {'count': 17, 'hidden': false},
        'matching': {'count': 0, 'hidden': false},
        'per_requirement': [
          {'kind': 'skill', 'value': 'Dart', 'count': 15, 'hidden': false},
          {'kind': 'experience', 'value': 'junior', 'count': 0, 'hidden': false},
          {'kind': 'location', 'value': 'Johor Bahru', 'count': 0, 'hidden': false},
        ],
        'breakdown': [
          {
            'kind': 'skill',
            'value': 'Dart',
            'shut_out_alone': {'count': 15, 'hidden': false},
            'fit_without': {'count': 2, 'hidden': false},
            'unlocked': {'count': 2, 'hidden': false},
          },
        ],
      };
    } else {
      throw StateError('Unexpected request: $path');
    }
    return http.Response(
      jsonEncode(value),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
}

Future<void> pumpPage(
  WidgetTester tester,
  Widget page, {
  Size size = const Size(390, 844),
  UserRole role = UserRole.recruiter,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final client = MockClient(FakeServer().respond);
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
  container.read(companySelectionProvider.notifier).select(companyId);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildAppTheme(GlassTokens.paper),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(body: SingleChildScrollView(child: page)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('public jobs fit a phone and filters start collapsed', (
    tester,
  ) async {
    await pumpPage(
      tester,
      const JobBrowsePage(public: true),
      role: UserRole.jobSeeker,
    );
    expect(find.text('Filter Open Jobs'), findsNothing);
    expect(find.text('Aircraft Maintenance Technician'), findsOneWidget);

    final salary = find.text('RM 3,500 – RM 6,000');
    final button = find.widgetWithText(OutlinedButton, 'View Detail');
    expect(
      tester.getTopLeft(button).dy,
      greaterThan(tester.getBottomLeft(salary).dy),
    );
    expect(tester.getSize(button).width, greaterThan(300));

    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    expect(find.text('Filter Open Jobs'), findsOneWidget);
    expect(find.text('Keyword'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Showing 1 open job')).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.text('Reset All')).dy),
    );

    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    expect(find.text('Filter Open Jobs'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('seeker jobs stack the chip, sort line, match box and count', (
    tester,
  ) async {
    await pumpPage(tester, const JobBrowsePage(), role: UserRole.jobSeeker);
    final title = find.text('Recommended Open Jobs');
    final chip = find.text('Skill Fit Active');
    expect(
      tester.getTopLeft(chip).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(title).dy),
    );
    final vacancies = find.text('Open Vacancies');
    final sorted = find.text(
      'Sorted by: Skill Coverage (Highest First)',
      findRichText: true,
    );
    expect(
      tester.getTopLeft(sorted).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(vacancies).dy),
    );
    final salary = find.text('RM 3,500 – RM 6,000');
    final match = find.text('50%');
    expect(
      tester.getTopLeft(match).dy,
      greaterThan(tester.getBottomLeft(salary).dy),
    );
    expect(find.text('View Detail'), findsOneWidget);

    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Showing 1 open job')).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.text('Reset All')).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'desktop jobs keep filters open and the sort line beside the title',
    (tester) async {
      await pumpPage(
        tester,
        const JobBrowsePage(),
        size: const Size(1280, 900),
        role: UserRole.jobSeeker,
      );
      expect(find.text('Filter Open Jobs'), findsOneWidget);
      expect(find.text('Filters'), findsNothing);
      final title = find.text('Open Vacancies');
      final sorted = find.text(
        'Sorted by: Skill Coverage (Highest First)',
        findRichText: true,
      );
      expect(
        tester.getTopLeft(sorted).dy,
        lessThan(tester.getBottomLeft(title).dy),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('recruiter applicant filters fill the phone width', (
    tester,
  ) async {
    await pumpPage(
      tester,
      const RecruiterWorkspace(
        page: 'applicants',
        preview: Text('Preview sample'),
      ),
    );
    expect(find.text('Filter applicants'), findsOneWidget);
    final dropdowns = find.byType(DropdownButtonFormField<String>);
    expect(dropdowns, findsNWidgets(4));
    for (var i = 0; i < 4; i++) {
      expect(tester.getSize(dropdowns.at(i)).width, greaterThan(300));
    }
    final keyword = find.byType(TextField);
    expect(tester.getSize(keyword).width, greaterThan(300));
    expect(
      tester.getTopLeft(keyword).dy,
      greaterThan(tester.getBottomLeft(dropdowns.at(3)).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('recruiter company edit button sits under the name', (
    tester,
  ) async {
    await pumpPage(
      tester,
      const RecruiterWorkspace(
        page: 'company',
        preview: Text('Preview sample'),
      ),
    );
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    final name = tester.getRect(find.text('Teratai Insight Sdn Bhd'));
    final edit = tester.getRect(
      find.widgetWithText(FilledButton, 'Edit company'),
    );
    expect(name.width, greaterThan(180));
    expect(edit.top, greaterThan(name.bottom));
    expect(tester.takeException(), isNull);
  });

  testWidgets('sample company profile header stacks on a phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(GlassTokens.paper),
        home: Scaffold(
          body: SingleChildScrollView(
            child: CompanyProfilePage(store: RecruiterSample()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final name = tester.getRect(find.text('Zenith Global Solutions Sdn Bhd'));
    final edit = tester.getRect(
      find.widgetWithText(FilledButton, 'Edit company'),
    );
    expect(name.width, greaterThan(180));
    expect(edit.top, greaterThan(name.bottom));
    expect(tester.takeException(), isNull);
  });

  testWidgets('talent pool says below on a phone and stacks the draft header', (
    tester,
  ) async {
    await pumpPage(tester, const TalentPoolPage(initialJob: jobId));
    expect(find.text('Toggle rules below'), findsOneWidget);
    expect(find.text('Toggle rules on the left'), findsNothing);
    final heading = find.text('Job Draft Requirements');
    final reset = find.text('Reset Defaults');
    expect(
      tester.getTopLeft(reset).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(heading).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('talent pool keeps the left wording on desktop', (tester) async {
    await pumpPage(
      tester,
      const TalentPoolPage(initialJob: jobId),
      size: const Size(1280, 900),
    );
    expect(find.text('Toggle rules on the left'), findsOneWidget);
    expect(find.text('Toggle rules below'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
