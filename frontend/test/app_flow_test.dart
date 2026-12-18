import 'package:careerbridge_ai/app/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  for (final path in ['/', '/jobs', '/login', '/signup']) {
    testWidgets('public route $path fits at 1280 pixels', (tester) async {
      final container = await pumpApp(tester, const Size(1280, 860));
      container.read(routerProvider).go(path);
      await tester.pumpAndSettle();
      expect(
        container.read(routerProvider).routeInformationProvider.value.uri.path,
        path,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('interviews navigation opens its connected workspace', (
    tester,
  ) async {
    final container = await pumpApp(tester, const Size(1280, 860));
    container.read(routerProvider).go('/login');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('preview-recruiter')));
    await tester.tap(find.byKey(const Key('preview-recruiter')));
    await tester.pumpAndSettle();
    container.read(routerProvider).go('/recruiter/interviews');
    await tester.pumpAndSettle();
    expect(
      find.text('Sign in to review and schedule interviews.'),
      findsOneWidget,
    );
    expect(find.text('Coming soon'), findsNothing);
  });

  testWidgets(
    'guest opening a role page lands on login, then the preview opens that page',
    (tester) async {
      final container = await pumpApp(tester, const Size(1280, 860));

      container.read(routerProvider).go('/seeker/applications');
      await tester.pumpAndSettle();
      expect(find.text('Log in to CareerBridge'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('preview-seeker')));
      await tester.tap(find.byKey(const Key('preview-seeker')));
      await tester.pumpAndSettle();
      expect(find.text('You have no applications yet.'), findsOneWidget);
      expect(find.text('Applications'), findsWidgets);
    },
  );

  testWidgets('desktop shows the sidebar, not the bottom bar', (tester) async {
    final container = await pumpApp(tester, const Size(1280, 860));
    container.read(routerProvider).go('/login');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('preview-recruiter')));
    await tester.tap(find.byKey(const Key('preview-recruiter')));
    await tester.pumpAndSettle();

    expect(find.text('Hiring at a glance'), findsOneWidget);
    // The company profile link sits in the sidebar.
    expect(find.text('Company profile'), findsOneWidget);
    expect(find.byKey(const Key('bottom-nav')), findsNothing);
  });

  testWidgets('sidebar brand fits its row at normal and enlarged text sizes', (
    tester,
  ) async {
    final container = await pumpApp(tester, const Size(1280, 860));
    container.read(routerProvider).go('/login');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('preview-recruiter')));
    await tester.tap(find.byKey(const Key('preview-recruiter')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final brand = find.text('CareerBridge');
    final row = find.ancestor(of: brand, matching: find.byType(Row)).first;
    final brandRow = tester.widget<Row>(row);
    final width = tester.getSize(row).width;
    final theme = Theme.of(tester.element(brand));

    for (final scale in [1.0, 2.0]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(width: width, child: brandRow),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final rowBounds = tester.getRect(find.byWidget(brandRow));
      final brandBox = tester.renderObject<RenderBox>(
        find.text('CareerBridge'),
      );
      final brandBounds = Rect.fromPoints(
        brandBox.localToGlobal(Offset.zero),
        brandBox.localToGlobal(brandBox.size.bottomRight(Offset.zero)),
      );
      expect(brandBounds.left, greaterThanOrEqualTo(rowBounds.left));
      expect(brandBounds.right, lessThanOrEqualTo(rowBounds.right + 0.01));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('theme toggle switches between the light page and dark glass', (
    tester,
  ) async {
    final container = await pumpApp(tester, const Size(1280, 860));
    container.read(routerProvider).go('/login');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('preview-admin')));
    await tester.tap(find.byKey(const Key('preview-admin')));
    await tester.pumpAndSettle();

    expect(
      Theme.of(tester.element(find.text('Everything running smoothly')))
          .brightness,
      Brightness.light,
    );
    await tester.tap(find.byTooltip('Theme'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('Everything running smoothly')))
          .brightness,
      Brightness.dark,
    );
  });
}
