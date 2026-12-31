import 'dart:convert';

import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/jobs/applicant_ask.dart';
import 'package:careerbridge_ai/features/seeker/seeker_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('asks a question and shows the checked quotes', (tester) async {
    final seen = <http.Request>[];
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final client = MockClient((request) async {
      seen.add(request);
      final q = jsonDecode(request.body)['question'];
      if (q == 'Any Rust?') {
        return http.Response(
          jsonEncode({
            'error': {
              'message': 'AI explanations are not configured on this server.',
            },
          }),
          503,
        );
      }
      return http.Response(
        jsonEncode({
          'answer': 'They built Power BI dashboards.',
          'quotes': ['Built monthly sales dashboards in Power BI'],
          'dropped': 1,
          'found': true,
          'run_id': 'r1',
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          seekerApiProvider.overrideWithValue(SeekerApi(client, () => 'token')),
        ],
        child: MaterialApp(
          theme: buildAppTheme(GlassTokens.paper),
          home: const Scaffold(
            body: SingleChildScrollView(
              child: ApplicantAsk(applicationId: 'app-1'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text(askIdeas.first));
    await tester.pumpAndSettle();
    expect(seen.single.url.path, '/recruiter/applications/app-1/ask');
    expect(jsonDecode(seen.single.body), {'question': askIdeas.first});
    expect(find.text('They built Power BI dashboards.'), findsOneWidget);
    expect(
      find.text('“Built monthly sales dashboards in Power BI”'),
      findsOneWidget,
    );
    expect(find.textContaining('1 quote(s) were removed'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('ask-question')), 'Any Rust?');
    await tester.tap(find.text('Ask'));
    await tester.pumpAndSettle();
    expect(
      find.text('AI explanations are not configured on this server.'),
      findsOneWidget,
    );
  });
}
