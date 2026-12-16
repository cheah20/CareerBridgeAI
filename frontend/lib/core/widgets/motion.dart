import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app/theme/glass_tokens.dart';

/// Zero when the user asked the system for less motion.
Duration motionTime(BuildContext context, int ms) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: ms);

/// Rolls "82" or "82%" up from zero; anything else shows as is.
class CountUp extends StatelessWidget {
  const CountUp(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  static final _number = RegExp(r'^(\d{1,7})(%?)$');

  @override
  Widget build(BuildContext context) {
    final match = _number.firstMatch(text);
    if (match == null) return Text(text, style: style);
    final end = double.parse(match[1]!);
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: RepaintBoundary(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: end),
          duration: motionTime(context, 900),
          curve: Curves.easeOutCubic,
          // same-width digits so the row around it doesn't jiggle
          builder: (_, v, _) => Text(
            '${v.round()}${match[2]}',
            style: (style ?? const TextStyle()).copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}

/// Score colour: green from 75, amber from 50, red below.
Color scoreColor(GlassTokens t, num score) => score >= 75
    ? t.success
    : score >= 50
    ? t.warning
    : t.danger;

/// Ring that sweeps to [score] (0-100).
class ScoreRing extends StatelessWidget {
  const ScoreRing({
    super.key,
    required this.score,
    this.size = 150,
    this.caption,
  });

  final int score;
  final double size;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return Semantics(
      label: '$score%${caption == null ? '' : ', $caption'}',
      excludeSemantics: true,
      child: RepaintBoundary(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: score.clamp(0, 100).toDouble()),
          duration: motionTime(context, 1100),
          curve: Curves.easeOutCubic,
          builder: (_, v, _) => SizedBox.square(
            dimension: size,
            child: CustomPaint(
              painter: _Ring(v / 100, scoreColor(t, v), t.cardEdge, size / 13),
              // big system text would push the number out of the ring
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${v.round()}%',
                        style: TextStyle(
                          fontSize: size / 4.5,
                          fontWeight: FontWeight.w800,
                          color: t.text,
                        ),
                      ),
                      if (caption != null)
                        Text(
                          caption!,
                          style: TextStyle(color: t.textSub, fontSize: 13),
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

class _Ring extends CustomPainter {
  _Ring(this.part, this.color, this.track, this.width);

  final double part, width;
  final Color color, track;

  @override
  void paint(Canvas canvas, Size size) {
    final box = (Offset.zero & size).deflate(width / 2 + 1);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(box, 0, math.pi * 2, false, pen..color = track);
    if (part <= 0) return;
    canvas.drawArc(
      box,
      -math.pi / 2,
      math.pi * 2 * part,
      false,
      pen..color = color,
    );
  }

  @override
  bool shouldRepaint(_Ring old) =>
      old.part != part ||
      old.color != color ||
      old.track != track ||
      old.width != width;
}

/// Fades a row in; only the first 12 move so long lists stay cheap.
class FadeSlideIn extends StatelessWidget {
  const FadeSlideIn({super.key, required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      index < 12 ? _FadeIn(index: index, child: child) : child;
}

class _FadeIn extends StatefulWidget {
  const _FadeIn({required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  State<_FadeIn> createState() => _FadeInState();
}

class _FadeInState extends State<_FadeIn> with SingleTickerProviderStateMixin {
  late final _wait = widget.index * 60;
  late final _show = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 320 + _wait),
  );
  late final _curve = CurvedAnimation(
    parent: _show,
    curve: Interval(_wait / (320 + _wait), 1, curve: Curves.easeOutCubic),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_show.isAnimating || _show.isCompleted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _show.value = 1;
    } else {
      _show.forward();
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _show.dispose();
    super.dispose();
  }

  late final _slide = Tween(
    begin: const Offset(0, .08),
    end: Offset.zero,
  ).animate(_curve);

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: FadeTransition(
      opacity: _curve,
      child: SlideTransition(position: _slide, child: widget.child),
    ),
  );
}

/// Light running round the border a few times, for the best match.
/// Painted on top, so the card keeps its size.
class GlowBorder extends StatefulWidget {
  const GlowBorder({super.key, required this.child, this.radius = 16});

  final Widget child;
  final double radius;

  @override
  State<GlowBorder> createState() => _GlowBorderState();
}

class _GlowBorderState extends State<GlowBorder>
    with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _spin.stop();
      return;
    }
    if (_started) return;
    _started = true;
    // a few turns then rest, so it never repaints forever
    _spin.repeat(count: 3);
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    // repaints every frame while it spins; keep that off the rest of the page
    return RepaintBoundary(
      child: CustomPaint(
        foregroundPainter: _Glow(_spin, [
          t.accent.withValues(alpha: .15),
          t.accent,
          t.success,
          t.accent.withValues(alpha: .15),
        ], widget.radius),
        child: widget.child,
      ),
    );
  }
}

class _Glow extends CustomPainter {
  _Glow(this.spin, this.colors, this.radius) : super(repaint: spin);

  final Animation<double> spin;
  final List<Color> colors;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(box.deflate(1), Radius.circular(radius)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..shader = SweepGradient(
          transform: GradientRotation(spin.value * math.pi * 2),
          colors: colors,
          stops: const [0, .35, .5, 1],
        ).createShader(box),
    );
  }

  @override
  bool shouldRepaint(_Glow old) =>
      old.radius != radius || !listEquals(old.colors, colors);
}

/// Lifts its child on hover and gives a small springy press.
class SpringHover extends StatefulWidget {
  const SpringHover({super.key, required this.child});

  final Widget child;

  @override
  State<SpringHover> createState() => _SpringHoverState();
}

class _SpringHoverState extends State<SpringHover> {
  bool _hover = false, _down = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Listener(
        // Listener, not GestureDetector, so taps still reach the child
        onPointerDown: (_) => setState(() => _down = true),
        onPointerUp: (_) => setState(() => _down = false),
        onPointerCancel: (_) => setState(() => _down = false),
        child: AnimatedScale(
          scale: _down
              ? .98
              : _hover
              ? 1.02
              : 1,
          duration: motionTime(context, 450),
          curve: Curves.elasticOut,
          child: widget.child,
        ),
      ),
    );
  }
}
