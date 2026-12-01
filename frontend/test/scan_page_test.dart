import 'dart:typed_data';

import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/testing/resume_analysis_page.dart';
import 'package:careerbridge_ai/features/testing/testing_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

class ScanApi extends FakeTestingApi {
  bool uploaded = false;

  @override
  Future<Map<String, dynamic>> startAnalysis({
    required Uint8List bytes,
    required String fileName,
    required String roleId,
    required String level,
    required bool useLlm,
  }) async {
    expect(bytes, [1, 2, 3]);
    expect(fileName, 'photo.png');
    expect(roleId, 'data-analyst');
    uploaded = true;
    return {'id': 'scan-task', 'status': 'pending'};
  }

  @override
  Future<Map<String, dynamic>> task(String id) async {
    expect(id, 'scan-task');
    return {'id': id, 'status': 'completed', 'entry': sampleEntryV2()};
  }
}

void main() {
  testWidgets(
    'photo selection submits only after an explicit analysis action',
    (tester) async {
      final api = ScanApi();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [testingApiProvider.overrideWithValue(api)],
          child: MaterialApp(
            theme: ThemeData(extensions: [GlassTokens.paper]),
            home: Scaffold(
              body: SingleChildScrollView(
                child: ResumeAnalysisPage(
                  scan: true,
                  photoPicker: (camera) async {
                    expect(camera, isTrue);
                    return (
                      name: 'photo.png',
                      bytes: Uint8List.fromList([1, 2, 3]),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Take a photo'));
      await tester.pumpAndSettle();
      expect(api.uploaded, isFalse);
      await tester.tap(find.byKey(const Key('field')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Data & Artificial Intelligence').last);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('role-Data & Artificial Intelligence')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Data Analyst').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('analyse')));
      await tester.tap(find.byKey(const Key('analyse')));
      await tester.pump();
      expect(api.uploaded, isTrue);
      expect(find.byKey(const Key('task-status')), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Your result'), findsOneWidget);
      expect(find.text('Score: 74'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  for (final width in [320.0, 390.0]) {
    testWidgets('scan upload and compact result fit at $width', (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [testingApiProvider.overrideWithValue(FakeTestingApi())],
          child: MaterialApp(
            theme: ThemeData(extensions: [GlassTokens.paper]),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(16),
                child: ResumeAnalysisPage(scan: true),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Take a photo'), findsOneWidget);
      expect(find.text('Choose a photo'), findsOneWidget);
      expect(find.byKey(const Key('pick-resume')), findsNothing);
      expect(
        tester.widget<FilledButton>(find.byKey(const Key('analyse'))).onPressed,
        isNull,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: [GlassTokens.paper]),
          home: const Scaffold(
            body: ScanResult(
              entry: {
                'role': {'title': 'Data analyst'},
                'assessment': {'label': 'Keep practising', 'score': 42},
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Score: 42'), findsOneWidget);
      expect(
        find.text(
          'Your photo was removed. Your analysis is saved in your logbook.',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
