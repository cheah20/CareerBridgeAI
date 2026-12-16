import 'package:careerbridge_ai/features/admin/brain_access.dart';
import 'package:careerbridge_ai/features/admin/brain_page.dart';
import 'package:careerbridge_ai/features/auth/session.dart';
import 'package:careerbridge_ai/features/shell/nav_items.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class SignedIn extends SessionNotifier {
  SignedIn(this.role, {this.superAdmin = true, this.preview = false});
  final UserRole role;
  final bool superAdmin;
  final bool preview;

  @override
  Session build() => Session(
    status: SessionStatus.signedIn,
    role: role,
    superAdmin: superAdmin,
    isPreview: preview,
  );
}

Future<void> show(WidgetTester tester, SignedIn session) => tester.pumpWidget(
  ProviderScope(
    overrides: [sessionProvider.overrideWith(() => session)],
    child: const MaterialApp(home: Scaffold(body: BrainPage())),
  ),
);

void main() {
  test('the brain lives on the backend as its own site', () {
    for (final base in [
      'https://api.example.test',
      'https://api.example.test/',
    ]) {
      expect(brainSite(base).toString(), 'https://api.example.test/brain');
    }
  });

  testWidgets('super admins get a button to open the brain site', (
    tester,
  ) async {
    await show(tester, SignedIn(UserRole.admin));
    expect(find.text('Open System brain'), findsOneWidget);
  });

  testWidgets('recruiters do not see the page', (tester) async {
    await show(tester, SignedIn(UserRole.recruiter));
    expect(find.text('You do not have access to this page.'), findsOneWidget);
  });

  testWidgets('regular admins do not see the page', (tester) async {
    await show(tester, SignedIn(UserRole.admin, superAdmin: false));
    expect(find.text('Open System brain'), findsNothing);
  });

  testWidgets('preview users land on the page and cannot open the site', (
    tester,
  ) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => TextButton(
            onPressed: () => goNav(context, brainPath),
            child: const Text('nav'),
          ),
        ),
        GoRoute(
          path: brainPath,
          builder: (_, _) => const Scaffold(body: BrainPage()),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith(
            () => SignedIn(UserRole.admin, preview: true),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.tap(find.text('nav'));
    await tester.pumpAndSettle();
    final open = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Open System brain'),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      ),
    );
    expect(open.onPressed, isNull);
  });
}
