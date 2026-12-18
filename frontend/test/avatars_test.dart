import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/core/widgets/avatars.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leak_tracker_flutter_testing/leak_tracker_flutter_testing.dart';

Widget _app(Widget child) => MaterialApp(
  theme: buildAppTheme(GlassTokens.paper),
  home: Scaffold(body: Center(child: child)),
);

final _leaks = LeakTesting.settings.withTrackedAll().withIgnored(
  createdByTestHelpers: true,
);

void main() {
  testWidgets(
    'shows four initials, a +N circle and every name in the tooltip',
    experimentalLeakTesting: _leaks,
    (tester) async {
      const names = [
        'Aina Rahman',
        'Wei',
        'Ravi',
        'Siti',
        'Daniel',
        'Mei',
        'Hafiz',
      ];
      await tester.pumpWidget(_app(const AvatarStack(names: names)));
      expect(find.text('AR'), findsOneWidget);
      expect(find.text('W'), findsOneWidget);
      expect(find.text('R'), findsOneWidget);
      expect(find.text('S'), findsOneWidget);
      expect(find.text('+3'), findsOneWidget);
      expect(find.text('D'), findsNothing);
      expect(find.bySemanticsLabel('7 applicants'), findsOneWidget);
      expect(
        tester.widget<Tooltip>(find.byType(Tooltip)).message,
        names.join(', '),
      );
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'one name is a single circle with a singular label',
    experimentalLeakTesting: _leaks,
    (tester) async {
      await tester.pumpWidget(_app(const AvatarStack(names: ['Aina'])));
      expect(find.text('A'), findsOneWidget);
      expect(find.textContaining('+'), findsNothing);
      expect(find.bySemanticsLabel('1 applicant'), findsOneWidget);
      await tester.pumpAndSettle();
    },
  );

  testWidgets('a name starting with an emoji keeps the whole character', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const AvatarStack(names: ['😀 Lee'])));
    expect(find.text('😀L'), findsOneWidget);
  });

  testWidgets('empty names draw nothing', (tester) async {
    await tester.pumpWidget(_app(const AvatarStack(names: [])));
    expect(find.byType(Tooltip), findsNothing);
    expect(find.textContaining('applicant'), findsNothing);
  });
}
