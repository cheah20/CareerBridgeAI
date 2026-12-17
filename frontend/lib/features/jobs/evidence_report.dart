import 'package:flutter/material.dart';

import '../../app/theme/glass_tokens.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/list_parts.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/record_widgets.dart';
import 'job_widgets.dart';

const _levels = [
  ('verified', 'Verified', 'Checked against an outside source.'),
  ('documented', 'Documented', 'Shown in a document, such as a resume line.'),
  (
    'self_reported',
    'Self-reported',
    'Listed, but no project or work is shown.',
  ),
  (
    'hypothetical',
    'Hypothetical',
    'Only something the candidate could do, not something they did.',
  ),
  ('missing', 'Missing', 'Not found in the resume or profile.'),
];

// the report as the assistant prepared it: match bar, counts, then each skill's proof
class EvidenceReport extends StatelessWidget {
  const EvidenceReport({super.key, required this.report});
  final Map report;

  @override
  Widget build(BuildContext context) {
    final skills = (report['skills'] as List? ?? []).cast<Map>();
    final missing = skills
        .where((s) => s['evidence_level'] == 'missing')
        .toList();
    final match = report['match'] as int?;
    int count(List<String> keys) =>
        skills.where((s) => keys.contains(s['evidence_level'])).length;
    final reply = report['candidate_reply'] as Map?;
    final link = (report['private'] as Map?)?['link'];
    final t = GlassTokens.of(context);
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHeader(title: 'Evidence report', trailing: '${report['job'] ?? ''}'),
          Wrap(
            spacing: Gaps.card,
            runSpacing: Gaps.card,
            children: [
              _SummaryCard(
                label: 'Overall match',
                value: match == null ? 'Not available' : '$match%',
                bar: match == null ? null : match / 100,
                color: match == null
                    ? t.textSub
                    : match >= 80
                    ? t.success
                    : match >= 60
                    ? t.warning
                    : t.danger,
              ),
              _SummaryCard(
                label: 'Strong',
                value: '${count(['verified', 'documented'])}',
                color: t.success,
              ),
              _SummaryCard(
                label: 'Partial',
                value: '${count(['self_reported', 'hypothetical'])}',
                color: t.warning,
              ),
              _SummaryCard(
                label: 'Missing',
                value: '${count(['missing'])}',
                color: t.danger,
              ),
            ],
          ),
          const SizedBox(height: Gaps.card),
          ReviewDataTable(
            headings: const [
              'Skill',
              'Evidence level',
              'Proof from the resume',
              'Where it was found',
            ],
            total: skills.length,
            rows: [
              for (final s in skills)
                [
                  Text('${s['skill']}'),
                  StatusChip(label: levelLabel('${s['evidence_level']}')),
                  SizedBox(
                    width: 240,
                    child: s['proof'] == null && s['related'] is Map
                        ? CloseMatchNote(related: s['related'])
                        : Text('${s['proof'] ?? 'No proof found'}'),
                  ),
                  SizedBox(
                    width: 160,
                    child: Text(evidenceSource(s) ?? 'Not found'),
                  ),
                ],
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 16,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'Evidence levels:',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              for (final (key, label, note) in _levels)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    StatusChip(label: label),
                    const SizedBox(width: 6),
                    Flexible(child: Text(note, key: ValueKey('legend-$key'))),
                  ],
                ),
              if (skills.any((s) => s['related'] is Map))
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Missing - close match:'),
                    SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'A line that may show the skill in other words. Not counted.',
                        key: ValueKey('legend-close'),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: Gaps.card),
          const Text(
            'What is missing',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const Text(
            'Skills the job asks for that were not found in the resume or profile.',
          ),
          const SizedBox(height: 6),
          if (missing.isEmpty)
            const Text('Nothing missing: every required skill has some evidence.')
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in missing)
                  Chip(
                    key: ValueKey('missing-${s['skill']}'),
                    label: Text('${s['skill']}'),
                  ),
              ],
            ),
          if ('${report['summary'] ?? ''}'.isNotEmpty) ...[
            const SizedBox(height: Gaps.card),
            Text('${report['summary']}'),
          ],
          if (reply != null) ...[
            const SizedBox(height: Gaps.card),
            const Text(
              "Candidate's answer",
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            SelectableText('${reply['reply'] ?? ''}'),
            if (link != null) SelectableText('Link shared: $link'),
          ],
          if (report['note'] != null) ...[
            const SizedBox(height: Gaps.card),
            Text('${report['note']}'),
          ],
        ],
      ),
    );
  }
}

String levelLabel(String level) =>
    _levels.where((l) => l.$1 == level).firstOrNull?.$2 ?? fieldLabel(level);

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.label,
    required this.value,
    required this.color,
    this.bar,
  });
  final String label;
  final String value;
  final Color color;
  final double? bar;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 200,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: GlassTokens.of(context).row,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label),
            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
            if (bar != null) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: bar,
                minHeight: 8,
                color: color,
                borderRadius: BorderRadius.circular(999),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
