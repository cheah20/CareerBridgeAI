import 'package:careerbridge_ai/app/router.dart';
import 'package:careerbridge_ai/features/auth/session.dart';
import 'package:flutter_test/flutter_test.dart';

import 'auth_flow_test.dart'
    show accounts, desktop, logIn, recruiterEmail, roles, seekerEmail;
import 'fakes.dart';
import 'helpers.dart';

void main() {
  testWidgets('after login the home page checks its own area on the server', (
    tester,
  ) async {
    final home = FakeHomeApi();
    final container = await pumpApp(
      tester,
      desktop,
      auth: accounts(),
      profiles: roles,
      home: home,
    );
    container.read(routerProvider).go('/login');
    await tester.pumpAndSettle();

    await logIn(tester, recruiterEmail, 'correct-password');

    expect(find.text('Server connected'), findsOneWidget);
    expect(home.calls, [UserRole.recruiter]);
  });

  testWidgets(
    'a recruiter can retry the home server check without selecting a company',
    (tester) async {
      final home = FakeHomeApi(
        failWith: 'Cannot reach the CareerBridge server.',
      );
      final container = await pumpApp(
        tester,
        desktop,
        auth: accounts(),
        profiles: roles,
        home: home,
      );
      container.read(routerProvider).go('/login');
      await tester.pumpAndSettle();

      await logIn(tester, recruiterEmail, 'correct-password');

      expect(find.text('Hiring at a glance'), findsOneWidget);
      expect(find.text('Server connected'), findsNothing);
      expect(find.text('Server offline, retry'), findsOneWidget);
      expect(find.text('Open company'), findsNothing);
      await tester.tap(find.text('Server offline, retry'));
      await tester.pumpAndSettle();
      expect(home.calls, [UserRole.recruiter, UserRole.recruiter]);
    },
  );

  testWidgets(
    'the seeker home keeps its content without a server status chip',
    (tester) async {
      final container = await pumpApp(
        tester,
        desktop,
        auth: accounts(),
        profiles: roles,
        home: FakeHomeApi(failWith: 'Cannot reach the CareerBridge server.'),
      );
      container.read(routerProvider).go('/login');
      await tester.pumpAndSettle();

      await logIn(tester, seekerEmail, 'correct-password');

      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('Server offline, retry'), findsNothing);
      expect(find.text('Server connected'), findsNothing);
    },
  );
}
