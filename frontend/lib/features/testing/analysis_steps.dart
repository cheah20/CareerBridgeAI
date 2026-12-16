import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme/glass_tokens.dart';
import 'thinking_text.dart';

const analysisStages = [
  'Starting',
  'Reading the file',
  'Reading the details with AI',
  'Scoring the fit',
  'Finding career directions',
  'Saving the result',
];

// look and motion from lucianlabs.dev/uxui-prompt/#454 (MIT, Seokwoooo)
class AnalysisSteps extends StatefulWidget {
  const AnalysisSteps({super.key, required this.task, this.onRetry});

  final Map<String, dynamic> task;
  final VoidCallback? onRetry;

  @override
  State<AnalysisSteps> createState() => _AnalysisStepsState();
}

class _AnalysisStepsState extends State<AnalysisSteps> {
  String? _lastStep;

  @override
  void initState() {
    super.initState();
    _remember(widget.task['step']);
  }

  @override
  void didUpdateWidget(covariant AnalysisSteps old) {
    super.didUpdateWidget(old);
    _remember(widget.task['step']);
  }

  void _remember(Object? step) {
    if (step is String && analysisStages.contains(step)) _lastStep = step;
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final calm = MediaQuery.disableAnimationsOf(context);
    final status = '${widget.task['status'] ?? 'pending'}';
    final failed = status == 'failed';
    final completed = status == 'completed';
    final raw = widget.task['step'];
    final known = raw is String && analysisStages.contains(raw) ? raw : null;
    final step = known ?? (failed ? _lastStep : null);
    final current = completed
        ? analysisStages.length
        : step != null
        ? analysisStages.indexOf(step)
        : -1;
    final progress =
        current.clamp(0, analysisStages.length - 1) /
        (analysisStages.length - 1);
    final cardBg = t.brightness == Brightness.dark
        ? Color.alphaBlend(t.card, t.sceneBase)
        : t.card;
    final rows = [
      for (final (i, label) in analysisStages.indexed)
        _StepRow(
          label: label,
          state: switch (i) {
            _ when i < current => _StepState.done,
            _ when i == current && failed => _StepState.failed,
            _ when i == current => _StepState.run,
            _ => _StepState.wait,
          },
          cardBg: cardBg,
        ),
    ];
    return Container(
      key: const Key('task-status'),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: t.cardEdge),
        boxShadow: [
          BoxShadow(
            offset: const Offset(0, 16),
            blurRadius: 34,
            spreadRadius: -20,
            color: t.shadowStrong,
          ),
          BoxShadow(
            offset: const Offset(0, 2),
            blurRadius: 6,
            spreadRadius: -3,
            color: t.shadow,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 9),
            child: Stack(
              children: [
                Positioned(
                  left: 25.75,
                  top: 19,
                  width: 1.5,
                  height: (analysisStages.length - 1) * 38.0,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: ColoredBox(
                      color: t.cardEdge,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: progress),
                        duration: calm
                            ? Duration.zero
                            : const Duration(milliseconds: 600),
                        curve: const Cubic(.5, 0, .2, 1),
                        builder: (context, value, _) => Align(
                          alignment: Alignment.topCenter,
                          child: FractionallySizedBox(
                            heightFactor: value,
                            widthFactor: 1,
                            child: ColoredBox(color: t.success),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Semantics(
                  container: true,
                  explicitChildNodes: true,
                  label: 'Task steps',
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: rows,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (failed)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'We could not finish this analysis',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: t.text,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${widget.task['error'] ?? 'Something went wrong.'}',
                    key: const Key('task-error'),
                    style: TextStyle(fontSize: 12.5, color: t.danger),
                  ),
                ],
              ),
            ),
          _footer(context, status),
        ],
      ),
    );
  }

  Widget _footer(BuildContext context, String status) {
    final t = GlassTokens.of(context);
    final calm = MediaQuery.disableAnimationsOf(context);
    final failed = status == 'failed';
    final completed = status == 'completed';
    final label = TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w600,
      color: t.text,
    );
    final Widget icon = failed
        ? Icon(Icons.error_outline, size: 21, color: t.danger)
        : completed
        ? Icon(Icons.check_circle_outline, size: 21, color: t.success)
        : _PulseDot(calm: calm, color: t.accent, soft: t.selected);
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        height: 48,
        margin: const EdgeInsets.only(top: 7),
        padding: const EdgeInsets.fromLTRB(16, 0, 10, 0),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: t.cardEdge)),
        ),
        child: Row(
          children: [
            SizedBox(width: 21, height: 21, child: Center(child: icon)),
            const SizedBox(width: 10),
            Expanded(
              child: failed
                  ? Text('Failed', style: label)
                  : completed
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text('Done', style: label),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Opening your result…',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: t.textFaint,
                            ),
                          ),
                        ),
                      ],
                    )
                  : Text('Working', style: label),
            ),
            if (failed)
              TextButton(
                onPressed: widget.onRetry,
                child: const Text('Try again'),
              ),
          ],
        ),
      ),
    );
  }
}

enum _StepState { wait, run, done, failed }

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.label,
    required this.state,
    required this.cardBg,
  });

  final String label;
  final _StepState state;
  final Color cardBg;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final style = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w500,
      color: switch (state) {
        _StepState.done || _StepState.failed => t.text,
        _ => t.textFaint,
      },
    );
    final row = SizedBox(
      height: 38,
      child: Row(
        children: [
          _StepIcon(state: state, cardBg: cardBg),
          const SizedBox(width: 12),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: state == _StepState.run
                  ? ThinkingText(
                      label,
                      style: style,
                      duration: const Duration(milliseconds: 1500),
                    )
                  : Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style,
                    ),
            ),
          ),
        ],
      ),
    );
    if (state != _StepState.run) return row;
    return Semantics(
      container: true,
      liveRegion: true,
      label: '$label in progress',
      excludeSemantics: true,
      child: row,
    );
  }
}

