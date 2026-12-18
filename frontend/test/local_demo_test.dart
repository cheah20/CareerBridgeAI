import 'dart:math';

import 'package:careerbridge_ai/app/config.dart';
import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/auth/local_demo.dart';
import 'package:careerbridge_ai/features/auth/login_page.dart';
import 'package:careerbridge_ai/features/auth/auth_backend.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class RefuseAutomaticLogin implements AuthBackend {
  int attempts = 0;

  @override
  String? get currentAccessToken => null;

  @override
  Stream<String?> get tokenChanges => const Stream.empty();

  @override
  Future<void> signIn({required String email, required String password}) async {
    attempts++;
    throw StateError('Login requires a separate explicit click.');
  }

  @override
  Future<bool> signUp({
    required String email,
    required String password,
    required String fullName,
    required String role,
  }) async {
    throw StateError('Unexpected signup.');
  }

  @override
  Future<void> signOut() async {}

  @override
  Future<void> sendPasswordReset(String email) async {}

  @override
  Future<void> updatePassword(String password) async {}

  @override
  Future<void> resetWithCode(
    String email,
    String code,
    String password,
  ) async {}

  @override
  Future<void> verifySignupCode(String email, String code) async {}

  @override
  Future<void> resendSignupCode(String email) async {}

  @override
  Future<void> signInWithGoogle() async {}

  @override
  bool get googleLinked => false;

  @override
  Future<void> linkGoogle() async {}
}

void main() {
  testWidgets('account buttons fill the ordinary form without submitting', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final random = Random.secure();
    final accounts = [
      for (final role in ['seeker', 'recruiter', 'admin'])
        DemoAccount(
          role,
          '$role@example.test',
          List.generate(24, (_) => random.nextInt(10)).join(),
        ),
    ];
    final auth = RefuseAutomaticLogin();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          demoAccountsProvider.overrideWithValue(accounts),
          authBackendProvider.overrideWithValue(auth),
        ],
        child: MaterialApp(
          theme: buildAppTheme(GlassTokens.paper),
          home: const LoginPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final account in accounts) {
      final button = find.byKey(Key('demo-${account.role}'));
      expect(tester.widget(button), isA<OutlinedButton>());
      expect(find.textContaining(account.password), findsNothing);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('login-email')))
            .controller!
            .text,
        account.email,
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('login-password')))
            .controller!
            .text,
        account.password,
      );
      expect(auth.attempts, 0);
    }
    expect(find.byKey(const Key('login-submit')), findsOneWidget);
  });

  test('demo configuration refuses every remote or altered address', () {
    const auth = 'http://127.0.0.1:54321';
    const api = 'http://127.0.0.1:8000';
    AppConfig.validateDemo(enabled: true, authUrl: auth, backendUrl: api);
    for (final bad in [
      'https://example.test',
      'http://localhost:54321',
      '$auth/',
      '$auth?next=remote',
      '$auth/#fragment',
      'http://user@127.0.0.1:54321',
      api,
    ]) {
      expect(
        () => AppConfig.validateDemo(
          enabled: true,
          authUrl: bad,
          backendUrl: api,
        ),
        throwsStateError,
      );
    }
    for (final bad in [
      'https://example.test',
      'http://localhost:8000',
      '$api/',
      '$api?next=remote',
      '$api/#fragment',
      'http://user@127.0.0.1:8000',
      auth,
    ]) {
      expect(
        () => AppConfig.validateDemo(
          enabled: true,
          authUrl: auth,
          backendUrl: bad,
        ),
        throwsStateError,
      );
    }
    AppConfig.validateDemo(enabled: false, authUrl: '', backendUrl: '');
    expect(parseDemoAccounts(false, 'invalid'), isEmpty);
  });

  testWidgets('demo banner stays hidden without demo accounts', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [demoAccountsProvider.overrideWithValue(const [])],
        child: MaterialApp(
          theme: buildAppTheme(GlassTokens.paper),
          home: Scaffold(
            body: LocalDemoBanner(
              onSelect: (_) => fail('Unexpected selection'),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Local demo'), findsNothing);
    expect(find.byType(TextButton), findsNothing);
  });

  testWidgets('three fictional shortcuts select details without signing in', (
    tester,
  ) async {
    final random = Random.secure();
    final accounts = [
      for (final role in ['seeker', 'recruiter', 'admin'])
        DemoAccount(
          role,
          '$role@example.test',
          List.generate(24, (_) => random.nextInt(10)).join(),
        ),
    ];
    DemoAccount? selected;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [demoAccountsProvider.overrideWithValue(accounts)],
        child: MaterialApp(
          theme: buildAppTheme(GlassTokens.paper),
          home: Scaffold(
            body: LocalDemoBanner(onSelect: (account) => selected = account),
          ),
        ),
      ),
    );
    expect(find.text('Local demo'), findsOneWidget);
    expect(
      find.text('Choose a fictional account, then use Log in.'),
      findsOneWidget,
    );
    expect(selected, isNull);
    for (final account in accounts) {
      await tester.tap(find.byKey(Key('demo-${account.role}')));
      await tester.pump();
      expect(selected, same(account));
      // The button fills the password, and the page never prints it.
      expect(find.textContaining(account.password), findsNothing);
    }
  });
}
