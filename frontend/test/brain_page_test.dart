import 'package:careerbridge_ai/features/admin/brain_access.dart';
import 'package:careerbridge_ai/features/admin/brain_page.dart';
import 'package:careerbridge_ai/features/auth/session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class SignedIn extends SessionNotifier {
  SignedIn(this.role, {this.superAdmin = true});
  final UserRole role;
  final bool superAdmin;

  @override
  Session build() => Session(
    status: SessionStatus.signedIn,
    role: role,
    superAdmin: superAdmin,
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
    expect(brainSite.path, '/brain');
  });

  testWidgets('super admins get a button to open the brain site', (
    tester,
  ) async {
    await show(tester, SignedIn(UserRole.admin));
    expect(find.text('Open System brain'), findsOneWidget);
  });

  testWidgets('others do not see the page', (tester) async {
    await show(tester, SignedIn(UserRole.recruiter));
    expect(find.text('You do not have access to this page.'), findsOneWidget);
    await show(tester, SignedIn(UserRole.admin, superAdmin: false));
    expect(find.text('Open System brain'), findsNothing);
  });
}
