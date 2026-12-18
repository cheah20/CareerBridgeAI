import 'package:careerbridge_ai/app/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';
import 'ui_parts_test.dart' show contrast;

void main() {
  testWidgets(
    'resume controls are aligned and bounded in their required order',
    (tester) async {
      final container = await pumpApp(tester, const Size(1280, 1000));
      container.read(routerProvider).go('/');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('testing-mode')));
      await tester.pumpAndSettle();
      final controls = [
        find.byKey(const Key('pick-resume')),
        find.byKey(const Key('field')),
        find.byKey(const Key('role-null')),
        find.byKey(const Key('level')),
        find.byKey(const Key('analyse')),
      ];
      for (final control in controls) {
        expect(tester.getSize(control).width, lessThanOrEqualTo(400));
        expect(
          tester.getTopLeft(control).dx,
          tester.getTopLeft(controls.first).dx,
        );
      }
      for (var index = 1; index < controls.length; index++) {
        expect(
          tester.getTopLeft(controls[index]).dy,
          greaterThan(tester.getTopLeft(controls[index - 1]).dy),
        );
      }
    },
  );

  testWidgets(
    'account menu shows selected preview role and dismisses by keyboard',
    (tester) async {
      final container = await pumpApp(tester, const Size(1440, 1000));
      container.read(routerProvider).go('/login');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('preview-recruiter')));
      await tester.tap(find.byKey(const Key('preview-recruiter')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Account'));
      await tester.pumpAndSettle();
      final selected = tester.widget<CheckedPopupMenuItem<String>>(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'Preview Recruiter'),
      );
      expect(selected.checked, isTrue);
      final other = tester.widget<CheckedPopupMenuItem<String>>(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'Preview Admin'),
      );
      expect(other.checked, isFalse);
      final text = tester.widget<RichText>(
        find
            .descendant(
              of: find.widgetWithText(
                CheckedPopupMenuItem<String>,
                'Preview Admin',
              ),
              matching: find.byType(RichText),
            )
            .last,
      );
      final theme = Theme.of(tester.element(find.text('Preview Admin')));
      expect(
        contrast(text.text.style!.color!, theme.popupMenuTheme.color!),
        greaterThanOrEqualTo(4.5),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, isNotNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Preview Admin'), findsNothing);
    },
  );
  testWidgets('admin role tooltip uses readable resolved text and surface', (
    tester,
  ) async {
    final container = await pumpApp(tester, const Size(1440, 1200));
    container.read(routerProvider).go('/login');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('preview-admin')));
    await tester.tap(find.byKey(const Key('preview-admin')));
    await tester.pumpAndSettle();
    container.read(routerProvider).go('/admin/users');
    await tester.pumpAndSettle();
    final tooltip = find
        .byWidgetPredicate(
          (widget) => widget is Tooltip && widget.message == 'Change role',
        )
        .first;
    await tester.ensureVisible(tooltip);
    expect(tester.state<TooltipState>(tooltip).ensureTooltipVisible(), isTrue);
    await tester.pumpAndSettle();
    final context = tester.element(tooltip);
    final theme = Theme.of(context).tooltipTheme;
    final surface = (theme.decoration! as ShapeDecoration).color!;
    expect(
      contrast(theme.textStyle!.color!, surface),
      greaterThanOrEqualTo(4.5),
    );
    expect(find.text('Change role'), findsWidgets);
  });
}
