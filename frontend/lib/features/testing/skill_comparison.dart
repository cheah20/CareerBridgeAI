import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/glass_tokens.dart';
import '../../core/widgets/glass.dart';

Map? topMissingSkill(Iterable<Map> skills) {
  Map? top;
  for (final skill in skills) {
    if (skill['found'] != null) continue;
    final gain = skill['gain'] as num?;
    final best = top?['gain'] as num?;
    if (top == null || (gain != null && (best == null || gain > best))) {
      top = skill;
    }
  }
  return top;
}

class SkillComparison extends StatefulWidget {
  const SkillComparison({
    super.key,
    required this.skills,
    required this.onPlan,
  });

  final List<Map<String, dynamic>> skills;
  final VoidCallback onPlan;

  @override
  State<SkillComparison> createState() => _SkillComparisonState();
}

class _SkillComparisonState extends State<SkillComparison> {
  bool _gapsOnly = false;

  @override
  Widget build(BuildContext context) {
    final skills = widget.skills;
    if (skills.isEmpty) return const Text('This role has no listed skills.');

    final theme = Theme.of(context).textTheme;
    final tokens = GlassTokens.of(context);
    final answered = skills.where((skill) => skill['found'] != null).length;
    final visible = skills.where(
      (skill) => !_gapsOnly || skill['found'] != 'work',
    );
    final top = topMissingSkill(skills);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SkillGapTokens.sectionGap,
      children: [
        Text(
          '$answered of ${skills.length} asks are answered; the empty slots on the right are your gap.',
        ),
        Wrap(
          spacing: SkillGapTokens.gap,
          runSpacing: SkillGapTokens.gap,
          children: [
            if (top != null)
              FilledButton(
                onPressed: widget.onPlan,
                child: Text('Plan to learn ${top['name']}'),
              ),
            FilterChip(
              label: const Text('Show gaps only'),
              selected: _gapsOnly,
              onSelected: (value) => setState(() => _gapsOnly = value),
            ),
          ],
        ),
        GlassCard(
          padding: EdgeInsets.zero,
          child: Table(
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            border: TableBorder(
              horizontalInside: BorderSide(color: tokens.cardEdge),
              verticalInside: BorderSide(color: tokens.cardEdge),
            ),
            children: [
              TableRow(
                decoration: BoxDecoration(color: tokens.row),
                children: [
                  for (final heading in [
                    'The job asks for',
                    'Your resume shows',
                  ])
                    Padding(
                      padding: SkillGapTokens.cellPadding,
                      child: Text(heading, style: theme.titleSmall),
                    ),
                ],
              ),
              if (visible.isEmpty)
                const TableRow(
                  children: [
                    Padding(
                      padding: SkillGapTokens.cellPadding,
                      child: Text('No gaps to show.'),
                    ),
                    SizedBox.shrink(),
                  ],
                ),
              for (final skill in visible)
                TableRow(
                  key: ValueKey('comparison-${skill['name']}'),
                  children: [
                    Padding(
                      padding: SkillGapTokens.rowPadding,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: SkillGapTokens.gap,
                        children: [
                          Text(
                            '${skill['name']}',
                            style: theme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            [
                              skill['core'] == true ? 'Core' : 'Bonus',
                              if (skill['share'] != null)
                                '${skill['share']}% of ads',
                            ].join(', '),
                            style: theme.bodyMedium?.copyWith(fontSize: 14),
                          ),
                          if (skill['share'] case final num share)
                            SkillDemandBar(share: share),
                        ],
                      ),
                    ),
                    Padding(
                      padding: SkillGapTokens.rowPadding,
                      child: _Proof(skill: skill),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Proof extends StatelessWidget {
  const _Proof({required this.skill});
  final Map skill;

  @override
  Widget build(BuildContext context) {
    final found = skill['found'];
    final evidence = skill['evidence'] as Map?;
    final slot = SkillProofSlot(
      found: found,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: SkillGapTokens.gap,
        children: [
          Text(switch (found) {
            'work' => 'Used at work',
            'listed' => 'Listed only, never shown in use',
            _ => 'Nothing yet',
          }, style: const TextStyle(fontWeight: FontWeight.w700)),
          if (found != null && evidence != null)
            Text('${evidence['where']}: ${evidence['text']}'),
          if (found == null && skill['gain'] != null)
            Text('Showing it would add ${skill['gain']} points.'),
        ],
      ),
    );
    if (found != null) return slot;
    return Row(
      spacing: SkillGapTokens.gap,
      children: [
        Expanded(child: slot),
        OutlinedButton(
          onPressed: () => context.push('/seeker/resume'),
          child: const Text('Add proof'),
        ),
      ],
    );
  }
}

class SkillDemandBar extends StatelessWidget {
  const SkillDemandBar({super.key, required this.share});
  final num share;

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    return LinearProgressIndicator(
      value: (share / 100).clamp(0.0, 1.0).toDouble(),
      minHeight: SkillGapTokens.barHeight,
      borderRadius: SkillGapTokens.radius,
      color: tokens.accent,
      backgroundColor: tokens.row,
    );
  }
}

class SkillProofSlot extends StatelessWidget {
  const SkillProofSlot({
    super.key,
    required this.found,
    required this.child,
    this.compact = false,
    this.height,
    this.radius = SkillGapTokens.radius,
  });

  final Object? found;
  final Widget child;
  final bool compact;
  final double? height;
  final BorderRadius radius;

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final color = switch (found) {
      'work' => tokens.success,
      'listed' => tokens.accent,
      _ => tokens.warning,
    };
    final body = DecoratedBox(
      decoration: BoxDecoration(
        color: switch (found) {
          'work' => tokens.successSoft,
          'listed' => compact ? null : tokens.selected,
          _ => null,
        },
        borderRadius: radius,
        border: found == 'listed' ? Border.all(color: color) : null,
      ),
      child: Container(
        height: height,
        padding: height != null
            ? const EdgeInsets.symmetric(horizontal: 10)
            : compact
            ? SkillGapTokens.compactPadding
            : SkillGapTokens.slotPadding,
        child: DefaultTextStyle.merge(
          style: TextStyle(color: compact ? color : tokens.text),
          child: height == null
              ? child
              : Align(
                  alignment: Alignment.centerLeft,
                  widthFactor: 1,
                  child: child,
                ),
        ),
      ),
    );
    if (found != null) return body;
    return CustomPaint(painter: _DashedOutline(color, radius), child: body);
  }
}

class _DashedOutline extends CustomPainter {
  const _DashedOutline(this.color, this.radius);

  final BorderRadius radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = SkillGapTokens.outlineWidth;
    final path = Path()
      ..addRRect(
        radius.toRRect(
          (Offset.zero & size).deflate(SkillGapTokens.outlineWidth / 2),
        ),
      );
    for (final metric in path.computeMetrics()) {
      for (
        double start = 0;
        start < metric.length;
        start += SkillGapTokens.dash * 2
      ) {
        canvas.drawPath(
          metric.extractPath(
            start,
            (start + SkillGapTokens.dash).clamp(0.0, metric.length).toDouble(),
          ),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_DashedOutline oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}
