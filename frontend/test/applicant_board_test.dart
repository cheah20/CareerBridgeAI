import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/jobs/applicant_board.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> row(
  Object id,
  String status,
  String name, {
  int? match = 80,
}) => {
  'id': id,
  'status': status,
  'applicant_name': name,
  'match': match,
  'applied_at': '2026-11-09T10:00:00Z',
};

Future<void> pumpBoard(
  WidgetTester tester,
  List<Map> rows, {
  ValueChanged<Map>? onOpen,
  void Function(Map, String)? onMove,
  Size size = const Size(1400, 1200),
  bool calm = true,
  GlassTokens tokens = GlassTokens.paper,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(tokens),
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: calm),
        child: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ApplicantBoard(
              rows: rows,
              onOpen: onOpen ?? (_) {},
              onMove: onMove ?? (_, _) {},
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

bool focusWithin(Key key) {
  final ctx = FocusManager.instance.primaryFocus?.context;
  if (ctx == null) return false;
  var found = false;
  ctx.visitAncestorElements((element) {
    if (element.widget.key == key) {
      found = true;
      return false;
    }
    return true;
  });
  return found;
}

Future<void> focusByTab(WidgetTester tester, Key key) async {
  for (var i = 0; i < 8; i++) {
    if (focusWithin(key)) return;
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
  }
  fail('$key was not reached by Tab');
}

List<Map> moved(List<Map> rows, Map row, String next) => [
  for (final item in rows)
    item['id'] == row['id'] ? {...item, 'status': next} : item,
];

void main() {
  test('moves follow the backend status rules', () {
    expect(allowedMoves('applied'), ['under_review', 'rejected']);
    expect(allowedMoves('under_review'), ['shortlisted', 'rejected']);
    expect(allowedMoves('shortlisted'), ['interview', 'rejected']);
    expect(allowedMoves('interview'), ['offer', 'rejected']);
    expect(allowedMoves('offer'), ['hired', 'rejected']);
    expect(allowedMoves('hired'), isEmpty);
    expect(allowedMoves('rejected'), isEmpty);
    expect(allowedMoves('withdrawn'), isEmpty);
  });

  testWidgets('shows every status column and its cards', (tester) async {
    final rows = [
      row(1, 'applied', 'Aina'),
      row(2, 'under_review', 'Bala'),
      row(3, 'hired', 'Cheng'),
    ];
    await pumpBoard(tester, rows);
    for (final status in boardStages) {
      expect(find.byKey(ValueKey('board-column-$status')), findsOneWidget);
    }
    expect(find.text('Aina'), findsOneWidget);
    expect(find.text('Bala'), findsOneWidget);
    expect(find.text('Cheng'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('board-column-hired')),
        matching: find.text('Cheng'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('card menu only offers allowed moves and opens detail', (
    tester,
  ) async {
    Map? opened;
    final moves = <(Object?, String)>[];
    await pumpBoard(
      tester,
      [row(1, 'applied', 'Aina'), row(2, 'hired', 'Cheng')],
      onOpen: (r) => opened = r,
      onMove: (r, next) => moves.add((r['id'], next)),
    );
    expect(find.byKey(const ValueKey('board-menu-2')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('board-menu-1')));
    await tester.pumpAndSettle();
    final items = tester
        .widgetList<PopupMenuItem<String>>(find.byType(PopupMenuItem<String>))
        .map((item) => item.value)
        .toList();
    expect(items, ['under_review', 'rejected']);
    await tester.tap(
      find.descendant(
        of: find.byType(PopupMenuItem<String>),
        matching: find.text('Under review'),
      ),
    );
    await tester.pumpAndSettle();
    expect(moves, [(1, 'under_review')]);

    await tester.tap(find.text('Aina'));
    await tester.pumpAndSettle();
    expect(opened?['id'], 1);
  });

  testWidgets('long press dragging moves a card to an allowed column', (
    tester,
  ) async {
    final moves = <(Object?, String)>[];
    await pumpBoard(tester, [
      row(1, 'applied', 'Aina'),
    ], onMove: (r, next) => moves.add((r['id'], next)));
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('board-card-1'))),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await gesture.moveTo(
      tester.getCenter(find.byKey(const ValueKey('board-column-under_review'))),
    );
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(moves, [(1, 'under_review')]);
  });

  testWidgets('mouse dragging moves a card without holding', (tester) async {
    final moves = <(Object?, String)>[];
    await pumpBoard(tester, [
      row(1, 'applied', 'Aina'),
    ], onMove: (r, next) => moves.add((r['id'], next)));
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('board-card-1'))),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(
      tester.getCenter(find.byKey(const ValueKey('board-column-under_review'))),
    );
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(moves, [(1, 'under_review')]);
  });

  testWidgets('reduced motion drops directly without a landing wait', (
    tester,
  ) async {
    final moves = <(Object?, String)>[];
    await pumpBoard(tester, [
      row(1, 'applied', 'Aina'),
    ], onMove: (r, next) => moves.add((r['id'], next)));
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('board-card-1'))),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(
      tester.getCenter(find.byKey(const ValueKey('board-column-under_review'))),
    );
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(moves, [(1, 'under_review')]);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('touch drag waits for a hold so the page can scroll', (
    tester,
  ) async {
    final moves = <(Object?, String)>[];
    await pumpBoard(
      tester,
      [row(1, 'applied', 'Aina'), row(2, 'shortlisted', 'Bala')],
      onMove: (r, next) => moves.add((r['id'], next)),
      size: const Size(375, 400),
    );
    final scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    final before = scrollable.position.pixels;
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('board-card-1'))),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(0, -40));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -80));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(moves, isEmpty);
    expect(scrollable.position.pixels, greaterThan(before));
  });

  testWidgets(
    'long press dragging to a column the backend refuses does nothing',
    (tester) async {
      final moves = <(Object?, String)>[];
      await pumpBoard(tester, [
        row(1, 'applied', 'Aina'),
      ], onMove: (r, next) => moves.add((r['id'], next)));
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('board-card-1'))),
      );
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      await gesture.moveTo(
        tester.getCenter(find.byKey(const ValueKey('board-column-offer'))),
      );
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(moves, isEmpty);
    },
  );

  testWidgets('hides the match pill when there is no score', (tester) async {
    await pumpBoard(tester, [
      row(1, 'applied', 'Aina', match: null),
      row(2, 'applied', 'Bala'),
    ]);
    expect(find.text('AI Match not available'), findsNothing);
    expect(find.text('AI Match 80%'), findsOneWidget);
  });

  testWidgets('hired card shows the check and struck title', (tester) async {
    await pumpBoard(tester, [row(1, 'hired', 'Cheng')]);
    final title = tester.widget<Text>(find.text('Cheng'));
    expect(title.style?.decoration, TextDecoration.lineThrough);
    expect(find.byIcon(Icons.check), findsOneWidget);
  });

  testWidgets('keyboard Enter and Space open the card detail', (tester) async {
    var opened = 0;
    await pumpBoard(tester, [row(1, 'hired', 'Aina')], onOpen: (_) => opened++);
    await focusByTab(tester, const ValueKey('board-card-1'));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(opened, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(opened, 2);
  });

  testWidgets('Tab reaches the move menu', (tester) async {
    await pumpBoard(tester, [row(1, 'applied', 'Aina')]);
    await focusByTab(tester, const ValueKey('board-menu-1'));
    expect(focusWithin(const ValueKey('board-menu-1')), isTrue);
  });

  testWidgets('card menu tap target is at least 24 pixels', (tester) async {
    await pumpBoard(tester, [row(1, 'applied', 'Aina')]);
    final size = tester.getSize(find.byKey(const ValueKey('board-menu-1')));
    expect(size.width, greaterThanOrEqualTo(24));
    expect(size.height, greaterThanOrEqualTo(24));
  });

  testWidgets('ArrowRight moves a focused card and keeps focus', (
    tester,
  ) async {
    List<Map> rows = [row(1, 'applied', 'Aina')];
    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(GlassTokens.paper),
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: StatefulBuilder(
                builder: (context, setState) => ApplicantBoard(
                  rows: rows,
                  onOpen: (_) {},
                  onMove: (r, next) =>
                      setState(() => rows = moved(rows, r, next)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await focusByTab(tester, const ValueKey('board-card-1'));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(rows.single['status'], 'applied');
    expect(focusWithin(const ValueKey('board-card-1')), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(rows.single['status'], 'under_review');
    expect(focusWithin(const ValueKey('board-card-1')), isTrue);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('board-column-under_review')),
        matching: find.text('Aina'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('count badge pops only after a finished drop', (tester) async {
    List<Map> rows = [row(1, 'applied', 'Aina')];
    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(GlassTokens.paper),
        home: MediaQuery(
          data: const MediaQueryData(),
          child: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: StatefulBuilder(
                builder: (context, setState) => ApplicantBoard(
                  rows: rows,
                  onOpen: (_) {},
                  onMove: (r, next) =>
                      setState(() => rows = moved(rows, r, next)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    double scaleOf(String status) {
      final transform = tester.widget<Transform>(
        find
            .descendant(
              of: find.byKey(ValueKey('board-column-$status')),
              matching: find.byType(Transform),
            )
            .first,
      );
      return transform.transform.getMaxScaleOnAxis();
    }

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('board-card-1'))),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(
      tester.getCenter(find.byKey(const ValueKey('board-column-under_review'))),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('board-column-under_review')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    expect(scaleOf('applied'), 1);
    expect(scaleOf('under_review'), 1);

    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 290));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    expect(scaleOf('applied'), greaterThan(1));
    expect(scaleOf('under_review'), greaterThan(1));
    expect(scaleOf('shortlisted'), 1);
    await tester.pumpAndSettle();
  });

  testWidgets('focus ring appears for keyboard focus only', (tester) async {
    await pumpBoard(tester, [row(1, 'applied', 'Aina')]);
    BoxDecoration decorationOfCard() {
      final box = tester.widget<AnimatedContainer>(
        find.descendant(
          of: find.byKey(const ValueKey('board-card-1')),
          matching: find.byType(AnimatedContainer),
        ),
      );
      return box.decoration! as BoxDecoration;
    }

    expect(decorationOfCard().boxShadow, hasLength(1));
    await focusByTab(tester, const ValueKey('board-card-1'));
    expect(decorationOfCard().boxShadow, hasLength(3));
    await tester.tap(find.byKey(const ValueKey('board-card-1')));
    await tester.pump();
    expect(decorationOfCard().boxShadow, hasLength(1));
  });

  testWidgets('columns and cards expose accessible labels', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpBoard(tester, [row(1, 'applied', 'Aina')]);
    expect(find.bySemanticsLabel('Applied, 1'), findsOneWidget);
    expect(find.bySemanticsLabel('Aina, Applied'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a finished move announces the new column', (tester) async {
    final semantics = tester.ensureSemantics();
    List<Map> rows = [row(1, 'applied', 'Aina')];
    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(GlassTokens.paper),
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: StatefulBuilder(
                builder: (context, setState) => ApplicantBoard(
                  rows: rows,
                  onOpen: (_) {},
                  onMove: (r, next) =>
                      setState(() => rows = moved(rows, r, next)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await focusByTab(tester, const ValueKey('board-card-1'));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Aina moved to Under review'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('builds in the dark theme', (tester) async {
    await pumpBoard(tester, [
      row(1, 'applied', 'Aina'),
      row(2, 'hired', 'Cheng'),
    ], tokens: GlassTokens.night);
    expect(tester.takeException(), isNull);
    expect(find.text('Aina'), findsOneWidget);
  });

  testWidgets('fits a 375 pixel screen without overflow', (tester) async {
    await pumpBoard(tester, [
      row(1, 'applied', 'Aina Rahman'),
      row(2, 'interview', 'Bala'),
    ], size: const Size(375, 1400));
    expect(tester.takeException(), isNull);
    expect(find.text('Aina Rahman'), findsOneWidget);
  });
}
