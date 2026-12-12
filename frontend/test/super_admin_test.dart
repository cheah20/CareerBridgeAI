import 'package:careerbridge_ai/app/router.dart';
import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/auth/auth_backend.dart';
import 'package:careerbridge_ai/features/auth/first_login_page.dart';
import 'package:careerbridge_ai/features/admin/admin_accounts_page.dart';
import 'package:careerbridge_ai/features/auth/session.dart';
import 'package:careerbridge_ai/features/shell/app_shell.dart';
import 'package:careerbridge_ai/features/shell/nav_items.dart';
import 'package:careerbridge_ai/features/shell/notification_count.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'fakes.dart';

class FixedSession extends SessionNotifier {
  FixedSession(this.session);
  final Session session;

  @override
  Session build() => session;
}

Session adminSession({required bool superAdmin, String state = 'active'}) => Session(
  status: SessionStatus.signedIn,
  role: UserRole.admin,
  email: 'admin@example.test',
  superAdmin: superAdmin,
  adminState: state,
  fullName: 'New Admin',
  notificationEmail: 'notices@example.test',
);

Future<void> pumpShell(WidgetTester tester, {required bool superAdmin}) async {
  tester.view.physicalSize = const Size(1280, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  final router = GoRouter(
    initialLocation: '/admin',
    routes: [
      GoRoute(
        path: '/admin',
        builder: (context, state) =>
            const AppShell(child: SizedBox.shrink()),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sessionProvider.overrideWith(
          () => FixedSession(adminSession(superAdmin: superAdmin)),
        ),
        unreadNotificationCountProvider.overrideWith((ref) => null),
      ],
      child: MaterialApp.router(
        theme: buildAppTheme(GlassTokens.paper),
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('role parsing tolerates the new value and unknown ones', () {
    expect(UserRole.fromApi('super_admin'), UserRole.admin);
    expect(UserRole.fromApi('admin'), UserRole.admin);
    expect(UserRole.fromApi('recruiter'), UserRole.recruiter);
    expect(UserRole.fromApi('moderator'), UserRole.jobSeeker);
    expect(isSuperAdmin(adminSession(superAdmin: true)), isTrue);
    expect(isSuperAdmin(adminSession(superAdmin: false)), isFalse);
  });

  test('only a super admin reaches the super-admin paths', () {
    final admin = adminSession(superAdmin: false);
    final superAdmin = adminSession(superAdmin: true);
    for (final path in [
      '/admin/models',
      '/admin/trace',
      '/admin/agent-traces',
      '/admin/standing-rules',
      '/admin/monitoring',
      '/admin/audit',
      '/admin/admin-accounts',
      '/admin/deletion-requests',
    ]) {
      expect(redirectFor(admin, Uri.parse(path)), '/admin', reason: path);
      expect(redirectFor(superAdmin, Uri.parse(path)), isNull, reason: path);
    }
  });

  test('a pending admin is held on the first-login page', () {
    final pending = adminSession(superAdmin: false, state: 'pending');
    expect(redirectFor(pending, Uri.parse('/admin/users')), '/admin/first-login');
    expect(redirectFor(pending, Uri.parse('/admin/first-login')), isNull);
    expect(
      redirectFor(adminSession(superAdmin: false), Uri.parse('/admin/first-login')),
      '/admin',
    );
  });

  testWidgets('regular admin nav hides models, rules, traces and alerts', (
    tester,
  ) async {
    await pumpShell(tester, superAdmin: false);
    for (final label in [
      'Bug reports',
      'Company verification',
      'Review list',
      'Users & roles',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    for (final label in [
      'Models & datasets',
      'Standing rules',
      'Agent trace',
      'Alerts & API usage',
      'Admin accounts',
    ]) {
      expect(find.text(label), findsNothing, reason: label);
    }
  });

  testWidgets('super admin nav shows the extra admin pages', (tester) async {
    await pumpShell(tester, superAdmin: true);
    for (final label in [
      'Models & datasets',
      'Standing rules',
      'Agent trace',
      'Alerts & API usage',
      'Users & roles',
      'Admin accounts',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
  });

  test('nav filtering marks the super-only entries', () {
    final regular = navItemsFor(UserRole.admin);
    final superAdmin = navItemsFor(UserRole.admin, superAdmin: true);
    expect(regular.where((item) => item.superOnly), isEmpty);
    expect(
      superAdmin.where((item) => item.superOnly).map((item) => item.path),
      containsAll([
        '/admin/models',
        '/admin/trace',
        '/admin/standing-rules',
        '/admin/monitoring',
        '/admin/admin-accounts',
      ]),
    );
  });

  testWidgets('first-login page prefills and saves the new admin', (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final auth = FakeAuthBackend(savedToken: 'token:admin@example.test');
    final profiles = FakeProfileApi(
      {'admin@example.test': 'admin'},
      adminStates: {'admin@example.test': 'pending'},
      fullNames: {'admin@example.test': 'New Admin'},
    );
    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWith(
          () => FixedSession(adminSession(superAdmin: false, state: 'pending')),
        ),
        authBackendProvider.overrideWithValue(auth),
        profileApiProvider.overrideWithValue(profiles),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildAppTheme(GlassTokens.paper),
          home: const FirstLoginPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('New Admin'), findsOneWidget);
    expect(find.text('notices@example.test'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('first-login-password')),
      'NewPassword1',
    );
    await tester.enterText(
      find.byKey(const Key('first-login-confirm')),
      'NewPassword1',
    );
    await tester.tap(find.byKey(const Key('first-login-submit')));
    await tester.pumpAndSettle();

    expect(profiles.onboarding.single, {
      'token': 'token:admin@example.test',
      'full_name': 'New Admin',
      'notification_email': 'notices@example.test',
      'new_password': 'NewPassword1',
    });
    expect(container.read(sessionProvider).adminState, 'active');
  });

  testWidgets('creating an admin shows the temporary password once', (tester) async {
    tester.view.physicalSize = const Size(1100, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final created = <List<String>>[];
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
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
      MaterialApp(
        theme: buildAppTheme(GlassTokens.paper),
        home: Scaffold(
          body: SingleChildScrollView(
            child: AdminAccountsPage(
              rows: const [],
              onCreate: (email, name) async {
                created.add([email, name]);
                return {'id': 'new-admin', 'temporary_password': 'TempPass123'};
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('add-admin')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('admin-email')),
      'new.admin@example.test',
    );
    await tester.enterText(find.byKey(const Key('admin-name')), 'New Admin');
    await tester.tap(find.byKey(const Key('admin-create')));
    await tester.pumpAndSettle();

    expect(created.single, ['new.admin@example.test', 'New Admin']);
    expect(find.text('TempPass123'), findsOneWidget);
    expect(find.textContaining('shown only once'), findsOneWidget);

    await tester.tap(find.byKey(const Key('admin-copy-password')));
    await tester.pumpAndSettle();
    expect(copied.single, 'TempPass123');

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('TempPass123'), findsNothing);
  });

  testWidgets('first-login page refuses a mismatched password', (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final auth = FakeAuthBackend(savedToken: 'token:admin@example.test');
    final profiles = FakeProfileApi({'admin@example.test': 'admin'});
    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWith(
          () => FixedSession(adminSession(superAdmin: false, state: 'pending')),
        ),
        authBackendProvider.overrideWithValue(auth),
        profileApiProvider.overrideWithValue(profiles),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildAppTheme(GlassTokens.paper),
          home: const FirstLoginPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('first-login-password')),
      'NewPassword1',
    );
    await tester.enterText(
      find.byKey(const Key('first-login-confirm')),
      'Different123',
    );
    await tester.tap(find.byKey(const Key('first-login-submit')));
    await tester.pumpAndSettle();

    expect(find.text('Passwords do not match.'), findsOneWidget);
    expect(profiles.onboarding, isEmpty);
  });
}
