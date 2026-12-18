import 'package:careerbridge_ai/app/router.dart';
import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/core/widgets/page_parts.dart';
import 'package:careerbridge_ai/core/widgets/record_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Future<void> show(WidgetTester tester, Size size, Widget child) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(GlassTokens.paper),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
}

void main() {
  const phone = Size(390, 844);
  const desktop = Size(1366, 900);
  final table = ReviewDataTable(
    headings: const ['Applicant', 'Applied', 'Stage'],
    rows: const [
      [Text('Tan Wei Ling'), Text('2 Dec 2026'), Text('Interview')],
    ],
    total: 1,
  );

  testWidgets('page title sits above its buttons on a phone', (tester) async {
    final header = PageHeader(
      title: 'Review list',
      trailing: FilledButton(onPressed: () {}, child: const Text('Refresh')),
    );
    await show(tester, phone, header);
    final title = tester.getRect(find.text('Review list'));
    expect(
      tester.getTopLeft(find.text('Refresh')).dy,
      greaterThan(title.bottom),
    );
    expect(title.height, lessThan(60));

    await show(tester, desktop, header);
    expect(
      tester.getCenter(find.text('Refresh')).dy,
      closeTo(tester.getCenter(find.text('Review list')).dy, 20),
    );
  });

  testWidgets('a table becomes one block per row on a phone', (tester) async {
    await show(tester, phone, table);
    expect(find.byType(DataTable), findsNothing);
    final name = tester.getRect(find.text('Tan Wei Ling'));
    expect(tester.getTopLeft(find.text('Stage')).dy, greaterThan(name.bottom));
    expect(find.text('Interview'), findsOneWidget);

    await show(tester, desktop, table);
    expect(find.byType(DataTable), findsOneWidget);
  });

  testWidgets('notification time goes under the title on a phone', (
    tester,
  ) async {
    const item = NotificationListItem(
      title: 'Your job was approved',
      body: 'Open your workspace to review the update.',
      time: '12 Dec 2026, 1:47 pm',
      kind: 'JOB',
      unread: true,
    );
    await show(tester, phone, item);
    final title = tester.getRect(find.text('Your job was approved'));
    expect(
      tester.getTopLeft(find.text('12 Dec 2026, 1:47 pm')).dy,
      greaterThan(title.top),
    );
    // The old time column left the title about 120 px.
    expect(title.width, greaterThan(200));
  });

  testWidgets('seeker overview fits a phone with clear tab names', (
    tester,
  ) async {
    final container = await pumpApp(tester, phone);
    container.read(routerProvider).go('/login');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('preview-seeker')));
    await tester.tap(find.byKey(const Key('preview-seeker')));
    await tester.pumpAndSettle();

    final nav = find.byKey(const Key('bottom-nav'));
    expect(
      find.descendant(of: nav, matching: find.text('Profile')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: nav, matching: find.text('Analysis')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: nav, matching: find.text('Resume')),
      findsNothing,
    );
    expect(
      tester.getTopLeft(find.text('Upload a resume')).dy,
      greaterThan(tester.getRect(find.text('Welcome back')).bottom),
    );
  });
}
