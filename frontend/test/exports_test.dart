import 'dart:convert';

import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/admin/exports_page.dart';
import 'package:careerbridge_ai/features/seeker/seeker_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('each export downloads its CSV and shows the row count', (
    tester,
  ) async {
    final seen = <http.Request>[];
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final client = MockClient((request) async {
      seen.add(request);
      if (request.url.path.endsWith('/ai_usage')) {
        return http.Response(
          jsonEncode({
            'error': {'message': 'The service is busy.'},
          }),
          503,
        );
      }
      return http.Response(
        jsonEncode({
          'file': 'careerbridge-jobs-2026-12-31.csv',
          'rows': 2,
          'csv': 'Job ID,Title\r\nj1,Clerk\r\nj2,Driver\r\n',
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
            body: SingleChildScrollView(child: ExportsPage()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(seen, isEmpty);
    expect(find.text('Download CSV'), findsNWidgets(exportKinds.length));
    await tester.tap(find.byKey(const Key('export-jobs')));
    await tester.pumpAndSettle();
    expect(seen.single.url.path, '/admin/exports/jobs');
    expect(copied, contains('j2,Driver'));
    expect(find.text('Downloaded 2 rows.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('export-ai_usage')));
    await tester.pumpAndSettle();
    expect(find.text('The service is busy.'), findsOneWidget);
  });
}
