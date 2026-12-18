import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/testing/analysis_steps.dart';
import 'package:careerbridge_ai/features/testing/thinking_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> pumpSteps(
  WidgetTester tester,
  Map<String, dynamic> task, {
  VoidCallback? onRetry,
  bool calm = true,
}) => tester.pumpWidget(
  MaterialApp(
    theme: buildAppTheme(GlassTokens.paper),
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: calm),
      child: Scaffold(
        body: AnalysisSteps(task: task, onRetry: onRetry),
      ),
    ),
  ),
);

void main() {
  testWidgets('lists the backend stages while processing', (tester) async {
    await pumpSteps(tester, {
      'status': 'processing',
      'step': 'Reading the details with AI',
    });
    for (final stage in analysisStages) {
      expect(find.text(stage), findsOneWidget);
    }
    expect(find.text('Working'), findsOneWidget);
    expect(find.text('Failed'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (w) => w is ThinkingText && w.text == 'Reading the details with AI',
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (w) => w is ThinkingText && w.text == 'Scoring the fit',
      ),
      findsNothing,
    );
  });

  testWidgets('advances only when the task step changes', (tester) async {
    await pumpSteps(tester, {
      'status': 'processing',
      'step': 'Reading the file',
    });
    expect(
      find.byWidgetPredicate(
        (w) => w is ThinkingText && w.text == 'Reading the file',
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 20));
    expect(
      find.byWidgetPredicate(
        (w) => w is ThinkingText && w.text == 'Reading the file',
      ),
      findsOneWidget,
    );
    await pumpSteps(tester, {
      'status': 'processing',
      'step': 'Scoring the fit',
    });
    expect(
      find.byWidgetPredicate(
        (w) => w is ThinkingText && w.text == 'Scoring the fit',
      ),
      findsOneWidget,
    );
  });

  testWidgets('running label shimmer covers only the text width', (
    tester,
  ) async {
    await pumpSteps(tester, {
      'status': 'processing',
      'step': 'Reading the file',
    }, calm: false);
    await tester.pump();
    final thinking = find.byWidgetPredicate(
      (w) => w is ThinkingText && w.text == 'Reading the file',
    );
    final cardWidth = tester
        .getSize(find.byKey(const Key('task-status')))
        .width;
    final mask = find.descendant(
      of: thinking,
      matching: find.byType(ShaderMask),
    );
    expect(tester.getSize(mask).width, lessThan(cardWidth / 2));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('pending task keeps every step waiting', (tester) async {
    await pumpSteps(tester, {'status': 'pending', 'step': 'Waiting to start'});
    expect(find.byType(ThinkingText), findsNothing);
    expect(find.text('Working'), findsOneWidget);
    final line = tester.widget<TweenAnimationBuilder<double>>(
      find.descendant(
        of: find.byType(ClipRRect),
        matching: find.byType(TweenAnimationBuilder<double>),
      ),
    );
    expect(line.tween.end, 0);
    final visible = tester
        .widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity))
        .where((w) => w.opacity == 1);
    expect(visible, hasLength(analysisStages.length));
    expect(
      visible.every((w) => (w.child! as AnimatedScale).child is Container),
      isTrue,
    );
  });

  testWidgets('done state shows the Done summary', (tester) async {
    await pumpSteps(tester, {'status': 'completed'});
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('Opening your result…'), findsOneWidget);
    expect(find.byType(ThinkingText), findsNothing);
  });

  testWidgets('completed task marks every row done', (tester) async {
    await pumpSteps(tester, {'status': 'completed'});
    final visible = tester
        .widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity))
        .where((w) => w.opacity == 1)
        .toList();
    expect(visible, hasLength(analysisStages.length));
    expect(
      visible.every(
        (w) =>
            w.child is AnimatedScale &&
            (w.child! as AnimatedScale).child is TweenAnimationBuilder<double>,
      ),
      isTrue,
    );
  });

  testWidgets('failed task explains why and retries', (tester) async {
    var retried = false;
    await pumpSteps(tester, {
      'status': 'failed',
      'error': 'This file type is not supported.',
    }, onRetry: () => retried = true);
    expect(find.text('We could not finish this analysis'), findsOneWidget);
    expect(find.text('This file type is not supported.'), findsOneWidget);
    expect(find.text('Failed'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    expect(retried, isTrue);
  });

  testWidgets('failed task without a step keeps the last known step', (
    tester,
  ) async {
    await pumpSteps(tester, {
      'status': 'processing',
      'step': 'Scoring the fit',
    });
    await pumpSteps(tester, {
      'status': 'failed',
      'step': null,
      'error': 'The service is busy.',
    });
    expect(find.text('Scoring the fit'), findsOneWidget);
    expect(
      find.ancestor(
        of: find.byIcon(Icons.close),
        matching: find.byWidgetPredicate(
          (w) => w is AnimatedOpacity && w.opacity == 1,
        ),
      ),
      findsOneWidget,
    );
    expect(find.byType(ThinkingText), findsNothing);
    expect(find.text('Failed'), findsOneWidget);
  });

  testWidgets('reduced motion keeps the shimmer static and spinner stopped', (
    tester,
  ) async {
    await pumpSteps(tester, {
      'status': 'processing',
      'step': 'Reading the file',
    });
    expect(find.byType(ShaderMask), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('motion runs the shimmer and spinner', (tester) async {
    await pumpSteps(tester, {
      'status': 'processing',
      'step': 'Reading the file',
    }, calm: false);
    await tester.pump();
    expect(find.byType(ShaderMask), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('task steps expose labels for screen readers', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpSteps(tester, {
      'status': 'processing',
      'step': 'Reading the file',
    });
    expect(find.bySemanticsLabel('Task steps'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Reading the file in progress'),
      findsOneWidget,
    );
    expect(
      tester.getSemantics(
        find.bySemanticsLabel('Reading the file in progress'),
      ),
      matchesSemantics(
        label: 'Reading the file in progress',
        isLiveRegion: true,
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Working')),
      matchesSemantics(label: 'Working', isLiveRegion: true),
    );
    semantics.dispose();
  });
}
