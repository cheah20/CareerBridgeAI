import 'package:flutter/material.dart';

import '../../app/theme/glass_tokens.dart';
import 'job_widgets.dart';

// Status history as a vertical timeline; the line draws down once.
class StatusTimeline extends StatefulWidget {
  const StatusTimeline({super.key, required this.history});

  final List<Map> history;

  @override
  State<StatusTimeline> createState() => _StatusTimelineState();
}

class _StatusTimelineState extends State<StatusTimeline>
    with SingleTickerProviderStateMixin {
  static const _row = 52.0;

  late final _draw = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_draw.isAnimating || _draw.isCompleted) return;
    if (widget.history.isEmpty || MediaQuery.disableAnimationsOf(context)) {
      _draw.value = 1;
    } else {
      _draw.forward();
    }
  }

  @override
  void dispose() {
    _draw.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final steps = widget.history;
    final last = steps.length - 1;
    // Built once; only the dots, line and fade change each frame.
    final chips = [for (final step in steps) statusChip(step['to_status'])];
    final dates = [
      for (final step in steps)
        Text(
          displayDate(step['changed_at']),
          style: TextStyle(color: t.textFaint),
        ),
    ];
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _draw,
        builder: (_, _) {
          final at = Curves.easeInOut.transform(_draw.value) * last;
          return Column(
            children: [
              for (var i = 0; i < steps.length; i++)
                ConstrainedBox(
                  constraints: BoxConstraints(minHeight: i == last ? 32 : _row),
                  // Rows grow with large text, so the line follows the real height.
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: 24,
                          child: CustomPaint(
                            painter: _Dot(
                              dot: i <= at ? t.success : t.cardEdge,
                              track: t.cardEdge,
                              done: t.success,
                              line: i == last ? null : (at - i).clamp(0.0, 1.0),
                              halo: i == last && _draw.isCompleted,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Opacity(
                                opacity: i <= at ? 1 : .45,
                                child: chips[i],
                              ),
                              dates[i],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Dot extends CustomPainter {
  _Dot({
    required this.dot,
    required this.track,
    required this.done,
    required this.line,
    required this.halo,
  });

  final Color dot, track, done;
  final double? line;
  final bool halo;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, 12);
    if (line != null) {
      final pen = Paint()
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round;
      final len = size.height;
      canvas.drawLine(c, Offset(c.dx, c.dy + len), pen..color = track);
      canvas.drawLine(c, Offset(c.dx, c.dy + len * line!), pen..color = done);
    }
    if (halo) {
      canvas.drawCircle(c, 11, Paint()..color = dot.withValues(alpha: .25));
    }
    canvas.drawCircle(c, 7, Paint()..color = dot);
  }

  @override
  bool shouldRepaint(_Dot old) =>
      old.line != line || old.dot != dot || old.halo != halo;
}
