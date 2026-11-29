import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/testing/testing_api.dart';
import 'package:careerbridge_ai/features/testing/writing_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  for (final model in [true, false]) {
    testWidgets('an editable draft shows the honest marker: $model', (
      tester,
    ) async {
      final api = FakeTestingApi();
      (api.writingResult['receipt'] as Map)['model_used'] = model;
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = call.arguments['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [testingApiProvider.overrideWithValue(api)],
          child: MaterialApp(
            theme: ThemeData(extensions: const [GlassTokens.paper]),
            home: const Scaffold(
              body: SingleChildScrollView(
                child: WritingSection(entryId: 'entry'),
              ),
            ),
          ),
        ),
      );
      expect(api.writingCalls, isEmpty);
      await tester.enterText(find.byType(TextField).at(0), 'Analyst');
      await tester.enterText(find.byType(TextField).at(1), 'SQL reporting');
      await tester.tap(find.text('Write a draft'));
      await tester.pumpAndSettle();
      expect(api.writingCalls.single, ['entry', 'Analyst', 'SQL reporting']);
      expect(
        find.textContaining(
          model ? 'AI-assisted preparation' : 'Prepared automatically',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'The job asks for SQL. It is not in your resume yet, so the draft does not claim it.',
        ),
        findsOneWidget,
      );
      expect(find.text('Skills used: Python'), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(2), 'My edited message');
      await tester.ensureVisible(find.text('Copy'));
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(copied, 'My edited message');
    });
  }

  testWidgets('a failed request shows a gentle error', (tester) async {
    final api = FakeTestingApi()..writingError = true;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [testingApiProvider.overrideWithValue(api)],
        child: MaterialApp(
          theme: ThemeData(extensions: const [GlassTokens.paper]),
          home: const Scaffold(
            body: SingleChildScrollView(
              child: WritingSection(entryId: 'entry'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Write a draft'));
    await tester.pumpAndSettle();
    expect(
      find.text('Your draft could not be prepared. Please try again.'),
      findsOneWidget,
    );
    expect(find.text('Copy'), findsNothing);
  });
}
