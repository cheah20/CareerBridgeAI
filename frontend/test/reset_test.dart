import 'package:careerbridge_ai/app/router.dart';
import 'package:careerbridge_ai/features/auth/auth_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';
import 'helpers.dart';

const desktop = Size(1280, 900);

Future<void> sendReset(WidgetTester tester, String email) async {
  await tester.enterText(find.byKey(const Key('forgot-email')), email);
  await tester.tap(find.byKey(const Key('forgot-submit')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('forgot password gives every email the same answer', (
    tester,
  ) async {
    final auth = FakeAuthBackend(accounts: {'real@example.test': 'old-pass'});
    final container = await pumpApp(tester, desktop, auth: auth);
    container.read(routerProvider).go('/login');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('login-forgot')));
    await tester.pumpAndSettle();

    await sendReset(tester, ' nobody@example.test ');
    final unknown = tester
        .widgetList<Text>(find.textContaining('on their way'))
        .single
        .data;
    await sendReset(tester, 'real@example.test');
    final known = tester
        .widgetList<Text>(find.textContaining('on their way'))
        .single
        .data;

    expect(auth.resets, ['nobody@example.test', 'real@example.test']);
    expect(known, unknown);
  });

  testWidgets('the code from the email sets a new password', (tester) async {
    final auth = FakeAuthBackend();
    final container = await pumpApp(tester, desktop, auth: auth);
    container.read(routerProvider).go('/forgot-password');
    await tester.pumpAndSettle();
    await sendReset(tester, 'a@example.test');

    await tester.enterText(find.byKey(const Key('forgot-code')), '999999');
    await tester.enterText(
      find.byKey(const Key('forgot-password')),
      'new-password',
    );
    await tester.ensureVisible(find.byKey(const Key('forgot-reset')));
    await tester.tap(find.byKey(const Key('forgot-reset')));
    await tester.pumpAndSettle();
    expect(find.textContaining('wrong or has expired'), findsOneWidget);
    expect(auth.newPassword, isNull);

    await tester.enterText(find.byKey(const Key('forgot-code')), '123456');
    await tester.tap(find.byKey(const Key('forgot-reset')));
    await tester.pumpAndSettle();
    expect(auth.newPassword, 'new-password');
    expect(find.text('Password changed'), findsOneWidget);
  });

  testWidgets('reset page refuses a login that did not come from a reset', (
    tester,
  ) async {
    final auth = FakeAuthBackend();
    final container = await pumpApp(tester, desktop, auth: auth);
    container.read(routerProvider).go('/reset-password');
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('reset-password')),
      'new-password',
    );
    await tester.enterText(
      find.byKey(const Key('reset-confirm')),
      'new-password',
    );
    await tester.tap(find.byKey(const Key('reset-submit')));
    await tester.pumpAndSettle();
    expect(find.textContaining('has expired'), findsOneWidget);
    expect(auth.newPassword, isNull);
  });

  testWidgets('reset page checks both fields before saving', (tester) async {
    final auth = FakeAuthBackend()..recovering = true;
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
    // Each of these multibyte characters takes 3 bytes.
    expect(validateNewPassword('密' * 25), 'Use at most 72 bytes.');
  });
}
