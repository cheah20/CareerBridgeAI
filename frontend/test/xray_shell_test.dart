import 'dart:convert';

import 'package:careerbridge_ai/app/router.dart';
import 'package:careerbridge_ai/features/seeker/seeker_api.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';
import 'helpers.dart';

// A 1x1 PNG image is enough for the page preview.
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
      testing: FakeTestingApi(),
    );
    container
        .read(routerProvider)
        .go('/seeker/analyse?analysis=20261018-120000-abc123');
    await tester.pumpAndSettle();
    // Middle of the view, clear of the glass top bar.
    Scrollable.ensureVisible(
      tester.element(find.text('Resume X-ray')),
      alignment: .5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resume X-ray'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Resume X-ray'), findsOneWidget);
    expect(find.text('Skills: SQL'), findsOneWidget);
    // Back returns to the analysis, as does browser Back.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Skills: SQL'), findsNothing);
    expect(find.text('Resume X-ray'), findsOneWidget);
  });
}
