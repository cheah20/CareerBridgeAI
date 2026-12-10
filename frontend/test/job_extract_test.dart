import 'dart:convert';

import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/jobs/jobs_api.dart';
import 'package:careerbridge_ai/features/recruiter/job_form_page.dart';
import 'package:careerbridge_ai/features/seeker/seeker_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const company = '10000000-0000-4000-8000-000000000001';

void main() {
  Future<List<http.Request>> pumpForm(
    WidgetTester tester, {
    int status = 200,
  }) async {
    tester.view.physicalSize = const Size(1440, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final seen = <http.Request>[];
    final client = MockClient((request) async {
      seen.add(request);
      return http.Response(
        jsonEncode({
          'required': ['Excel', 'SQL'],
          'nice_to_have': ['Python'],
        }),
        status,
      );
    });
    addTearDown(client.close);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [GlassTokens.paper]),
        home: Scaffold(
          body: SingleChildScrollView(
            child: JobFormPage(
              jobsApi: JobsApi(SeekerApi(client, () => 'token')),
              companyId: company,
            ),
          ),
        ),
      ),
    );
    return seen;
  }

  testWidgets('Extract skills fills the skills field and saves nothing', (
    tester,
  ) async {
    final seen = await pumpForm(tester);
    await tester.enterText(
      find.byKey(const Key('job-description')),
      'We use SQL and Excel. Python is a plus.',
    );
    await tester.enterText(find.byKey(const Key('job-skills')), 'Git, sql');
    await tester.tap(find.text('Extract skills'));
    await tester.pumpAndSettle();
    expect(seen, hasLength(1));
    expect(seen.single.method, 'POST');
    expect(seen.single.url.path, '/recruiter/jobs/extract-skills');
    expect(seen.single.url.queryParameters['company_id'], company);
    expect(jsonDecode(seen.single.body), {
      'text': 'We use SQL and Excel. Python is a plus.',
    });
    final field = tester.widget<TextFormField>(
      find.byKey(const Key('job-skills')),
    );
    expect(field.controller!.text, 'Git, sql, Excel');
    expect(
      find.text('Nice to have, not saved with the job: Python'),
      findsOneWidget,
    );
  });

  testWidgets('Extract skills asks for a description first', (tester) async {
    final seen = await pumpForm(tester);
    await tester.tap(find.text('Extract skills'));
    await tester.pumpAndSettle();
    expect(seen, isEmpty);
    expect(find.text('Write the job description first.'), findsOneWidget);
  });

  testWidgets('Extract skills keeps the field when the request fails', (
    tester,
  ) async {
    final seen = await pumpForm(tester, status: 503);
    await tester.enterText(find.byKey(const Key('job-description')), 'SQL');
    await tester.enterText(find.byKey(const Key('job-skills')), 'Git');
    await tester.tap(find.text('Extract skills'));
    await tester.pumpAndSettle();
    expect(seen, hasLength(1));
    final field = tester.widget<TextFormField>(
      find.byKey(const Key('job-skills')),
    );
    expect(field.controller!.text, 'Git');
    expect(
      find.textContaining('The service is unavailable. Please try again.'),
      findsOneWidget,
    );
  });
}
