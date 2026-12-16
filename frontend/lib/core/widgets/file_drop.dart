import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme/fiqz_palette.dart';
import '../../app/theme/glass_tokens.dart';

// no drag-and-drop package in pubspec, so this is click-to-pick only
// look and motion from lucianlabs.dev/uxui-prompt/#432 (MIT, Seokwoooo)
class FileDrop extends StatefulWidget {
  const FileDrop({
    super.key,
    required this.onPick,
    this.name,
    this.bytes,
    this.error,
    this.enabled = true,
  });

  final VoidCallback onPick;
  final String? name;
  final int? bytes;
  final String? error;
  final bool enabled;

  @override
  State<FileDrop> createState() => _FileDropState();
}

class _FileDropState extends State<FileDrop> with TickerProviderStateMixin {
  // 2.6s keyframes peak at 50%, so one reverse leg is 1.3s
  late final bob = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );
  // the timeline below handles reduced motion itself
  late final take = AnimationController(
    vsync: this,
    value: has ? 1 : 0,
    animationBehavior: AnimationBehavior.preserve,
  )..addListener(heard);
  bool hover = false, focus = false;
  var time = _Time.motion;
  String said = '';

  bool get has => widget.name != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    time = still ? _Time.still : _Time.motion;
    take.duration = Duration(milliseconds: time.total);
    if (still) {
      // setting the value notifies, so the arrow settles back in place
      bob.value = 0;
    } else if (!bob.isAnimating) {
      bob.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(FileDrop old) {
    super.didUpdateWidget(old);
    if (old.name == widget.name || !has) return;
    take.forward(from: 0);
  }

  // status text for screen readers once the ring is full
  void heard() {
    final end = take.isAnimating && take.value * time.total >= time.done;
    if (!end) return;
    final now = widget.error ?? '${widget.name} uploaded';
    if (now != said) setState(() => said = now);
  }

  @override
  void dispose() {
    bob.dispose();
    take.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final failed = widget.error != null;
    final pick = widget.enabled ? widget.onPick : null;
    return Center(
      child: Stack(
        children: [
          Semantics(
            liveRegion: true,
            label: said,
            child: const SizedBox.shrink(),
          ),
          Semantics(
            button: true,
            enabled: widget.enabled,
            label: has ? 'Change resume file' : 'Choose a resume file',
            onTap: pick,
            excludeSemantics: true,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(25),
                border: Border.all(
                  width: 2,
                  color: focus ? t.accent : Colors.transparent,
                ),
              ),
              child: SizedBox(
                width: 280,
                height: 228,
                child: CustomPaint(
                  foregroundPainter: _Border(
                    hover ? t.text.withValues(alpha: .3) : t.cardEdge,
                  ),
                  child: Material(
                    color: t.text.withValues(alpha: .025),
                    borderRadius: BorderRadius.circular(22),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(22),
                      onTap: pick,
                      onHover: (v) => setState(() => hover = v),
                      onFocusChange: (v) => setState(() => focus = v),
                      child: AnimatedBuilder(
                        animation: take,
                        builder: (context, _) {
                          // like the source, the zone goes back to idle at the end
                          final up = has && take.value < 1;
                          return Stack(
                            alignment: Alignment.center,
                            children: [
                              AnimatedOpacity(
                                opacity: up ? 0 : 1,
                                duration: const Duration(milliseconds: 250),
                                child: _Idle(bob: bob),
                              ),
                              if (up)
                                _Picked(
                                  widget,
                                  take.value * time.total,
                                  time,
                                  failed,
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Idle extends StatelessWidget {
  const _Idle({required this.bob});
  final Animation<double> bob;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedBuilder(
          animation: bob,
          builder: (context, child) => Transform.translate(
            offset: Offset(0, -5 * Curves.easeInOut.transform(bob.value)),
            child: child,
          ),
          child: Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: t.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: t.cardEdge),
              boxShadow: [
                BoxShadow(
                  color: t.brightness == Brightness.dark
                      ? Colors.black.withValues(alpha: .72)
                      : t.text.withValues(alpha: .3),
                  blurRadius: 22,
                  spreadRadius: -12,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Icon(Icons.upload_rounded, size: 24, color: t.textSub),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Choose a resume',
          style: TextStyle(
            color: t.text,
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
            letterSpacing: -.2,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          'PDF, DOCX, JPG or PNG · up to 10 MB',
          style: TextStyle(color: t.textFaint, fontSize: 12),
        ),
      ],
    );
  }
}

class _Picked extends StatelessWidget {
  const _Picked(this.f, this.ms, this.time, this.failed);
  final FileDrop f;
  final double ms;
  final _Time time;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final name = f.name!;
    final ext = name.contains('.')
        ? name.split('.').last.toLowerCase()
        : 'file';
    final still = time == _Time.still;
    final k = ((ms - time.lead) / time.fill).clamp(0.0, 1.0);
    final e = (k < .5 ? 2 * k * k : 1 - math.pow(-2 * k + 2, 2) / 2).toDouble();
    // the ring stalls early when the file is too big
    final shown = failed ? math.min(e, .18) : e;
    final done = !failed && k >= 1;
    final pop = still ? 1.0 : ((ms - time.done) / 550).clamp(0.0, 1.0);
    final out = still ? 0.0 : (ms - time.out).clamp(0.0, 350.0);
    final move = _ease.transform(out / 350);
    return Opacity(
      opacity: 1 - _ease.transform((out / 300).clamp(0.0, 1.0)),
      child: Transform.translate(
        offset: Offset(0, 10 * move),
        child: Transform.scale(
          scale: 1 - .06 * move,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 112,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: const Size.square(112),
                      painter: _Ring(
                        shown,
                        done ? t.success : t.accent,
                        t.cardEdge,
                      ),
                    ),
                    _Paper(ext, still ? 1 : (ms / 750).clamp(0.0, 1.0), t),
                    Positioned(
                      right: 18,
                      bottom: 16,
                      child: _check(done ? pop : 0, t),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 240),
                child: Text.rich(
                  TextSpan(
                    text: name,
                    children: [
                      TextSpan(
                        text: ' · ${f.error ?? _size(f.bytes)}',
                        style: TextStyle(
                          fontWeight: FontWeight.w500,
                          color: failed ? t.danger : t.textFaint,
                        ),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: t.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _size(int? b) => b == null
      ? ''
      : b < 1048576
      ? '${math.max(1, (b / 1024).round())}KB'
      : '${(b / 1048576).toStringAsFixed(1)}MB';
}

Widget _check(double p, GlassTokens t) => Opacity(
  // opacity takes .15s of the .55s pop
  opacity: (p * 550 / 150).clamp(0.0, 1.0),
  child: Transform.scale(
    scale: .2 + .8 * const Cubic(.3, 1.9, .5, 1).transform(p),
    child: Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: t.success,
        boxShadow: [BoxShadow(color: t.card, spreadRadius: 3)],
      ),
      // night card is see-through, so the tick needs a solid colour
      child: Icon(
        Icons.check_rounded,
        size: 15,
        color: t.brightness == Brightness.dark ? t.inkText : t.card,
      ),
    ),
  ),
);

class _Paper extends StatelessWidget {
  const _Paper(this.ext, this.p, this.t);
  final String ext;
  final double p;
  final GlassTokens t;

  @override
  Widget build(BuildContext context) {
    const cubic = Cubic(.3, 1.2, .5, 1);
    double at(List<double> v) {
      const stops = [0, .45, .65, 1];
      for (var i = 1; i < stops.length; i++) {
        if (p <= stops[i]) {
          final k = cubic.transform(
            (p - stops[i - 1]) / (stops[i] - stops[i - 1]),
          );
          return v[i - 1] + (v[i] - v[i - 1]) * k;
        }
      }
      return v.last;
    }

    final y = at([-150, 4, -3, 0]);
    final rot = at([-14, 2, 0, 0]);
    final sx = at([1, 1.06, .98, 1]);
    final sy = at([1, .9, 1.03, 1]);
    return Opacity(
      opacity: (p / .45).clamp(0.0, 1.0),
      child: Transform.translate(
        offset: Offset(0, y),
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..rotateZ(rot * math.pi / 180)
            ..scaleByDouble(sx, sy, 1, 1),
          child: CustomPaint(size: const Size(50, 62), painter: _Doc(ext, t)),
        ),
      ),
    );
  }
}

class _Doc extends CustomPainter {
  _Doc(this.ext, this.t);
  final String ext;
  final GlassTokens t;

  @override
  void paint(Canvas canvas, Size size) {
    final page = Path()
      ..moveTo(6, 1)
      ..lineTo(32, 1)
      ..lineTo(47, 16)
      ..lineTo(47, 55)
      ..arcToPoint(const Offset(41, 61), radius: const Radius.circular(6))
      ..lineTo(6, 61)
      ..arcToPoint(const Offset(0, 55), radius: const Radius.circular(6))
      ..lineTo(0, 7)
      ..arcToPoint(const Offset(6, 1), radius: const Radius.circular(6))
      ..close();
    canvas.drawPath(page, Paint()..color = t.card);
    canvas.drawPath(
      page,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = t.cardEdge,
    );
    canvas.drawPath(
      Path()
        ..moveTo(32, 1)
        ..lineTo(32, 11)
        ..arcToPoint(
          const Offset(37, 16),
          radius: const Radius.circular(5),
          clockwise: false,
        )
        ..lineTo(47, 16)
        ..close(),
      Paint()..color = t.row,
    );
    void bar(double x, double y, double w, double h, double r, Color c) =>
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, w, h),
            Radius.circular(r),
          ),
          Paint()..color = c,
        );
    bar(9, 22, 24, 3, 1.5, t.cardEdge);
    bar(9, 29, 30, 3, 1.5, t.cardEdge);
    bar(-4, 40, 28, 14, 3.5, switch (ext) {
      'pdf' => FiqzPalette.red,
      'docx' || 'doc' => FiqzPalette.brand,
      'jpg' || 'jpeg' || 'png' || 'webp' => FiqzPalette.green,
      _ => FiqzPalette.muted,
    });
    final label = TextPainter(
      text: TextSpan(
        text: ext.length > 4
            ? ext.substring(0, 4).toUpperCase()
            : ext.toUpperCase(),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 8.5,
          fontWeight: FontWeight.w800,
          letterSpacing: .17,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(canvas, Offset(10 - label.width / 2, 47 - label.height / 2));
  }

  @override
  bool shouldRepaint(_Doc old) => old.ext != ext || old.t != t;
}

class _Ring extends CustomPainter {
  _Ring(this.p, this.color, this.track);
  final double p;
  final Color color, track;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: 46 * size.width / 100,
    );
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(rect.center, rect.width / 2, line..color = track);
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * p,
      false,
      line..color = color,
    );
  }

  @override
  bool shouldRepaint(_Ring old) =>
      old.p != p || old.color != color || old.track != track;
}

class _Border extends CustomPainter {
  _Border(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(.75),
          const Radius.circular(22),
        ),
      );
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = color;
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 9) {
        canvas.drawPath(m.extractPath(d, math.min(d + 5, m.length)), line);
      }
    }
  }

  @override
  bool shouldRepaint(_Border old) => old.color != color;
}

const _ease = Cubic(.2, .8, .2, 1);

// ms from the source: ring waits then fills, the result stays, then fades out
class _Time {
  const _Time(this.lead, this.fill, this.stay, this.fade);
  final int lead, fill, stay, fade;

  int get done => lead + fill;
  int get out => done + stay;
  int get total => out + fade;

  static const motion = _Time(450, 1500, 1700, 350);
  static const still = _Time(0, 300, 900, 0);
}
