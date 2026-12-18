part of 'assessment_view.dart';

extension _AssessmentPieces on _AssessmentViewState {
  Widget _bullet(String text) {
    final t = GlassTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        '•  $text',
        style: TextStyle(fontSize: 15, height: 1.5, color: t.textSub),
      ),
    );
  }
}

// Build shared result pieces

class _Band {
  const _Band(this.name, this.headline, this.color);
  final String name;
  final String headline;
  final Color color;

  static _Band of(int score, GlassTokens t) {
    if (score >= 80) {
      return _Band('Strong match', 'You are a strong match', t.success);
    }
    if (score >= 65) {
      return _Band('Good match', 'You are a good match', t.accent);
    }
    if (score >= 45) {
      return _Band('Partial match', 'You are part of the way there', t.warning);
    }
    return _Band('Low match', 'This role is a stretch for now', t.danger);
  }
}

const _partColors = {
  'skills': StatusPalette.linkText,
  'experience': StatusPalette.experienceChart,
  'education': StatusPalette.educationChart,
};
const _partLabels = {
  'skills': 'Skills',
  'experience': 'Experience',
  'education': 'Education',
};

// Points each part adds to the total score.
int _points(Map<String, dynamic> part) {
  final s = part['score'] as num?;
  return s == null ? 0 : (s * (part['weight'] as num) * 100).round();
}

class _StackBar extends StatelessWidget {
  const _StackBar({required this.parts});
  final Map<String, dynamic> parts;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final pts = {
      for (final k in _partColors.keys)
        k: _points((parts[k] as Map).cast<String, dynamic>()),
    };
    final rest = math.max(0, 100 - pts.values.fold(0, (a, b) => a + b)).toInt();
    return SizedBox(
      height: 12,
      child: Row(
        children: [
          for (final e in pts.entries)
            if (e.value > 0)
              Expanded(flex: e.value, child: _seg(_partColors[e.key]!)),
          if (rest > 0) Expanded(flex: rest, child: _seg(t.cardEdge)),
        ],
      ),
    );
  }

  Widget _seg(Color c) => Container(
    margin: const EdgeInsets.only(right: 3),
    decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(4)),
  );
}

class _PartSummary extends StatelessWidget {
  const _PartSummary({required this.name, required this.part});
  final String name;
  final Map<String, dynamic> part;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final reasons = (part['reasons'] as List? ?? const [])
        .map((e) => '$e')
        .toList();
    final counted = part['score'] != null;
    final max = ((part['weight'] as num) * 100).round();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          margin: const EdgeInsets.only(top: 6),
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: counted ? _partColors[name] : t.cardEdge,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: _partLabels[name],
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: t.text,
                      ),
                    ),
                    TextSpan(
                      text: counted
                          ? '   ${_points(part)} of $max'
                          : '   Not counted',
                      style: TextStyle(
                        fontSize: 15,
                        color: t.textSub,
                        fontStyle: counted ? null : FontStyle.italic,
                      ),
                    ),
                  ],
                ),
              ),
              if (reasons.isNotEmpty)
                Text(
                  reasons.first,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.45,
                    color: t.textSub,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Segmented extends StatelessWidget {
  const _Segmented({
    required this.options,
    required this.selected,
    required this.onSelect,
    required this.keyPrefix,
  });
  final Map<String, String> options;
  final String selected;
  final ValueChanged<String> onSelect;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: t.row,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: t.cardEdge),
      ),
      child: Wrap(
        spacing: 2,
        children: [
          for (final e in options.entries)
            Material(
              color: e.key == selected ? t.card : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              elevation: e.key == selected ? 1 : 0,
              child: InkWell(
                key: Key('$keyPrefix-${e.key}'),
                borderRadius: BorderRadius.circular(9),
                onTap: () => onSelect(e.key),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  child: Text(
                    e.value,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: e.key == selected ? t.text : t.textSub,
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

class _Pill extends StatelessWidget {
  const _Pill(this.label, this.color, {this.filled = false});
  final String label;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: filled ? t.row : color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _Head extends StatelessWidget {
  const _Head({required this.title, this.trailing, this.big});
  final String title;
  final String? trailing;
  final String? big;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.end,
      spacing: 12,
      runSpacing: 4,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w600,
            color: t.text,
          ),
        ),
        if (big != null)
          Text(
            big!,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: t.text,
            ),
          ),
        if (trailing != null)
          Text(trailing!, style: TextStyle(fontSize: 14, color: t.textSub)),
      ],
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: t.text,
        ),
      ),
    );
  }
}

class _TimelineItem extends StatelessWidget {
  const _TimelineItem({
    required this.title,
    required this.detail,
    this.faded = false,
  });
  final String title;
  final String detail;
  final bool faded;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.only(left: 14),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(
            color: faded ? t.cardEdge : _partColors['experience']!,
            width: 3,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: t.text,
            ),
          ),
          Text(detail, style: TextStyle(fontSize: 14, color: t.textSub)),
        ],
      ),
    );
  }
}

