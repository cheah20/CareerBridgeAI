import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/glass_tokens.dart';
import '../../app/theme/status_palette.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/list_parts.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/record_widgets.dart';
import '../jobs/jobs_api.dart';
import '../recruiter/recruiter_parts.dart';

// same order and wording as the backend rows, so the page can show "waiting" before a run
const _checks = [
  ('api', 'API health', 'API'),
  ('database', 'Database', 'API'),
  ('model', 'Deployed ML model', 'AI'),
  ('deepseek', 'DeepSeek reachable', 'AI'),
  ('jooble', 'Jooble key configured', 'API'),
  ('ocr', 'OCR available', 'AI'),
];

class SystemCheckPage extends ConsumerStatefulWidget {
  const SystemCheckPage({super.key});

  @override
  ConsumerState<SystemCheckPage> createState() => _SystemCheckState();
}

class _SystemCheckState extends ConsumerState<SystemCheckPage> {
  Map<String, Map> results = {};
  bool busy = false;
  bool ran = false;
  String? error;

  Future<void> run() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final rows =
          await ref.read(jobsApiProvider).call('/admin/system-check') as List;
      if (!mounted) return;
      setState(() {
        results = {for (final row in rows) '${row['key']}': row as Map};
        ran = true;
      });
    } catch (err) {
      if (mounted) setState(() => error = errorText(err));
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final passed = results.values.where((r) => r['status'] == 'pass').length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          kicker: 'Admin',
          title: 'API & AI check',
          subtitle:
              'Read-only tests of the backend and the AI services. Nothing is saved and no paid model call is made.',
          trailing: AvailableAction(
            label: 'Run all checks',
            primary: true,
            onPressed: busy ? null : run,
          ),
        ),
        if (busy) const LinearProgressIndicator(),
        if (error != null) ...[
          Text(error!),
          TextButton(
            onPressed: busy ? null : run,
            child: const Text('Try again'),
          ),
        ],
        if (ran && !busy)
          Padding(
            padding: const EdgeInsets.only(bottom: Gaps.card),
            child: Text(
              '$passed / ${_checks.length} passed',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: passed == _checks.length
                    ? StatusPalette.successText
                    : StatusPalette.dangerText,
              ),
            ),
          ),
        for (final (key, label, tag) in _checks)
          Padding(
            padding: const EdgeInsets.only(bottom: Gaps.card),
            child: GlassCard(
              child: _CheckRow(
                label: label,
                tag: tag,
                result: results[key],
                muted: t.textSub,
              ),
            ),
          ),
      ],
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({
    required this.label,
    required this.tag,
    required this.result,
    required this.muted,
  });
  final String label;
  final String tag;
  final Map? result;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final status = result?['status'];
    final text = '${result?['error'] ?? result?['detail'] ?? ''}';
    final (icon, color) = switch (status) {
      'pass' => (Icons.check_circle_outline, StatusPalette.successText),
      'fail' => (Icons.cancel_outlined, StatusPalette.dangerText),
      _ => (Icons.hourglass_empty, muted),
    };
    final head = Row(
      children: [
        Icon(icon, color: color),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(width: 8),
        Text(tag, style: TextStyle(fontSize: 12, color: muted)),
        const Spacer(),
        StatusChip(
          label: switch (status) {
            'pass' => 'Passed',
            'fail' => 'Failed',
            _ => 'Waiting',
          },
        ),
      ],
    );
    if (text.isEmpty) return head;
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: head,
        childrenPadding: const EdgeInsets.only(left: 36, bottom: 8),
        expandedAlignment: Alignment.centerLeft,
        children: [SelectableText(text)],
      ),
    );
  }
}
