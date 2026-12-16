import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme/glass_tokens.dart';

/// Segmented tabs; a raised pill slides to the chosen one so it is always clear.
// look and motion from lucianlabs.dev/uxui-prompt/#416 (MIT, Seokwoooo)
class PillTabs<T> extends StatefulWidget {
  const PillTabs({
    super.key,
    required this.tabs,
    required this.value,
    this.onChanged,
  });

  final Map<T, String> tabs;
  final T value;
  final ValueChanged<T>? onChanged;

  @override
  State<PillTabs<T>> createState() => _PillTabsState<T>();
}

class _PillTabsState<T> extends State<PillTabs<T>> {
  static const _style = TextStyle(fontSize: 13, fontWeight: FontWeight.w600);
  var _forward = true;
  late var _nodes = _make();
  int? _focused;
  int? _hovered;

  List<FocusNode> _make() => [for (final _ in widget.tabs.keys) FocusNode()];

  @override
  void dispose() {
    for (final n in _nodes) {
      n.dispose();
    }
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant PillTabs<T> old) {
    super.didUpdateWidget(old);
    final keys = widget.tabs.keys.toList();
    final from = keys.indexOf(old.value);
    final to = keys.indexOf(widget.value);
    if (from != to) _forward = to > from;
    if (_nodes.length != keys.length) {
      for (final n in _nodes) {
        n.dispose();
      }
      _nodes = _make();
      _focused = _hovered = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final tabs = widget.tabs;
    final value = widget.value;
    final onChanged = widget.onChanged;
    final keys = tabs.keys.toList();
    final scale = MediaQuery.textScalerOf(context);
    // measure with the same font the label renders in
    final style = _style.copyWith(
      fontFamily: DefaultTextStyle.of(context).style.fontFamily,
    );
    final widths = [
      for (final label in tabs.values)
        ((TextPainter(
                  text: TextSpan(text: label, style: style),
                  textDirection: TextDirection.ltr,
                  textScaler: scale,
                )..layout()).width +
                28)
            .clamp(88.0, double.infinity),
    ];
    final total = widths.fold<double>(0, (sum, w) => sum + w);
    final index = keys.indexOf(value);
    final left = widths.take(index).fold<double>(0, (sum, w) => sum + w);
    final right = total - left - widths[index];
    final still = MediaQuery.disableAnimationsOf(context);

    void pick(int i) {
      if (onChanged != null && i != index) onChanged(keys[i]);
    }

    KeyEventResult key(FocusNode _, KeyEvent event) {
      if (event is KeyUpEvent) return KeyEventResult.ignored;
      final n = keys.length;
      final to = switch (event.logicalKey) {
        LogicalKeyboardKey.arrowRight => (index + 1) % n,
        LogicalKeyboardKey.arrowLeft => (index - 1 + n) % n,
        LogicalKeyboardKey.home => 0,
        LogicalKeyboardKey.end => n - 1,
        _ => null,
      };
      if (to == null) return KeyEventResult.ignored;
      pick(to);
      _nodes[to].requestFocus();
      return KeyEventResult.handled;
    }

    // narrow windows shrink the track instead of overflowing
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: key,
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: t.row,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: t.cardEdge),
          ),
          child: SizedBox(
            width: total,
            height: 34,
            child: Stack(
              children: [
                // the edge moving forward is quicker, so the pill stretches like jelly
                _Edge(
                  to: left,
                  slow: _forward,
                  still: still,
                  builder: (l) => _Edge(
                    to: right,
                    slow: !_forward,
                    still: still,
                    builder: (r) => Positioned(
                      left: l,
                      right: r,
                      top: 0,
                      bottom: 0,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: t.card,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: t.cardEdge),
                          boxShadow: [
                            BoxShadow(
                              color: t.shadow,
                              offset: const Offset(0, 1),
                              blurRadius: 2,
                            ),
                            BoxShadow(
                              color: t.shadowStrong,
                              offset: const Offset(0, 6),
                              blurRadius: 14,
                              spreadRadius: -8,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (final (i, label) in tabs.values.indexed)
                      Semantics(
                        selected: i == index,
                        button: true,
                        inMutuallyExclusiveGroup: true,
                        child: Container(
                          width: widths[i],
                          // focus ring; only the chosen tab is a Tab stop
                          foregroundDecoration: _focused == i
                              ? BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: t.accent, width: 2),
                                )
                              : null,
                          child: InkWell(
                            focusNode: _nodes[i]..skipTraversal = i != index,
                            focusColor: Colors.transparent,
                            onFocusChange: (on) => setState(
                              () => _focused = on
                                  ? i
                                  : (_focused == i ? null : _focused),
                            ),
                            hoverColor: Colors.transparent,
                            onHover: (on) => setState(
                              () => _hovered = on
                                  ? i
                                  : (_hovered == i ? null : _hovered),
                            ),
                            borderRadius: BorderRadius.circular(10),
                            onTap: onChanged == null ? null : () => pick(i),
                            child: Center(
                              child: AnimatedDefaultTextStyle(
                                duration: Duration(
                                  milliseconds: still ? 0 : 250,
                                ),
                                style: style.copyWith(
                                  color: onChanged == null
                                      ? t.textFaint.withValues(alpha: .5)
                                      : i == index
                                      ? t.text
                                      : i == _hovered
                                      ? t.textSub
                                      : t.textFaint,
                                ),
                                child: Text(label, maxLines: 1),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Edge extends StatelessWidget {
  const _Edge({
    required this.to,
    required this.slow,
    required this.still,
    required this.builder,
  });

  final double to;
  final bool slow;
  final bool still;
  final Widget Function(double) builder;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: to),
    duration: Duration(milliseconds: still ? 0 : (slow ? 620 : 380)),
    curve: const Cubic(.3, 1.25, .45, 1),
    builder: (context, value, _) => builder(value),
  );
}