// Side-by-side columns on wide screens, stacked on narrow ones.
class _Columns extends StatelessWidget {
  const _Columns({required this.wide, required this.children, this.gap = 20});
  final bool wide;
  final List<Widget> children;
  final double gap;

  @override
  Widget build(BuildContext context) {
    if (!wide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) SizedBox(height: gap),
            children[i],
          ],
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) SizedBox(width: gap),
          Expanded(child: children[i]),
        ],
      ],
    );
  }
}

// Two cards in a row with equal height, stacked on narrow screens.
class _PairRow extends StatelessWidget {
  const _PairRow({
    required this.wide,
    required this.left,
    required this.right,
    this.leftFlex = 1,
    this.rightFlex = 1,
    this.stretch = true,
  });
  final bool wide;
  final Widget left;
  final Widget right;
  final int leftFlex;
  final int rightFlex;
  final bool stretch;

  @override
  Widget build(BuildContext context) {
    if (!wide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [left, const SizedBox(height: 20), right],
      );
    }
    final row = Row(
      crossAxisAlignment: stretch
          ? CrossAxisAlignment.stretch
          : CrossAxisAlignment.start,
      children: [
        Expanded(flex: leftFlex, child: left),
        const SizedBox(width: 20),
        Expanded(flex: rightFlex, child: right),
      ],
    );
    return stretch ? IntrinsicHeight(child: row) : row;
  }
}

class _HistoryPainter extends CustomPainter {
  _HistoryPainter({
    required this.scores,
    required this.labels,
    required this.preview,
    required this.tokens,
  });
  final List<int> scores;
  final List<String> labels;
  final int? preview;
  final GlassTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 34.0, right = 16.0, top = 18.0, bottom = 26.0;
    final all = [...scores, ?preview];
    final lo = (math.min(50, all.reduce(math.min)) ~/ 10 * 10).toDouble();
    double x(int i) =>
        left + i * (size.width - left - right) / math.max(1, all.length - 1);
    double y(num s) =>
        top + (100 - s) * (size.height - top - bottom) / (100 - lo);
    final grid = Paint()..color = tokens.cardEdge;
    final style = TextStyle(
      fontSize: 12,
      color: tokens.textSub,
      fontFamily: appFont,
    );

    void label(String text, Offset at, {TextStyle? s, bool center = true}) {
      final tp = TextPainter(
        text: TextSpan(text: text, style: s ?? style),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        at - Offset(center ? tp.width / 2 : tp.width, tp.height / 2),
      );
    }

    for (final g in [lo, 65.0, 80.0, 100.0]) {
      if (g < lo) continue;
      if (g == 80) {
        final dash = Paint()
          ..color = tokens.success
          ..strokeWidth = 1.2;
        for (var dx = left; dx < size.width - right; dx += 9) {
          canvas.drawLine(
            Offset(dx, y(g)),
            Offset(math.min(dx + 5, size.width - right), y(g)),
            dash,
          );
        }
        label(
          'Strong',
          Offset(size.width - right - 20, y(g) - 9),
          s: style.copyWith(color: tokens.success),
        );
      } else {
        canvas.drawLine(
          Offset(left, y(g)),
          Offset(size.width - right, y(g)),
          grid,
        );
      }
      label(g.round().toString(), Offset(left - 6, y(g)), center: false);
    }
    final line = Paint()
      ..color = tokens.accent
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    final path = Path()..moveTo(x(0), y(scores.first));
    for (var i = 1; i < scores.length; i++) {
      path.lineTo(x(i), y(scores[i]));
    }
    canvas.drawPath(path, line);
    if (preview != null) {
      final a = scores.length - 1;
      canvas.drawLine(
        Offset(x(a), y(scores[a])),
        Offset(x(a + 1), y(preview!)),
        line..color = tokens.warning,
      );
    }
    for (var i = 0; i < all.length; i++) {
      final ghost = preview != null && i == all.length - 1;
      final c = ghost ? tokens.warning : tokens.accent;
      canvas.drawCircle(
        Offset(x(i), y(all[i])),
        5,
        Paint()..color = ghost ? tokens.card : c,
      );
      canvas.drawCircle(
        Offset(x(i), y(all[i])),
        5,
        Paint()
          ..color = c
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
      label(
        '${all[i]}',
        Offset(x(i), y(all[i]) - 14),
        s: style.copyWith(color: tokens.text, fontWeight: FontWeight.w600),
      );
      label(ghost ? 'Preview' : labels[i], Offset(x(i), size.height - 8));
    }
  }

  @override
  bool shouldRepaint(_HistoryPainter old) =>
      old.scores != scores || old.preview != preview || old.tokens != tokens;
}
