import 'dart:convert';

import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/core/widgets/file_drop.dart';
import 'package:careerbridge_ai/core/widgets/first_run.dart';
import 'package:careerbridge_ai/core/widgets/glass.dart';
import 'package:careerbridge_ai/core/widgets/no_results.dart';
import 'package:careerbridge_ai/core/widgets/undo.dart';
import 'package:careerbridge_ai/features/jobs/applications_page.dart';
import 'package:careerbridge_ai/features/jobs/job_browse_page.dart';
import 'package:careerbridge_ai/features/recruiter/job_posts_page.dart';
import 'package:careerbridge_ai/features/recruiter/recruiter_parts.dart';
import 'package:careerbridge_ai/features/recruiter/recruiter_sample.dart';
import 'package:careerbridge_ai/features/seeker/seeker_api.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Future<void> show(
  WidgetTester tester,
  Widget child, {
  bool still = true,
  GlassTokens tokens = GlassTokens.paper,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(tokens),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: still),
        child: child!,
      ),
      home: Scaffold(body: Center(child: child)),
    ),
  );
  await tester.pump();
}

// What the OS sends when the user turns on reduced motion.
void osStill(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

List<String> announcements(WidgetTester tester) {
  final said = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockDecodedMessageHandler<dynamic>(
    SystemChannels.accessibility,
    (msg) async {
      final m = msg as Map;
      if (m['type'] == 'announce') said.add('${m['data']['message']}');
    },
  );
  addTearDown(
    () => messenger.setMockDecodedMessageHandler<dynamic>(
      SystemChannels.accessibility,
      null,
    ),
  );
  return said;
}

Color? colorOf(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style?.color;

FocusNode focusOf(WidgetTester tester, Finder finder) =>
    Focus.of(tester.element(finder));

Future<void> page(
  WidgetTester tester,
  Widget child,
  http.Response Function(http.Request) respond, {
  GlassTokens tokens = GlassTokens.paper,
}) async {
  tester.view.physicalSize = const Size(1366, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  osStill(tester);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        seekerApiProvider.overrideWithValue(
          SeekerApi(
            MockClient((request) async => respond(request)),
            () => 'session',
          ),
        ),
      ],
      child: MaterialApp(
        theme: buildAppTheme(tokens),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(272, 24, 40, 24),
              child: child,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

http.Response json(Object data, [int status = 200]) =>
    http.Response(jsonEncode(data), status);

void main() {
  group('first run', () {
    for (final tokens in [GlassTokens.paper, GlassTokens.night]) {
      testWidgets('shows one action that goes to the next step '
          '(${tokens.brightness.name})', (tester) async {
        var taps = 0;
        await show(
          tester,
          FirstRun(
            title: 'No saved resumes yet.',
            message: 'Upload a resume to start your profile.',
            label: 'Upload resume',
            onPressed: () => taps++,
          ),
          tokens: tokens,
        );
        expect(find.text('No saved resumes yet.'), findsOneWidget);
        expect(find.byType(InkWell), findsOneWidget);
        expect(find.byType(GlassCard), findsOneWidget);
        await tester.tap(find.text('Upload resume'));
        await tester.pumpAndSettle();
        expect(taps, 1);
      });
    }

    testWidgets('can sit inside a card without its own', (tester) async {
      await show(
        tester,
        FirstRun(
          title: 'a',
          message: 'b',
          label: 'Go',
          onPressed: () {},
          card: false,
        ),
      );
      expect(find.byType(GlassCard), findsNothing);
    });

    testWidgets('illustration moves only without reduced motion', (
      tester,
    ) async {
      await show(
        tester,
        FirstRun(title: 'a', message: 'b', label: 'Go', onPressed: () {}),
        still: false,
      );
      expect(tester.hasRunningAnimations, isTrue);
      await show(
        tester,
        FirstRun(title: 'a', message: 'b', label: 'Go', onPressed: () {}),
      );
      // Each pump makes a new theme object, so let its own fade finish.
      await tester.pump(const Duration(seconds: 1));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('keyboard focus draws the accent outline', (tester) async {
      await show(
        tester,
        FirstRun(title: 'a', message: 'b', label: 'Go', onPressed: () {}),
      );
      Finder ring() => find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            w.decoration is ShapeDecoration &&
            (w.decoration as ShapeDecoration).shape ==
                StadiumBorder(
                  side: BorderSide(color: GlassTokens.paper.accent, width: 2),
                ),
      );
      expect(ring(), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(ring(), findsOneWidget);
    });
  });

  group('no results', () {
    testWidgets('lists each filter with its own remove button', (tester) async {
      final removed = <String>[];
      var reset = 0;
      await show(
        tester,
        NoResults(
          title: 'No open jobs match these filters',
          hint: 'Remove a filter to see more jobs.',
          chips: [
            ('Penang', () async => removed.add('location')),
            ('Internship', () async => removed.add('work_type')),
          ],
          onReset: () async => reset++,
        ),
      );
      expect(find.text('Penang'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Remove Internship filter')),
        isSemantics(isButton: true, hasTapAction: true),
      );
      await tester.tap(find.bySemanticsLabel('Remove Internship filter'));
      await tester.pump();
      expect(removed, ['work_type']);
      await tester.tap(find.text('Reset All'));
      await tester.pump();
      expect(reset, 1);
      expect(
        colorOf(tester, 'Remove a filter to see more jobs.'),
        GlassTokens.paper.textFaint,
      );
      expect(
        tester.getSize(find.widgetWithText(TextButton, 'Reset All')).height,
        32,
      );
    });

    testWidgets('without filters shows no chips or reset', (tester) async {
      await show(
        tester,
        NoResults(
          title: 'Nothing here',
          hint: '',
          chips: const [],
          onReset: () async {},
        ),
      );
      expect(find.text('Reset All'), findsNothing);
    });

    testWidgets('a chip folds before its filter goes', (tester) async {
      final removed = <String>[];
      await show(
        tester,
        NoResults(
          title: 't',
          hint: '',
          chips: [('Penang', () async => removed.add('location'))],
          onReset: () async {},
        ),
        still: false,
      );
      await tester.tap(find.text('Penang'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      expect(removed, isEmpty);
      final clip = tester.widget<Align>(
        find
            .ancestor(
              of: find.text('Penang'),
              matching: find.byWidgetPredicate(
                (w) => w is Align && w.widthFactor != null,
              ),
            )
            .first,
      );
      expect(clip.widthFactor, inExclusiveRange(0, 1));
      await tester.pump(const Duration(milliseconds: 200));
      expect(removed, ['location']);
    });

    testWidgets('keyboard focus moves to the next chip, then the search', (
      tester,
    ) async {
      final field = FocusNode();
      addTearDown(field.dispose);
      var chips = ['Penang', 'Internship'];
      await show(
        tester,
        StatefulBuilder(
          builder: (context, set) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(focusNode: field),
              NoResults(
                title: 't',
                hint: '',
                field: field,
                chips: [
                  for (final c in chips)
                    (c, () async => set(() => chips = [...chips]..remove(c))),
                ],
                onReset: () async {},
              ),
            ],
          ),
        ),
      );
      focusOf(tester, find.text('Penang')).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(chips, ['Internship']);
      expect(focusOf(tester, find.text('Internship')).hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(chips, isEmpty);
      expect(field.hasPrimaryFocus, isTrue);
    });

    for (final tokens in [GlassTokens.paper, GlassTokens.night]) {
      testWidgets('chip text is solid on the ${tokens.brightness.name} chip', (
        tester,
      ) async {
        await show(
          tester,
          NoResults(
            title: 't',
            hint: '',
            chips: [('Penang', () async {})],
            onReset: () async {},
          ),
          tokens: tokens,
        );
        final fg = colorOf(tester, 'Penang')!;
        expect(fg.a, 1);
        expect(
          fg,
          tokens.brightness == Brightness.dark ? tokens.inkText : tokens.card,
        );
      });
    }

    testWidgets('job search follows night colours, keyword chip and reset in '
        'night mode', (tester) async {
      await page(
        tester,
        const JobBrowsePage(public: true),
        (request) => json([]),
        tokens: GlassTokens.night,
      );
      await tester.enterText(find.byType(TextField).first, 'zzz');
      await tester.tap(find.text('Apply Filters'));
      await tester.pumpAndSettle();
      expect(find.text('No open jobs match these filters'), findsOneWidget);
      expect(colorOf(tester, '“zzz”'), GlassTokens.night.inkText);
      expect(
        colorOf(tester, 'No open jobs match these filters'),
        GlassTokens.night.text,
      );

      focusOf(tester, find.text('“zzz”')).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      final input = tester.widget<TextField>(find.byType(TextField).first);
      expect(input.controller!.text, isEmpty);
      expect(input.focusNode!.hasPrimaryFocus, isTrue);

      await tester.enterText(find.byType(TextField).first, 'yyy');
      await tester.tap(find.text('Apply Filters'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Reset All').last);
      await tester.pumpAndSettle();
      expect(input.controller!.text, isEmpty);
    });
  });

  group('undo', () {
    Future<(List<String>, UndoSlot)> start(
      WidgetTester tester, {
      bool still = true,
      GlassTokens tokens = GlassTokens.paper,
    }) async {
      final log = <String>[];
      final slot = UndoSlot();
      await show(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => slot.start(
              context,
              label: 'cv.pdf deleted',
              back: 'cv.pdf restored',
              commit: () async => log.add('commit'),
              undo: () => log.add('undo'),
            ),
            child: const Text('Delete'),
          ),
        ),
        still: still,
        tokens: tokens,
      );
      await tester.tap(find.text('Delete'));
      await tester.pump();
      return (log, slot);
    }

    testWidgets('commits after five seconds and counts down', (tester) async {
      final (log, _) = await start(tester);
      expect(find.text('5'), findsOneWidget);
      expect(
        find.bySemanticsLabel('cv.pdf deleted. You can undo for 5 seconds'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('3'), findsOneWidget);
      expect(log, isEmpty);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(log, ['commit']);
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('OS reduced motion keeps the five second window', (
      tester,
    ) async {
      osStill(tester);
      final (log, _) = await start(tester);
      expect(find.text('Undo'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 4900));
      expect(log, isEmpty);
      expect(find.text('Undo'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(log, ['commit']);
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('undo cancels the call and says it is back', (tester) async {
      final said = announcements(tester);
      final (log, _) = await start(tester);
      await tester.tap(find.text('Undo'));
      await tester.pump(const Duration(seconds: 6));
      expect(log, ['undo']);
      expect(said, ['cv.pdf restored']);
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('hovering the pill pauses the countdown', (tester) async {
      final (log, _) = await start(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.text('Undo')));
      await tester.pump(const Duration(seconds: 8));
      expect(log, isEmpty);
      await mouse.moveTo(Offset.zero);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(log, ['commit']);
    });

    testWidgets('flush sends the call at once', (tester) async {
      final (log, slot) = await start(tester);
      slot.flush();
      await tester.pump();
      expect(log, ['commit']);
      expect(find.text('Undo'), findsNothing);
      slot.flush();
      expect(log, ['commit']);
    });

    testWidgets('a second delete commits the first', (tester) async {
      final (log, _) = await start(tester);
      await tester.tap(find.text('Delete'));
      await tester.pump();
      expect(log, ['commit']);
      expect(find.text('Undo'), findsOneWidget);
    });

    for (final tokens in [GlassTokens.paper, GlassTokens.night]) {
      testWidgets('pill text is solid in ${tokens.brightness.name}', (
        tester,
      ) async {
        await start(tester, tokens: tokens);
        final fg = colorOf(tester, 'Undo')!;
        expect(fg.a, 1);
        expect(
          fg,
          tokens.brightness == Brightness.dark ? tokens.inkText : tokens.card,
        );
      });
    }

    testWidgets('pill fades in fast, then grows on hover', (tester) async {
      await start(tester, still: false);
      double fade() => tester
          .widget<Opacity>(
            find.ancestor(
              of: find.text('Undo'),
              matching: find.byType(Opacity),
            ),
          )
          .opacity;
      expect(fade(), lessThan(1));
      await tester.pump(const Duration(milliseconds: 210));
      expect(fade(), 1);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.text('Undo')));
      await tester.pump();
      expect(
        tester
            .widget<AnimatedScale>(
              find.ancestor(
                of: find.text('Undo'),
                matching: find.byType(AnimatedScale),
              ),
            )
            .scale,
        1.04,
      );
      await mouse.moveTo(Offset.zero);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
    });

    testWidgets('keyboard delete focuses Undo, which pauses and gives focus '
        'back', (tester) async {
      final slot = UndoSlot();
      final log = <String>[];
      var gone = false;
      await show(
        tester,
        StatefulBuilder(
          builder: (context, set) => UndoRow(
            gone: gone,
            child: TextButton(
              onPressed: () {
                set(() => gone = true);
                slot.start(
                  context,
                  label: 'cv.pdf deleted',
                  back: 'cv.pdf restored',
                  commit: () async => log.add('commit'),
                  undo: () => set(() => gone = false),
                );
              },
              child: const Text('Delete'),
            ),
          ),
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final trigger = FocusManager.instance.primaryFocus!;
      expect(focusOf(tester, find.text('Delete')), trigger);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump();
      expect(focusOf(tester, find.text('Undo')).hasPrimaryFocus, isTrue);
      await tester.pump(const Duration(seconds: 8));
      expect(log, isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(log, isEmpty);
      expect(find.text('Delete'), findsOneWidget);
      expect(trigger.hasPrimaryFocus, isTrue);
    });

    testWidgets('a mouse delete leaves focus alone', (tester) async {
      await start(tester);
      expect(focusOf(tester, find.text('Undo')).hasFocus, isFalse);
    });
  });

  group('undo row', () {
    Widget row(bool gone) => Column(
      children: [
        UndoRow(gone: gone, child: const Text('example.pdf')),
        const Text('below'),
      ],
    );

    testWidgets('folds away and comes back', (tester) async {
      await show(tester, row(false));
      final before = tester.getTopLeft(find.text('below')).dy;
      await show(tester, row(true));
      expect(find.text('example.pdf'), findsNothing);
      expect(tester.getTopLeft(find.text('below')).dy, lessThan(before));
      await show(tester, row(false));
      expect(find.text('example.pdf'), findsOneWidget);
    });

    testWidgets('fades before it folds, and fades back in early', (
      tester,
    ) async {
      double fade() => tester
          .widget<Opacity>(
            find.ancestor(
              of: find.text('example.pdf'),
              matching: find.byType(Opacity),
            ),
          )
          .opacity;
      double height() => tester
          .widget<Align>(
            find
                .ancestor(
                  of: find.text('example.pdf'),
                  matching: find.byType(Align),
                )
                .first,
          )
          .heightFactor!;
      await show(tester, row(false), still: false);
      await show(tester, row(true), still: false);
      await tester.pump(const Duration(milliseconds: 230));
      expect(fade(), 0);
      expect(height(), greaterThan(0));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('example.pdf'), findsNothing);
      await show(tester, row(false), still: false);
      await tester.pump(const Duration(milliseconds: 390));
      expect(fade(), 1);
      await tester.pumpAndSettle();
      expect(height(), 1);
    });
  });

  group('file drop', () {
    testWidgets('picks on click and shows the chosen file', (tester) async {
      var picks = 0;
      await show(tester, FileDrop(onPick: () => picks++));
      expect(find.text('Choose a resume'), findsOneWidget);
      expect(find.text('PDF, DOCX, JPG or PNG · up to 10 MB'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Choose a resume file')),
        isSemantics(isButton: true, hasTapAction: true),
      );
      await tester.tap(find.text('Choose a resume'));
      expect(picks, 1);
      await show(
        tester,
        FileDrop(onPick: () => picks++, name: 'resume.pdf', bytes: 250000),
      );
      expect(find.textContaining('resume.pdf'), findsOneWidget);
      expect(find.textContaining('244KB'), findsOneWidget);
    });

    testWidgets('disabled does not pick and offers no tap', (tester) async {
      var picks = 0;
      await show(tester, FileDrop(onPick: () => picks++, enabled: false));
      expect(
        tester.getSemantics(find.bySemanticsLabel('Choose a resume file')),
        isSemantics(isButton: true, hasTapAction: false),
      );
      await tester.tap(find.text('Choose a resume'));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(picks, 0);
    });

    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
      testWidgets('${key.keyLabel} picks from the keyboard', (tester) async {
        var picks = 0;
        await show(tester, FileDrop(onPick: () => picks++));
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(key);
        await tester.pump();
        expect(picks, 1);
      });
    }

    double check(WidgetTester tester) => tester
        .widget<Opacity>(
          find
              .ancestor(
                of: find.byIcon(Icons.check_rounded),
                matching: find.byType(Opacity),
              )
              .first,
        )
        .opacity;

    testWidgets('ring fills by 1950 ms, check pops by 2500, then resets', (
      tester,
    ) async {
      await show(tester, FileDrop(onPick: () {}), still: false);
      await show(
        tester,
        FileDrop(onPick: () {}, name: 'resume.pdf', bytes: 250000),
        still: false,
      );
      await tester.pump(const Duration(milliseconds: 1900));
      expect(check(tester), 0);
      expect(find.bySemanticsLabel('resume.pdf uploaded'), findsNothing);
      await tester.pump(const Duration(milliseconds: 100));
      expect(check(tester), inExclusiveRange(0, 1));
      expect(find.bySemanticsLabel('resume.pdf uploaded'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));
      expect(check(tester), 1);
      await tester.pump(const Duration(milliseconds: 1100));
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byIcon(Icons.check_rounded), findsNothing);
      expect(find.text('Choose a resume'), findsOneWidget);
    });

    testWidgets('reduced motion fills in 300 ms and resets after 900', (
      tester,
    ) async {
      await show(tester, FileDrop(onPick: () {}));
      await show(tester, FileDrop(onPick: () {}, name: 'resume.pdf'));
      await tester.pump(const Duration(milliseconds: 310));
      expect(check(tester), 1);
      expect(find.bySemanticsLabel('resume.pdf uploaded'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 900));
      expect(find.byIcon(Icons.check_rounded), findsNothing);
    });

    testWidgets('a file over 10 MB stalls and says so', (tester) async {
      await show(tester, FileDrop(onPick: () {}));
      await show(
        tester,
        FileDrop(onPick: () {}, name: 'big.pdf', error: 'Over 10 MB'),
      );
      expect(find.textContaining('Over 10 MB'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 310));
      expect(check(tester), 0);
      expect(find.bySemanticsLabel('Over 10 MB'), findsOneWidget);
    });

    testWidgets('check is solid in night', (tester) async {
      await show(tester, FileDrop(onPick: () {}), tokens: GlassTokens.night);
      await show(
        tester,
        FileDrop(onPick: () {}, name: 'resume.pdf'),
        tokens: GlassTokens.night,
      );
      await tester.pump(const Duration(milliseconds: 310));
      expect(
        tester.widget<Icon>(find.byIcon(Icons.check_rounded)).color,
        GlassTokens.night.inkText,
      );
    });
  });

  group('pages', () {
    final application = {
      'id': 'a',
      'job_title': 'Data analyst',
      'company_name': 'Example company',
      'applied_at': '2026-11-18T12:34:00Z',
      'status': 'under_review',
    };

    testWidgets('withdraw that fails shows the error and puts the row back', (
      tester,
    ) async {
      var posts = 0;
      await page(tester, const ApplicationsPage(), (request) {
        if (request.method != 'POST') return json([application]);
        posts++;
        return json({
          'error': {'code': 'server', 'message': 'boom'},
        }, 500);
      });
      final withdraw = find.widgetWithText(OutlinedButton, 'Withdraw');
      await tester.tap(withdraw);
      await tester.pump();
      expect(withdraw, findsNothing);
      // The summary counts only rows still on screen.
      expect(find.text('1'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(posts, 1);
      expect(
        find.text('Applications are unavailable. Please try again.'),
        findsOneWidget,
      );
      expect(withdraw, findsOneWidget);
    });

    testWidgets('leaving mid-countdown still sends the withdraw', (
      tester,
    ) async {
      var posts = 0;
      await page(tester, const ApplicationsPage(), (request) {
        if (request.method != 'POST') return json([application]);
        posts++;
        return json({'id': 'a', 'status': 'withdrawn'});
      });
      await tester.tap(find.widgetWithText(OutlinedButton, 'Withdraw'));
      await tester.pump(const Duration(seconds: 1));
      expect(posts, 0);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(posts, 1);
    });

    testWidgets('empty applications have one Browse jobs action', (
      tester,
    ) async {
      await page(tester, const ApplicationsPage(), (request) => json([]));
      expect(find.text('You have no applications yet.'), findsOneWidget);
      expect(find.text('Browse jobs'), findsOneWidget);
    });

    testWidgets('empty job posts show one action and no table head', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1440, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = RecruiterSample()..jobs.clear();
      await show(tester, SingleChildScrollView(child: JobPostsPage(store: s)));
      expect(find.text('No jobs yet.'), findsOneWidget);
      expect(find.text('Post a job'), findsOneWidget);
      expect(find.byType(TableHead), findsNothing);
      expect(
        find.descendant(
          of: find.byType(GlassCard),
          matching: find.byType(GlassCard),
        ),
        findsNothing,
      );
    });
  });
}
