part of 'applicant_board.dart';

Widget _cardContent(
  BuildContext context,
  Map row, {
  List<String> moves = const [],
  ValueChanged<String>? onMove,
}) {
  final t = GlassTokens.of(context);
  final name = _name(row);
  final done = '${row['status']}' == 'hired';
  final match = row['match'];
  final id = _id(row);
  final checkColor = t.brightness == .dark ? t.sceneBase : Colors.white;
  return Stack(
    fit: StackFit.passthrough,
    children: [
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ExcludeSemantics(
                  child: Text(
                    name,
                    maxLines: 3,
                    overflow: .ellipsis,
                    style: _bold(13.5, done ? t.textFaint : t.text, 1.35)
                        .copyWith(
                          decoration: done ? TextDecoration.lineThrough : null,
                          decorationColor: t.textFaint,
                          decorationThickness: 1.5,
                        ),
                  ),
                ),
              ),
              if (moves.isNotEmpty && onMove != null)
                PopupMenuButton<String>(
                  key: ValueKey('board-menu-$id'),
                  tooltip: 'Move applicant',
                  padding: EdgeInsets.zero,
                  iconSize: 14,
                  constraints: _menuBox,
                  icon: Icon(Icons.more_vert, color: t.textSub),
                  onSelected: onMove,
                  itemBuilder: (_) => [
                    for (final next in moves)
                      PopupMenuItem(value: next, child: Text(fieldLabel(next))),
                  ],
                ),
            ],
          ),
          if (match != null) ...[
            const SizedBox(height: 6),
            ExcludeSemantics(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: FiqzPalette.brand,
                  borderRadius: _pillRadius,
                ),
                child: Text(
                  'AI Match $match%',
                  style: _bold(11.5, FiqzPalette.onBrand),
                ),
              ),
            ),
          ],
        ],
      ),
      if (done)
        Positioned(
          right: 7,
          bottom: 7,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: _dur(MediaQuery.disableAnimationsOf(context), 350),
            curve: _popCurve,
            builder: (context, v, child) =>
                Transform.scale(scale: v, child: child),
            child: Container(
              width: 16,
              height: 16,
              decoration: BoxDecoration(color: t.success, shape: .circle),
              child: Icon(Icons.check, size: 11, color: checkColor),
            ),
          ),
        ),
    ],
  );
}

class _DashedPainter extends CustomPainter {
  _DashedPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(Offset.zero & size, _cardRound));
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 8) {
        canvas.drawPath(m.extractPath(d, (d + 5).clamp(0, m.length)), p);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedPainter old) => old.color != color;
}

class _CountBadge extends StatefulWidget {
  const _CountBadge({required this.value, required this.pop});
  final int value;
  final bool pop;

  @override
  State<_CountBadge> createState() => _CountBadgeState();
}

class _CountBadgeState extends State<_CountBadge>
    with SingleTickerProviderStateMixin {
  late final _ctrl = AnimationController(vsync: this, duration: _popTime);
  late final _pop = TweenSequence<double>([
    for (final (a, b, w) in [(1.0, 1.35, 40.0), (1.35, 1.0, 60.0)])
      TweenSequenceItem(
        tween: Tween(begin: a, end: b).chain(CurveTween(curve: _popCurve)),
        weight: w,
      ),
  ]);
  late final _scale = _ctrl.drive(_pop);

  @override
  void didUpdateWidget(covariant _CountBadge old) {
    super.didUpdateWidget(old);
    if (widget.pop &&
        (!old.pop || old.value != widget.value) &&
        !MediaQuery.disableAnimationsOf(context)) {
      _ctrl.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return ScaleTransition(
      scale: _scale,
      child: Container(
        constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: t.card, borderRadius: _badgeRadius),
        child: Text(
          '${widget.value}',
          style: _bold(
            11,
            t.textSub,
            16 / 11,
          ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
        ),
      ),
    );
  }
}
