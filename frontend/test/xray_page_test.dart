import 'dart:convert';
import 'dart:math';

import 'package:careerbridge_ai/features/seeker/seeker_api.dart';
import 'package:careerbridge_ai/features/testing/xray_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final access = base64Encode(
    List.generate(32, (_) => Random.secure().nextInt(256)),
  );
  testWidgets('shows page text, layout warnings and skill proof together', (
    tester,
  ) async {
    final client = MockClient((request) async {
      expect(request.url.path, '/seeker/logbook/sample/xray');
      return http.Response(
        jsonEncode({
          'pages': [
            {
              'number': 1,
              'text': 'Skills: SQL',
              'image': null,
              'confidence': 0.9,
              'boxes': [
                {'text': 'SQL', 'confidence': 0.9},
              ],
            },
          ],
          'layout_problems': ['Check the column order.'],
          'proofs': [
            {'skill': 'SQL', 'page': 1, 'line': 'Skills: SQL'},
            {
              'skill': 'Java',
              'page': null,
              'line': 'No matching text found. Check this skill.',
            },
          ],
          'document': null,
        }),
        200,
      );
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          seekerApiProvider.overrideWithValue(SeekerApi(client, () => access)),
        ],
        child: const MaterialApp(home: XrayPage(entryId: 'sample')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Resume X-ray'), findsOneWidget);
    expect(find.text('Skills: SQL'), findsOneWidget);
    expect(find.text('Check the column order.'), findsOneWidget);
    expect(find.text('OCR confidence: 90%'), findsOneWidget);
    expect(find.text('SQL: Page 1 · Skills: SQL'), findsOneWidget);
    expect(
      find.text('Java: No matching text found. Check this skill.'),
      findsOneWidget,
    );
    client.close();
  });

  testWidgets('docx clearly explains the layout download and extracted text', (
    tester,
  ) async {
    final client = MockClient(
      (request) async => http.Response(
        jsonEncode({
          'document': base64Encode(utf8.encode('synthetic document')),
          'pages': [
            {
              'number': 1,
              'text': 'Extracted SQL experience',
              'image': null,
              'confidence': null,
              'boxes': [],
            },
          ],
          'layout_problems': [],
          'proofs': [],
        }),
        200,
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          seekerApiProvider.overrideWithValue(SeekerApi(client, () => access)),
        ],
        child: const MaterialApp(home: XrayPage(entryId: 'sample')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Download uploaded document'), findsOneWidget);
    expect(find.text('Extracted SQL experience'), findsOneWidget);
    expect(
      find.text(
        'DOCX layout preview is unavailable. Read the extracted text below, or download your document to check its original layout.',
      ),
      findsOneWidget,
    );
    expect(find.text('Page 1'), findsNothing);
    client.close();
  });

  testWidgets('failed private request shows no stale resume and can retry', (
    tester,
  ) async {
    var fail = true;
    final client = MockClient(
      (request) async => fail
          ? http.Response('{}', 404)
          : http.Response(
              jsonEncode({
                'pages': [],
                'layout_problems': [],
                'proofs': [],
                'document': null,
              }),
              200,
            ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          seekerApiProvider.overrideWithValue(SeekerApi(client, () => access)),
        ],
        child: const MaterialApp(home: XrayPage(entryId: 'foreign')),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Your resume could not be opened. Please try again.'),
      findsOneWidget,
    );
    expect(find.text('Skill proof lines'), findsNothing);
    fail = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Skill proof lines'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    client.close();
  });
}
