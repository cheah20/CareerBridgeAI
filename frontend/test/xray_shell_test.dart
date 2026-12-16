import 'dart:convert';

import 'package:careerbridge_ai/app/router.dart';
import 'package:careerbridge_ai/features/seeker/seeker_api.dart';
import 'package:careerbridge_ai/features/testing/xray_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';
import 'helpers.dart';

// 1x1 PNG, enough for the page image
const png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

void main() {
  testWidgets('X-ray opens over the whole window from the analysis page', (
    tester,
  ) async {
    final seeker = SeekerApi(
      MockClient((request) async {
        if (request.url.path.endsWith('/xray')) {
          return http.Response(
            jsonEncode({
              'pages': [
                {
                  'number': 1,
                  'text': 'Skills: SQL',
                  'boxes': [],
                  'confidence': null,
                  'image': png,
                },
              ],
              'proofs': [],
              'layout_problems': [],
              'method': 'pdf-text',
              'document': null,
            }),
            200,
          );
        }
        return http.Response(jsonEncode([]), 200);
      }),
      () => 'x',
    );
    final container = await pumpApp(
      tester,
      const Size(1900, 1000),
      auth: FakeAuthBackend(savedToken: 's@example.test'),
      profiles: FakeProfileApi({'s@example.test': 'job_seeker'}),
      seeker: seeker,
    );
    container.read(routerProvider).go('/seeker/analyse');
    await tester.pumpAndSettle();
    expect(find.text('New analysis'), findsOneWidget);
    Navigator.of(
      tester.element(find.text('New analysis')),
      rootNavigator: true,
    ).push(
      MaterialPageRoute<void>(builder: (_) => const XrayPage(entryId: 'e1')),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Resume X-ray'), findsWidgets);
    expect(find.text('Skills: SQL'), findsOneWidget);
  });
}
