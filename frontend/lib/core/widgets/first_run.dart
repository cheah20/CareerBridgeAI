import 'package:flutter/material.dart';

import '../../app/theme/glass_tokens.dart';
import 'glass.dart';

// look and motion from lucianlabs.dev/uxui-prompt/#440 (MIT, Seokwoooo)
// the button leaves the page, so the document drop and burst are not ported
class FirstRun extends StatefulWidget {
  const FirstRun({
    super.key,
    required this.title,
    required this.message,
    this.label,
    this.onPressed,
    this.action,
    this.loops,
    this.card = true,
  });

  final String title, message;
  final String? label;
  final VoidCallback? onPressed;

  // used instead of the dark button when the page has its own
  final Widget? action;

  // null floats forever; a count rests after that many cycles
  final int? loops;

  // off when the page already puts it inside a card
  final bool card;

  @override
  State<FirstRun> createState() => _FirstRunState();
}

class _FirstRunState extends State<FirstRun>
    with SingleTickerProviderStateMixin {
  // 9.6s is the common cycle of the 3.2s float and the 2.4s sparkle
  late final loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 9600),
  );
  bool hover = false, down = false, focus = false, still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    still = MediaQuery.disableAnimationsOf(context);
    if (still) {
      // reset also notifies, so the art repaints at its end frame
      loop.reset();
    } else if (!loop.isAnimating) {
      loop.repeat(count: widget.loops);
    }
  }

  @override
  void dispose() {
    loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final body = Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: [
          ExcludeSemantics(
            child: SizedBox(
              width: 176,
              height: 132,
              child: CustomPaint(painter: _Folder(loop, t, still)),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            widget.title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: t.text,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              letterSpacing: -.45,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            widget.message,
            textAlign: TextAlign.center,
            style: TextStyle(color: t.textSub, fontSize: 14),
          ),
          if (widget.action case final action?) ...[
            const SizedBox(height: 16),
            action,
          ],
          if (widget.onPressed != null) ...[
            const SizedBox(height: 16),
            AnimatedScale(
              scale: down
                  ? .94
                  : hover
                  ? 1.03
                  : 1,
              duration: Duration(milliseconds: down ? 100 : 450),
              curve: down
                  ? const Cubic(.2, .8, .2, 1)
                  : const Cubic(.34, 1.7, .5, 1),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  DecoratedBox(
                    decoration: ShapeDecoration(
                      shape: const StadiumBorder(),
                      shadows: [
                        BoxShadow(
                          color: t.accent,
                          blurRadius: 22,
                          spreadRadius: -12,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Material(
                      color: t.ink,
                      shape: const StadiumBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        customBorder: const StadiumBorder(),
                        onTap: widget.onPressed,
                        onHover: (v) => setState(() => hover = v),
                        onHighlightChanged: (v) => setState(() => down = v),
                        onFocusChange: (v) => setState(() => focus = v),
                        child: Container(
                          height: 44,
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          // flutter has no inset shadow; a 1px top band does the same
                          foregroundDecoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0, 1 / 44, 1 / 44, 1],
                              colors: [
                                Colors.white.withValues(alpha: .2),
                                Colors.white.withValues(alpha: .2),
                                Colors.transparent,
                                Colors.transparent,
                              ],
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 7,
                            children: [
                              Icon(
                                Icons.add_rounded,
                                size: 15,
                                color: t.inkText,
                              ),
                              Text(
                                widget.label ?? '',
                                style: TextStyle(
                                  color: t.inkText,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (focus)
                    Positioned.fill(
                      left: -5,
                      top: -5,
                      right: -5,
                      bottom: -5,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            shape: StadiumBorder(
                              side: BorderSide(color: t.accent, width: 2),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
    return widget.card ? GlassCard(child: body) : body;
  }
}

class _Folder extends CustomPainter {
  _Folder(this.loop, this.t, this.still) : super(repaint: loop);
  final AnimationController loop;
  final GlassTokens t;
  final bool still;

  @override
  void paint(Canvas canvas, Size size) {
    final cycle = still ? 0.0 : loop.value * 9.6;
    final float = still ? 0.0 : Curves.easeInOut.transform(_tri(cycle / 3.2));
    final fill = Paint()..color = t.text.withValues(alpha: .08 - .03 * float);
    final k = size.width / 160;

    canvas.save();
    canvas.scale(k);
    canvas.save();
    canvas.translate(80, 116);
    canvas.scale(1 - .14 * float, 1);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: 100, height: 10),
      fill,
    );
    canvas.restore();

    canvas.translate(0, -6 * float / k);
    final sparks = [
      (const Offset(138, 28.2), 6.2, 1.8, t.warning, 0.0),
      (const Offset(20, 44.8), 4.8, 1.4, t.success, 1 / 3),
      (const Offset(128, 73.5), 3.5, 1.0, t.accent, 2 / 3),
    ];
    for (final (c, a, b, color, off) in sparks) {
      // reduced motion ends on the last keyframe, the dim small spark
      final w = still
          ? 0.0
          : Curves.easeInOut.transform(_tri(cycle / 2.4 + off));
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.scale(.6 + .4 * w);
      canvas.drawPath(
        _star(a, b),
        fill..color = color.withValues(alpha: .35 + .65 * w),
      );
      canvas.restore();
    }

    canvas.drawPath(_back(), fill..color = Color.lerp(t.card, t.accent, .38)!);
    canvas.drawPath(_front(), fill..color = t.accent);
    canvas.drawPath(
      _shine(),
      fill..color = Colors.white.withValues(alpha: .16),
    );
    canvas.restore();
  }

  // 0 -> 1 -> 0 over one cycle
  double _tri(double cycle) {
    final f = cycle - cycle.floorToDouble();
    return f < .5 ? f * 2 : (1 - f) * 2;
  }

  Path _star(double a, double b) => Path()
    ..moveTo(0, -a)
    ..lineTo(b, -b)
    ..lineTo(a, 0)
    ..lineTo(b, b)
    ..lineTo(0, a)
    ..lineTo(-b, b)
    ..lineTo(-a, 0)
    ..lineTo(-b, -b)
    ..close();

  Path _back() => Path()
    ..moveTo(28, 34)
    ..arcToPoint(const Offset(36, 26), radius: const Radius.circular(8))
    ..lineTo(58, 26)
    ..arcToPoint(const Offset(62.6, 28.2), radius: const Radius.circular(6))
    ..lineTo(67.2, 34)
    ..lineTo(124, 34)
    ..arcToPoint(const Offset(132, 42), radius: const Radius.circular(8))
    ..lineTo(132, 100)
    ..arcToPoint(const Offset(124, 108), radius: const Radius.circular(8))
    ..lineTo(36, 108)
    ..arcToPoint(const Offset(28, 100), radius: const Radius.circular(8))
    ..close();

  Path _front() => Path()
    ..moveTo(22, 56)
    ..arcToPoint(const Offset(30, 48), radius: const Radius.circular(8))
    ..lineTo(130, 48)
    ..arcToPoint(const Offset(138, 56.6), radius: const Radius.circular(8))
    ..lineTo(133.6, 100.6)
    ..arcToPoint(const Offset(125.6, 108), radius: const Radius.circular(8))
    ..lineTo(34.4, 108)
    ..arcToPoint(const Offset(26.4, 100.6), radius: const Radius.circular(8))
    ..close();

  Path _shine() => Path()
    ..moveTo(30, 48)
    ..lineTo(130, 48)
    ..arcToPoint(const Offset(138, 56.6), radius: const Radius.circular(8))
    ..lineTo(137.7, 59.6)
    ..lineTo(22.1, 59.6)
    ..lineTo(22, 56)
    ..arcToPoint(const Offset(30, 48), radius: const Radius.circular(8))
    ..close();

  @override
  bool shouldRepaint(_Folder old) => old.t != t || old.still != still;
}
