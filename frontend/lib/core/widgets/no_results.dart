import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme/glass_tokens.dart';

const _ease = Cubic(.2, .8, .2, 1);

// look and motion from lucianlabs.dev/uxui-prompt/#092 (MIT, Seokwoooo)
class NoResults extends StatefulWidget {
  const NoResults({
    super.key,
    required this.title,
    required this.hint,
    required this.chips,
    required this.onReset,
    this.field,
    this.tokens,
  });

  final String title, hint;

  // one chip per filter that is set; the callback removes just that one
  final List<(String, Future<void> Function())> chips;
  final Future<void> Function() onReset;

  // search input that takes focus when no chip is left
  final FocusNode? field;

  // pages with a fixed light card pass their own colours
  final GlassTokens? tokens;

  @override
  State<NoResults> createState() => _NoResultsState();
}

class _NoResultsState extends State<NoResults>
    with SingleTickerProviderStateMixin {
  late final scan = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
  );
  final nodes = <FocusNode>[];
  final out = <String>{};
  bool still = false;

  static TweenSequence<T> _path<T>(List<T> v, Tween<T> Function(T, T) tween) =>
      TweenSequence([
        for (var i = 1; i < v.length; i++)
          TweenSequenceItem(
            tween: tween(
              v[i - 1],
              v[i],
            ).chain(CurveTween(curve: Curves.easeInOut)),
            weight: 1,
          ),
      ]);
  static final _move = _path([
    Offset.zero,
    const Offset(46, 10),
    const Offset(78, -4),
    const Offset(30, -8),
    Offset.zero,
  ], (a, b) => Tween(begin: a, end: b));
  static final _turn = _path([
    0.0,
    8.0,
    -4.0,
    -10.0,
    0.0,
  ], (a, b) => Tween(begin: a, end: b));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    still = MediaQuery.disableAnimationsOf(context);
    if (still) {
      // reset also notifies, so the lens repaints at its end frame
      scan.reset();
    } else if (!scan.isAnimating) {
      scan.repeat();
    }
  }

  @override
  void didUpdateWidget(NoResults old) {
    super.didUpdateWidget(old);
    out.retainAll(widget.chips.map((c) => c.$1));
  }

  @override
  void dispose() {
    scan.dispose();
    for (final n in nodes) {
      n.dispose();
    }
    super.dispose();
  }

  FocusNode node(int i) {
    while (nodes.length <= i) {
      nodes.add(FocusNode());
    }
    return nodes[i];
  }

  bool get inside =>
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorStateOfType<_NoResultsState>() ==
      this;

  // the chip folds first, then the filter goes and the list reloads
  Future<void> drop(String label, Future<void> Function() remove) async {
    final had = inside;
    final next = widget.chips
        .map((c) => c.$1)
        .where((l) => l != label && !out.contains(l))
        .firstOrNull;
    final field = widget.field;
    setState(() => out.add(label));
    void focus() {
      final i = mounted ? widget.chips.indexWhere((c) => c.$1 == next) : -1;
      (i >= 0 ? nodes[i] : field)?.requestFocus();
    }

    if (had) focus();
    if (!still) await Future.delayed(const Duration(milliseconds: 330));
    await remove();
    // the list is not focusable while it loads, so focus again afterwards
    if (had) WidgetsBinding.instance.addPostFrameCallback((_) => focus());
  }

  Future<void> reset() async {
    final had = inside;
    final field = widget.field;
    await widget.onReset();
    if (!had) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => field?.requestFocus());
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens ?? GlassTokens.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
      decoration: BoxDecoration(
        color: t.row,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          ExcludeSemantics(
            child: SizedBox(
              width: 150,
              height: 92,
              child: CustomPaint(painter: _LensPainter(scan, t)),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            widget.title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: t.text,
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
              letterSpacing: -.58,
            ),
          ),
          if (widget.hint.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              widget.hint,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: t.textFaint,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (widget.chips.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (i, (label, remove)) in widget.chips.indexed)
                  _Chip(
                    label,
                    gone: out.contains(label),
                    still: still,
                    node: node(i),
                    t: t,
                    onTap: () => drop(label, remove),
                  ),
                TextButton.icon(
                  onPressed: reset,
                  icon: const Icon(Icons.refresh_rounded, size: 13),
                  label: const Text('Reset All'),
                  style: TextButton.styleFrom(
                    foregroundColor: t.textFaint,
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(
    this.label, {
    required this.gone,
    required this.still,
    required this.node,
    required this.t,
    required this.onTap,
  });
  final String label;
  final bool gone, still;
  final FocusNode node;
  final GlassTokens t;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // night card is see-through, so text on the light chip needs a solid colour
    final fg = t.brightness == Brightness.dark ? t.inkText : t.card;
    final tap = gone ? null : onTap;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: gone ? 0 : 1),
      duration: still ? Duration.zero : const Duration(milliseconds: 320),
      curve: _ease,
      builder: (context, w, child) => ClipRect(
        child: Align(
          alignment: Alignment.centerLeft,
          widthFactor: w,
          child: child,
        ),
      ),
      child: AnimatedOpacity(
        opacity: gone ? 0 : 1,
        duration: still ? Duration.zero : const Duration(milliseconds: 200),
        child: Semantics(
          button: true,
          label: 'Remove $label filter',
          onTap: tap,
          excludeSemantics: true,
          child: Material(
            color: t.text,
            shape: const StadiumBorder(),
            child: InkWell(
              focusNode: node,
              customBorder: const StadiumBorder(),
              onTap: tap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140, minHeight: 32),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 6, 0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: fg,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: fg.withValues(alpha: .18),
                        ),
                        child: Icon(Icons.close_rounded, size: 10, color: fg),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LensPainter extends CustomPainter {
  _LensPainter(this.scan, this.t) : super(repaint: scan);
  final AnimationController scan;
  final GlassTokens t;

  @override
  void paint(Canvas canvas, Size size) {
    final dash = Paint()
      ..color = t.cardEdge
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (final y in [30.0, 56.0, 82.0]) {
      for (var x = 8.0; x < 142; x += 11) {
        canvas.drawLine(Offset(x, y), Offset(math.min(x + 2, 142), y), dash);
      }
    }

    final at = _NoResultsState._move.transform(scan.value);
    canvas.translate(at.dx, at.dy);
    canvas.rotate(_NoResultsState._turn.transform(scan.value) * math.pi / 180);

    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = t.text;
    const c = Offset(34, 38);
    canvas.drawCircle(c, 20, Paint()..color = t.accent.withValues(alpha: .12));
    canvas.drawCircle(c, 20, line..strokeWidth = 5);
    canvas.drawPath(
      Path()
        ..moveTo(24, 30)
        ..arcToPoint(const Offset(32, 25), radius: const Radius.circular(12)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3
        ..color = Colors.white.withValues(alpha: .7),
    );
    canvas.drawLine(
      const Offset(48, 52),
      const Offset(62, 66),
      line..strokeWidth = 7,
    );
  }

  @override
  bool shouldRepaint(_LensPainter old) => old.t != t;
}
