import 'package:flutter/material.dart';

import '../../app/theme/glass_tokens.dart';
import '../../app/theme/status_palette.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/page_parts.dart';

/// The AI match score for one applicant, split into the skills shown and the skills missing.
class MatchBreakdown extends StatelessWidget {
  const MatchBreakdown({super.key, required this.match, required this.skills});

  final int? match;
  final List skills;

  static const _shown = {'documented', 'verified', 'self_reported'};

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final shown = [
      for (final s in skills)
        if (_shown.contains(s['evidence_level'])) '${s['skill']}',
    ];
    final missing = [
      for (final s in skills)
        if (!_shown.contains(s['evidence_level'])) '${s['skill']}',
    ];
    final band = match == null
        ? null
        : match! >= 75
        ? ('Strong match', StatusPalette.success)
        : match! >= 40
        ? ('Partial match', StatusPalette.warning)
        : ('Weak match', StatusPalette.danger);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CardHeader(
          title: 'AI Match Breakdown',
          status: band == null ? null : _Pill(band.$1, band.$2),
        ),
        if (match == null)
          const Text(
            'No match score yet: this applicant has no readable resume.',
          )
        else
          Row(
            children: [
              ScoreRing(score: match!, size: 96),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  '${shown.length} of ${skills.length} required skills have evidence in the resume or profile.',
                ),
              ),
            ],
          ),
        if (shown.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Matching skills',
            style: TextStyle(color: t.text, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [for (final s in shown) _Pill(s, StatusPalette.success)],
          ),
        ],
        if (missing.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Missing skills',
            style: TextStyle(color: t.text, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [for (final s in missing) _Pill(s, StatusPalette.danger)],
          ),
        ],
        const SizedBox(height: 12),
        Text(
          'Decision support only · the recruiter decides.',
          style: TextStyle(color: t.textSub, fontSize: 12),
        ),
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.label, this.pair);

  final String label;
  final (Color, Color) pair;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: pair.$1,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      label,
      style: TextStyle(
        color: pair.$2,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}
