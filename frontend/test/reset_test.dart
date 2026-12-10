import 'package:careerbridge_ai/app/router.dart';
import 'package:careerbridge_ai/features/auth/auth_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';
import 'helpers.dart';

const desktop = Size(1280, 900);

void main() {
  testWidgets('forgot password sends a link and gives the same answer', (
    tester,
  ) async {
    final auth = FakeAuthBackend();
    final container = await pumpApp(tester, desktop, auth: auth);
    container.read(routerProvider).go('/login');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('login-forgot')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('forgot-email')),
      ' nobody@example.test ',
    );
    await tester.tap(find.byKey(const Key('forgot-submit')));
    await tester.pumpAndSettle();

    expect(auth.resets, ['nobody@example.test']);
    expect(find.textContaining('a reset link is on its way'), findsOneWidget);
  });

  testWidgets('reset page checks both fields before saving', (tester) async {
    final auth = FakeAuthBackend();
    final container = await pumpApp(tester, desktop, auth: auth);
    container.read(routerProvider).go('/reset-password');
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('reset-password')), 'short');
    await tester.tap(find.byKey(const Key('reset-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Use at least 8 characters.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('reset-password')),
      'new-password',
    );
    await tester.enterText(find.byKey(const Key('reset-confirm')), 'other');
    await tester.tap(find.byKey(const Key('reset-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Passwords do not match.'), findsOneWidget);
    expect(auth.newPassword, isNull);

    await tester.enterText(
      find.byKey(const Key('reset-confirm')),
      'new-password',
    );
    await tester.tap(find.byKey(const Key('reset-submit')));
    await tester.pumpAndSettle();
    expect(auth.newPassword, 'new-password');
    expect(find.text('Password changed'), findsOneWidget);
  });

  test('new passwords stay between 8 characters and 72 bytes', () {
    expect(validateNewPassword('short'), 'Use at least 8 characters.');
    expect(validateNewPassword('a' * 72), isNull);
    expect(validateNewPassword('a' * 73), 'Use at most 72 bytes.');
    // each of these takes 3 bytes
    expect(validateNewPassword('密' * 25), 'Use at most 72 bytes.');
  });
}
