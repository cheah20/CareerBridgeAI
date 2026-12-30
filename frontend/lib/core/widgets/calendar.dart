import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme/glass_tokens.dart';

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

Future<DateTime?> pickCalendarDay(
  BuildContext context, {
  DateTime? initial,
  required DateTime first,
  required DateTime last,
}) => showDialog<DateTime>(
  context: context,
  barrierColor: Colors.black54,
  builder: (_) => Dialog(
    backgroundColor: Colors.transparent,
    elevation: 0,
    child: Center(
      child: CalendarCard(initial: initial, first: first, last: last),
    ),
  ),
);

// look and motion from lucianlabs.dev/uxui-prompt/#431 (MIT, Seokwoooo)
class CalendarCard extends StatefulWidget {
  const CalendarCard({
    super.key,
    this.initial,
    required this.first,
    required this.last,
  });

  final DateTime? initial;
  final DateTime first;
  final DateTime last;

  @override
  State<CalendarCard> createState() => _CalendarCardState();
}

class _CalendarCardState extends State<CalendarCard> {
  static const cell = 32.0;
  static const width = 292.0;

  late DateTime? sel = widget.initial == null ? null : _day(widget.initial!);
  late DateTime view = DateTime(
    (sel ?? widget.first).year,
    (sel ?? widget.first).month,
  );
  int dir = 1;
  bool closing = false;

  bool ok(DateTime d) =>
      !d.isBefore(_day(widget.first)) && !d.isAfter(_day(widget.last));

  bool get canBack =>
      view.isAfter(DateTime(widget.first.year, widget.first.month));
  bool get canNext =>
      view.isBefore(DateTime(widget.last.year, widget.last.month));

  void turn(int by) => setState(() {
    dir = by;
    view = DateTime(view.year, view.month + by);
  });

  Future<void> choose(DateTime d) async {
    if (!ok(d) || closing) return;
    setState(() {
      sel = d;
      closing = true;
      if (d.month != view.month || d.year != view.year) {
        dir = d.isAfter(view) ? 1 : -1;
        view = DateTime(d.year, d.month);
      }
    });
    // Let the circle land before the dialog closes.
    if (!MediaQuery.disableAnimationsOf(context)) {
      await Future.delayed(const Duration(milliseconds: 380));
    }
    if (mounted) Navigator.pop(context, d);
  }