class _StepIcon extends StatefulWidget {
  const _StepIcon({required this.state, required this.cardBg});
  final _StepState state;
  final Color cardBg;

  @override
  State<_StepIcon> createState() => _StepIconState();
}

class _StepIconState extends State<_StepIcon>
    with SingleTickerProviderStateMixin, Repeat {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    syncRepeat(
      const Duration(milliseconds: 700),
      widget.state == _StepState.run,
    );
  }

  @override
  void didUpdateWidget(covariant _StepIcon old) {
    super.didUpdateWidget(old);
    syncRepeat(
      const Duration(milliseconds: 700),
      widget.state == _StepState.run,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final calm = MediaQuery.disableAnimationsOf(context);
    final state = widget.state;
    final mark = t.brightness == Brightness.dark ? t.sceneBase : Colors.white;
    Widget swap(bool on, Widget child, double off) => AnimatedOpacity(
      opacity: on ? 1 : 0,
      duration: calm ? Duration.zero : const Duration(milliseconds: 250),
      curve: const Cubic(.2, .8, .2, 1),
      child: AnimatedScale(
        scale: on ? 1 : off,
        duration: calm ? Duration.zero : const Duration(milliseconds: 500),
        curve: const Cubic(.34, 1.7, .5, 1),
        child: child,
      ),
    );
    return SizedBox(
      width: 21,
      height: 21,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 21,
            height: 21,
            decoration: BoxDecoration(
              color: widget.cardBg,
              shape: BoxShape.circle,
            ),
          ),
          swap(
            state == _StepState.wait,
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: t.textFaint.withValues(alpha: .7),
                  width: 1.5,
                ),
              ),
            ),
            .3,
          ),
          swap(
            state == _StepState.run,
            AnimatedBuilder(
              animation: ctrl,
              builder: (context, child) => Transform.rotate(
                angle: calm ? 0 : ctrl.value * 2 * math.pi,
                child: child,
              ),
              child: CustomPaint(
                size: const Size(17, 17),
                painter: _SpinnerPainter(track: t.selected, head: t.accent),
              ),
            ),
            .4,
          ),
          swap(
            state == _StepState.done,
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: state == _StepState.done ? 1 : 0),
              duration: calm
                  ? Duration.zero
                  : const Duration(milliseconds: 470),
              curve: const Interval(120 / 470, 1, curve: Cubic(.2, .8, .2, 1)),
              builder: (context, value, _) => CustomPaint(
                size: const Size(21, 21),
                painter: _CheckPainter(
                  progress: value,
                  color: t.success,
                  mark: mark,
                ),
              ),
            ),
            .3,
          ),
          swap(
            state == _StepState.failed,
            Container(
              width: 21,
              height: 21,
              decoration: BoxDecoration(
                color: t.danger,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.close, size: 12, color: mark),
            ),
            .3,
          ),
        ],
      ),
    );
  }
}

class _SpinnerPainter extends CustomPainter {
  _SpinnerPainter({required this.track, required this.head});
  final Color track;
  final Color head;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    const radius = 15 / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    canvas.drawArc(
      rect,
      -3 * math.pi / 4,
      math.pi / 2,
      false,
      Paint()
        ..color = head
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_SpinnerPainter old) =>
      old.track != track || old.head != head;
}

class _CheckPainter extends CustomPainter {
  _CheckPainter({
    required this.progress,
    required this.color,
    required this.mark,
  });

  final double progress;
  final Color color;
  final Color mark;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawCircle(
      size.center(Offset.zero),
      size.width / 2,
      Paint()..color = color,
    );
    if (progress <= 0) return;
    canvas.save();
    final offset = (size.width - 12) / 2;
    canvas.translate(offset, offset);
    canvas.scale(12 / 24);
    final metric =
        (Path()
              ..moveTo(6, 12.5)
              ..lineTo(10, 16.5)
              ..lineTo(18, 7.5))
            .computeMetrics()
            .first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * progress),
      Paint()
        ..color = mark
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CheckPainter old) =>
      old.progress != progress || old.color != color || old.mark != mark;
}

class _PulseDot extends StatefulWidget {
  const _PulseDot({
    required this.calm,
    required this.color,
    required this.soft,
  });

  final bool calm;
  final Color color;
  final Color soft;

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot>
    with SingleTickerProviderStateMixin, Repeat {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    syncRepeat(const Duration(milliseconds: 1400), !widget.calm);
  }

  @override
  void didUpdateWidget(covariant _PulseDot old) {
    super.didUpdateWidget(old);
    syncRepeat(const Duration(milliseconds: 1400), !widget.calm);
  }

  @override
  Widget build(BuildContext context) {
    final dot = Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
    );
    if (widget.calm) return dot;
    return AnimatedBuilder(
      animation: ctrl,
      builder: (context, child) {
        final v = Curves.easeOut.transform(ctrl.value);
        return Stack(
          alignment: Alignment.center,
          children: [
            Opacity(
              opacity: 1 - v,
              child: Transform.scale(
                scale: 1 + 2 * v,
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: widget.soft,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
            child!,
          ],
        );
      },
      child: dot,
    );
  }
}
