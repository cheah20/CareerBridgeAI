import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/core/widgets/glass.dart';
import 'package:careerbridge_ai/features/auth/auth_backend.dart';
import 'package:careerbridge_ai/features/auth/local_demo.dart';
import 'package:careerbridge_ai/features/auth/login_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

Widget _scene(GlassTokens tokens, {bool still = true, bool aurora = true}) =>
    MaterialApp(
      theme: buildAppTheme(tokens),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: Scaffold(body: SceneBackground(aurora: aurora, photo: true)),
        ),
      ),
    );

Widget _login(AuthBackend auth, {required bool still}) => ProviderScope(
  overrides: [
    authBackendProvider.overrideWithValue(auth),
    demoAccountsProvider.overrideWithValue(const []),
  ],
  child: MaterialApp(
    theme: buildAppTheme(GlassTokens.paper),
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: still),
        child: const LoginPage(),
      ),
    ),
  ),
);

void main() {
  testWidgets('background paints in light and dark', (tester) async {
    for (final tokens in [GlassTokens.paper, GlassTokens.night]) {
      await tester.pumpWidget(_scene(tokens));
      await tester.pump();
      final paint = find.descendant(
        of: find.byType(SceneBackground),
        matching: find.byType(CustomPaint),
      );
      expect(tokens.sceneBands.length, inInclusiveRange(3, 4));
      expect(paint, findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('app background stays plain in light and drifts in dark', (
    tester,
  ) async {
    final paint = find.descendant(
      of: find.byType(SceneBackground),
      matching: find.byType(CustomPaint),
    );
    await tester.pumpWidget(
      _scene(GlassTokens.paper, aurora: false, still: false),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(paint, findsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tester.pumpWidget(
      _scene(GlassTokens.night, aurora: false, still: false),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(paint, findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('background builds on a phone', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_scene(GlassTokens.paper));
    await tester.pump();
    expect(find.byType(CustomPaint), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('background animates and stops with less motion', (tester) async {
    await tester.pumpWidget(_scene(GlassTokens.paper, still: false));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, isTrue);

    await tester.pumpWidget(_scene(GlassTokens.paper, still: true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a failed login gives the card one short shake', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final auth = FakeAuthBackend(
      accounts: {'seeker@example.test': 'correct-password'},
    );
    await tester.pumpWidget(_login(auth, still: false));
    await tester.pump();
    expect(find.byType(SceneBackground), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SceneBackground),
        matching: find.byType(CustomPaint),
      ),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const Key('login-email')),
      'seeker@example.test',
    );
    await tester.enterText(find.byKey(const Key('login-password')), 'wrong');
    final card = find.byType(GlassCard);
    final start = tester.getCenter(card).dx;
    await tester.ensureVisible(find.byKey(const Key('login-submit')));
    await tester.tap(find.byKey(const Key('login-submit')));
    await tester.pump();
    var maxDx = 0.0;
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final dx = (tester.getCenter(card).dx - start).abs();
      if (dx > maxDx) maxDx = dx;
    }
    expect(find.text('Email or password is incorrect.'), findsOneWidget);
    expect(maxDx, greaterThan(2));
    await tester.pump(const Duration(milliseconds: 600));
    expect((tester.getCenter(card).dx - start).abs(), lessThan(0.01));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('less motion skips the shake and keeps the error text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final auth = FakeAuthBackend(
      accounts: {'seeker@example.test': 'correct-password'},
    );
    await tester.pumpWidget(_login(auth, still: true));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('login-email')),
      'seeker@example.test',
    );
    await tester.enterText(find.byKey(const Key('login-password')), 'wrong');
    final card = find.byType(GlassCard);
    final start = tester.getCenter(card).dx;
    await tester.ensureVisible(find.byKey(const Key('login-submit')));
    await tester.tap(find.byKey(const Key('login-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Email or password is incorrect.'), findsOneWidget);
    expect((tester.getCenter(card).dx - start).abs(), lessThan(0.01));
    await tester.pumpWidget(const SizedBox());
  });
}
