import 'dart:convert';

import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/admin/system_check_page.dart';
import 'package:careerbridge_ai/features/auth/session.dart';
import 'package:careerbridge_ai/features/seeker/seeker_api.dart';
import 'package:careerbridge_ai/features/shell/nav_items.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> row(
  String key,
  String label,
  String tag, {
  bool ok = true,
  String? error,
}) => {
  'key': key,
  'label': label,
  'tag': tag,
  'status': ok ? 'pass' : 'fail',
  'detail': ok ? 'Fine.' : null,
  'error': error,
};

final rows = [
  row('api', 'API health', 'API'),
  row('database', 'Database', 'API'),
  row('model', 'Deployed ML model', 'AI'),
  row(
    'deepseek',
    'DeepSeek reachable',
    'AI',
    ok: false,
    error: 'DEEPSEEK_API_KEY is not set.',
  ),
  row('jooble', 'Jooble key configured', 'API'),
  row('ocr', 'OCR available', 'AI'),
];

Future<List<http.Request>> pump(
  WidgetTester tester,
  Future<http.Response> Function(http.Request) answer,
) async {
  final seen = <http.Request>[];
  tester.view.physicalSize = const Size(1280, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final client = MockClient((request) {
    seen.add(request);
    return answer(request);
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
            child: Padding(padding: EdgeInsets.all(24), child: SystemCheckPage()),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return seen;
}

void main() {
  testWidgets('rows wait until the checks are run, then show pass or fail', (
    tester,
  ) async {
    final seen = await pump(
      tester,
      (request) async => http.Response(
        jsonEncode(rows),
        200,
        headers: {'content-type': 'application/json'},
      ),
    );
    expect(seen, isEmpty);
    expect(find.text('Waiting'), findsNWidgets(6));
    expect(find.text('AI'), findsNWidgets(3));
    expect(find.text('API'), findsNWidgets(3));

    await tester.tap(find.text('Run all checks'));
    await tester.pumpAndSettle();
    expect(seen.single.method, 'GET');
    expect(seen.single.url.path, '/admin/system-check');
    expect(find.text('Waiting'), findsNothing);
    expect(find.text('Passed'), findsNWidgets(5));
    expect(find.text('Failed'), findsOneWidget);
    expect(find.text('5 / 6 passed'), findsOneWidget);
    // The error stays folded until the row is opened.
    expect(find.text('DEEPSEEK_API_KEY is not set.'), findsNothing);
    await tester.tap(find.text('DeepSeek reachable'));
    await tester.pumpAndSettle();
    expect(find.text('DEEPSEEK_API_KEY is not set.'), findsOneWidget);
  });

  testWidgets('a failed request shows the error and can be retried', (
    tester,
  ) async {
    var calls = 0;
    await pump(tester, (request) async {
      calls++;
      return calls == 1
          ? http.Response('{"detail":"Admin access required."}', 403)
          : http.Response(
              jsonEncode([for (final r in rows) {...r, 'status': 'pass'}]),
              200,
              headers: {'content-type': 'application/json'},
            );
    });
    await tester.tap(find.text('Run all checks'));
    await tester.pumpAndSettle();
    expect(find.text('Waiting'), findsNWidgets(6));
    expect(find.text('Try again'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('6 / 6 passed'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  test('the admin menu lists the check page', () {
    final paths = [for (final i in navItemsByRole[UserRole.admin]!) i.path];
    expect(paths, contains('/admin/system-check'));
  });
}