  KeyEventResult key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final from = sel ?? _day(widget.first);
    final step = switch (e.logicalKey) {
      LogicalKeyboardKey.arrowLeft => -1,
      LogicalKeyboardKey.arrowRight => 1,
      LogicalKeyboardKey.arrowUp => -7,
      LogicalKeyboardKey.arrowDown => 7,
      _ => 0,
    };
    if (step != 0) {
      final next = DateTime(from.year, from.month, from.day + step);
      if (ok(next)) {
        setState(() {
          sel = next;
          if (next.month != view.month || next.year != view.year) {
            dir = step.sign;
            view = DateTime(next.year, next.month);
          }
        });
      }
      return KeyEventResult.handled;
    }
    if (sel != null &&
        (e.logicalKey == LogicalKeyboardKey.enter ||
            e.logicalKey == LogicalKeyboardKey.space)) {
      choose(sel!);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget grid(GlassTokens t, double colW) {
    final offset = DateTime(view.year, view.month).weekday % 7;
    final count = DateTime(view.year, view.month + 1, 0).day;
    final today = _day(DateTime.now());
    final picked =
        sel != null && sel!.year == view.year && sel!.month == view.month;
    final slot = picked ? sel!.day - 1 + offset : 0;
    final still = MediaQuery.disableAnimationsOf(context);

    return SizedBox(
      key: ValueKey(view),
      height: cell * 6,
      child: Stack(
        children: [
          AnimatedPositioned(
            duration: Duration(milliseconds: still ? 0 : 500),
            curve: const Cubic(.3, 1.45, .5, 1),
            left: (slot % 7) * colW + (colW - cell) / 2,
            top: (slot ~/ 7) * cell,
            child: AnimatedScale(
              scale: picked ? 1 : 0,
              duration: Duration(milliseconds: still ? 0 : 500),
              curve: const Cubic(.3, 1.45, .5, 1),
              child: Container(
                width: cell,
                height: cell,
                decoration: BoxDecoration(
                  color: t.accent,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: t.accent.withValues(alpha: .5),
                      offset: const Offset(0, 6),
                      blurRadius: 14,
                      spreadRadius: -6,
                    ),
                  ],
                ),
              ),
            ),
          ),
          for (var i = 0; i < count; i++)
            Positioned(
              left: ((i + offset) % 7) * colW,
              top: ((i + offset) ~/ 7) * cell,
              width: colW,
              height: cell,
              child: dayButton(
                t,
                DateTime(view.year, view.month, i + 1),
                today,
              ),
            ),
        ],
      ),
    );
  }

  Widget dayButton(GlassTokens t, DateTime d, DateTime today) {
    final isSel = sel == d;
    final isToday = d == today;
    final can = ok(d);
    final color = isSel
        ? Colors.white
        : isToday
        ? t.accent
        : can
        ? t.text
        : t.textFaint.withValues(alpha: .5);
    return Center(
      child: Semantics(
        button: true,
        selected: isSel,
        enabled: can,
        label:
            '${d.day} ${_months[d.month - 1]} ${d.year}${isToday ? ', today' : ''}',
        excludeSemantics: true,
        child: InkResponse(
          key: Key('day-${d.year}-${d.month}-${d.day}'),
          onTap: can ? () => choose(d) : null,
          radius: cell / 2,
          child: SizedBox(
            width: cell,
            height: cell,
            child: Stack(
              alignment: Alignment.center,
              children: [
                AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 200),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: isSel || isToday
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: color,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  child: Text('${d.day}'),
                ),
                if (isToday)
                  Positioned(
                    bottom: 3,
                    child: Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget nav(GlassTokens t, String tip, IconData icon, int by, bool on) =>
      IconButton(
        tooltip: tip,
        onPressed: on ? () => turn(by) : null,
        icon: Icon(icon, size: 18),
        color: t.textSub,
        disabledColor: t.textSub.withValues(alpha: .25),
        style: IconButton.styleFrom(
          fixedSize: const Size(30, 30),
          minimumSize: const Size(30, 30),
          padding: EdgeInsets.zero,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    const colW = (width - 24) / 7;
    return Focus(
      autofocus: true,
      onKeyEvent: key,
      child: Material(
        color: t.brightness == Brightness.light ? Colors.white : t.card,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Container(
          width: width,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
          // Drawn on top so the border does not eat into the grid width.
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: t.cardEdge),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 32,
                child: Row(
                  children: [
                    const SizedBox(width: 8),
                    Expanded(
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          '${_months[view.month - 1]} ${view.year}',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -.3,
                            color: t.text,
                          ),
                        ),
                      ),
                    ),
                    nav(t, 'Previous month', Icons.chevron_left, -1, canBack),
                    nav(t, 'Next month', Icons.chevron_right, 1, canNext),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  for (final w in 'SMTWTFS'.split(''))
                    SizedBox(
                      width: colW,
                      height: 24,
                      child: Center(
                        child: Text(
                          w,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: t.textFaint,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              ClipRect(
                child: AnimatedSwitcher(
                  duration: Duration(milliseconds: still ? 0 : 420),
                  switchInCurve: const Cubic(.25, 1, .4, 1),
                  layoutBuilder: (current, previous) =>
                      Stack(children: [?current]),
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: AnimatedBuilder(
                      animation: a,
                      child: child,
                      builder: (_, c) => Transform.translate(
                        offset: Offset(44 * dir * (1 - a.value), 0),
                        child: c,
                      ),
                    ),
                  ),
                  child: grid(t, colW),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
