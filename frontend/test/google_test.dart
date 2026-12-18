import 'package:careerbridge_ai/app/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';
import 'helpers.dart';

const desktop = Size(1280, 900);

void main() {
  testWidgets('login offers Google', (tester) async {
    final auth = FakeAuthBackend();
    final container = await pumpApp(tester, desktop, auth: auth);
    container.read(routerProvider).go('/login');
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('login-google')));
    await tester.tap(find.byKey(const Key('login-google')));
    await tester.pumpAndSettle();

    expect(auth.googleSignIns, 1);
  });

  testWidgets('settings can link a Google account', (tester) async {
    final auth = FakeAuthBackend(accounts: {'a@example.test': 'password-1'});
    final container = await pumpApp(
      tester,
      desktop,
      auth: auth,
      profiles: FakeProfileApi({'a@example.test': 'job_seeker'}),
    );
    container.read(routerProvider).go('/login');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('login-email')),
      'a@example.test',
    );
    await tester.enterText(
      find.byKey(const Key('login-password')),
      'password-1',
    );
    await tester.tap(find.byKey(const Key('login-submit')));
    await tester.pumpAndSettle();
    container.read(routerProvider).go('/seeker/settings');
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('link-google')));
    await tester.tap(find.byKey(const Key('link-google')));
    await tester.pumpAndSettle();
    expect(auth.google, isTrue);
  });
}
