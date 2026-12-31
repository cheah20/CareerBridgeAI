import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/glass_tokens.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/list_parts.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/pill_tabs.dart';
import '../../core/widgets/record_widgets.dart';
import '../jobs/job_report.dart';
import '../jobs/jobs_api.dart';
import '../jobs/record_form.dart';
import '../recruiter/recruiter_parts.dart';

class ReportedJobsPage extends ConsumerStatefulWidget {
  const ReportedJobsPage({super.key});

  @override
  ConsumerState<ReportedJobsPage> createState() => _ReportedJobsState();
}

class _ReportedJobsState extends ConsumerState<ReportedJobsPage> {
  String view = 'open';
  List<Map> rows = [];
  bool busy = true;
  String? error;
  String? notice;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data =
          await ref.read(jobsApiProvider).call('/admin/job-reports?view=$view')
              as List;
      if (mounted) setState(() => rows = data.cast<Map>());
    } catch (err) {
      if (mounted) setState(() => error = errorText(err));
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> act(Map job, String action, String title, String label) async {
    final body = await editRecord(
      context,
      title,
      {'note': ''},
      requiredFields: {'note'},
      labels: {'note': label},
    );
    if (body == null || !mounted) return;
    setState(() => busy = true);
    try {
      await ref
          .read(jobsApiProvider)
          .call('/admin/jobs/${job['id']}/$action', method: 'POST', body: body);
      notice = switch (action) {
        'take-down' =>
          '${job['title']} was taken down. The company was told why.',
        'restore' => '${job['title']} is open to job seekers again.',
        _ => 'Reports for ${job['title']} were dismissed.',
      };
      await load();
    } catch (err) {
      if (mounted) {
        setState(() {
          error = errorText(err);
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeader(
          kicker: 'Reviews',
          title: 'Reported jobs',
          subtitle: 'Jobs that job seekers reported. The AI check ranks the riskiest first; you make the decision.',
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: PillTabs<String>(
            tabs: const {'open': 'Open reports', 'taken_down': 'Taken down'},
            value: view,
            onChanged: (v) {
              setState(() {
                view = v;
                notice = null;
              });
              load();
            },
          ),
        ),
        const SizedBox(height: Gaps.card),
        if (busy) const LinearProgressIndicator(),
        if (notice != null) Text(notice!),
        if (error != null) ...[
          Text(error!),
          TextButton(onPressed: load, child: const Text('Try again')),
        ],
        if (!busy && error == null && rows.isEmpty)
          Text(
            view == 'open'
                ? 'No open reports. Nice and quiet.'
                : 'No jobs are taken down.',
          ),
        for (final row in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: Gaps.card),
            child: GlassCard(
              child: view == 'open'
                  ? _OpenReport(
                      row: row,
                      takeDown: busy
                          ? null
                          : () => act(
                              row,
                              'take-down',
                              'Take down ${row['title']}',
                              'Reason for the company (at least 10 characters)',
                            ),
                      dismiss: busy
                          ? null
                          : () => act(
                              row,
                              'dismiss-reports',
                              'Dismiss reports',
                              'Why the job is fine (at least 10 characters)',
                            ),
                    )
                  : _TakenDown(
                      row: row,
                      restore: busy
                          ? null
                          : () => act(
                              row,
                              'restore',
                              'Restore ${row['title']}',
                              'Why it can go back up (at least 10 characters)',
                            ),
                    ),
            ),
          ),
      ],
    );
  }
}

class _OpenReport extends StatelessWidget {
  const _OpenReport({required this.row, this.takeDown, this.dismiss});
  final Map row;
  final VoidCallback? takeDown;
  final VoidCallback? dismiss;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final risk = '${row['risk']}';
    final color = switch (risk) {
      'high' => t.danger,
      'medium' => t.warning,
      _ => t.success,
    };
    final reasons = (row['reasons'] as Map? ?? {}).entries;
    final count = row['report_count'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${row['title']} · ${row['company_name'] ?? 'Company'}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            Container(
              key: Key('risk-${row['id']}'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: color.withValues(alpha: .14),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                '${risk[0].toUpperCase()}${risk.substring(1)} risk',
                style: TextStyle(color: color, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          '$count ${count == 1 ? 'report' : 'reports'}',
          style: TextStyle(color: t.textSub),
        ),
        for (final r in reasons)
          Text('• ${reportReasons[r.key] ?? r.key} (${r.value})'),
        for (final note in (row['notes'] as List? ?? []))
          Text('“$note”', style: TextStyle(color: t.textSub)),
        if ((row['signals'] as List? ?? []).isNotEmpty) ...[
          const SizedBox(height: 6),
          const Text(
            'AI check found:',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          for (final s in row['signals'] as List) Text('• $s'),
        ],
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          children: [
            AvailableAction(
              label: 'Take down',
              destructive: true,
              onPressed: takeDown,
            ),
            AvailableAction(label: 'Dismiss reports', onPressed: dismiss),
          ],
        ),
      ],
    );
  }
}

class _TakenDown extends StatelessWidget {
  const _TakenDown({required this.row, this.restore});
  final Map row;
  final VoidCallback? restore;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final at = DateTime.tryParse('${row['taken_down_at']}')?.toLocal();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${row['title']} · ${row['company_name'] ?? 'Company'}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        if (at != null)
          Text(
            'Taken down ${at.day}/${at.month}/${at.year}',
            style: TextStyle(color: t.textSub),
          ),
        Text('Reason: ${row['review_note'] ?? 'Not given'}'),
        const SizedBox(height: 10),
        AvailableAction(label: 'Restore', onPressed: restore),
      ],
    );
  }
}
