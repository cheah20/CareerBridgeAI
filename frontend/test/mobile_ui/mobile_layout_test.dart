import 'package:careerbridge_ai/app/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

// Parked mobile fallback in lib/mobile_ui; keep it from breaking.
void main() {
  testWidgets('phone shows the bottom bar, and pages fit without overflow', (
    tester,
  ) async {
    final container = await pumpApp(tester, const Size(390, 844));
    container.read(routerProvider).go('/login');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('preview-seeker')));
    await tester.tap(find.byKey(const Key('preview-seeker')));
    await tester.pumpAndSettle();

    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.byKey(const Key('bottom-nav')), findsOneWidget);

    // Every role's home must lay out cleanly on a phone (overflow fails the test).
    container.read(routerProvider).go('/');
    await tester.pumpAndSettle();
    expect(
      find.text('See which skills stand between your resume and the job.'),
      findsOneWidget,
    );
  });

  testWidgets('bottom bar floats inset from the edges and still navigates', (
    tester,
  ) async {
    final container = await pumpApp(tester, const Size(390, 844));
    container.read(routerProvider).go('/login');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('preview-seeker')));
    await tester.tap(find.byKey(const Key('preview-seeker')));
    await tester.pumpAndSettle();

    final nav = find.byKey(const Key('bottom-nav'));
    // The key sits on the Container, whose rect includes its margin.
    final bar = tester.getRect(
      find.descendant(of: nav, matching: find.byType(Row)).first,
    );
    expect(bar.left, greaterThan(14));
    expect(bar.right, lessThan(376));
    expect(bar.bottom, lessThan(844 - 14));

    final tab = find.descendant(of: nav, matching: find.text('Analysis'));
    expect(tab, findsOneWidget);
    expect(
      find.descendant(of: nav, matching: find.text('Profile')),
      findsOneWidget,
    );
    await tester.tap(tab);
    await tester.pumpAndSettle();
    expect(
      container.read(routerProvider).routeInformationProvider.value.uri.path,
      contains('analy'),
    );
  });
}
