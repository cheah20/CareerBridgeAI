import 'package:flutter/material.dart';

import '../../core/widgets/redesign_parts.dart';

import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/page_parts.dart';
import '../../core/widgets/list_parts.dart';
import '../seeker/fathiyah_parts.dart';
import 'jobs_api.dart';
import 'job_widgets.dart';

class ApplicationsPage extends ConsumerStatefulWidget {
  const ApplicationsPage({super.key});
  @override
  ConsumerState<ApplicationsPage> createState() => _ApplicationsState();
}

class _ApplicationsState extends ConsumerState<ApplicationsPage> {
  List rows = [];
  List history = [];
  List requests = [];
  Map? selected;
  String? error;
  bool busy = true;
  int offset = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(load);
  }

  Future<void> act(Future<void> Function() action) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Applications are unavailable. Please try again.',
        );
      }
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> load() => act(() async {
    final data = await ref
        .read(jobsApiProvider)
        .call('/seeker/applications?offset=$offset');
    if (mounted) setState(() => rows = data as List);
  });

  Future<void> open(Map row) => act(() async {
    final api = ref.read(jobsApiProvider);
    final id = row['id'];
    final current = await api.call('/seeker/applications/$id') as Map;
    final changes = await api.all('/seeker/applications/$id/history');
    final questions = await api.all('/seeker/applications/$id/requests');
    if (mounted) {
      setState(() {
        selected = current;
        history = changes;
        requests = questions;
      });
    }
  });

  Future<void> reply(Map request) async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _EvidenceReplyDialog(draft: '${request['draft']}'),
    );
    if (text == null || !mounted) return;
    await act(() async {
      await ref
          .read(jobsApiProvider)
          .call(
            '/seeker/applications/${selected!['id']}/requests/${request['id']}/reply',
            method: 'POST',
            body: {'response': text},
          );
      final data = await ref
          .read(jobsApiProvider)
          .all('/seeker/applications/${selected!['id']}/requests');
      if (mounted) setState(() => requests = data);
    });
  }

  bool canWithdraw(Map row) =>
      !['withdrawn', 'rejected', 'hired'].contains(row['status']);

  Future<void> withdraw(Map row) async {
    if (busy ||
        !await confirmJobAction(
          context,
          'Withdraw application?',
          'This withdraws your application from this job.',
        )) {
      return;
    }
    if (!mounted || busy) return;
    await act(() async {
      final data =
          await ref
                  .read(jobsApiProvider)
                  .call(
                    '/seeker/applications/${row['id']}/withdraw',
                    method: 'POST',
                  )
              as Map;
      if (!mounted) return;
      final updated = {
        ...row,
        ...data,
        'job_title': row['job_title'],
        'company_name': row['company_name'],
      };
      setState(() {
        rows = [
          for (final item in rows) item['id'] == row['id'] ? updated : item,
        ];
        if (selected?['id'] == row['id']) selected = updated;
      });
    });
    if (mounted && error == null && selected != null) await open(selected!);
  }

  Widget feedback(Map row) => Container(
    padding: const EdgeInsets.all(SeekerColors.inset),
    color: SeekerColors.soft,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (row['rejection_reason'] != null)
          Text('Reason: ${fieldLabel(row['rejection_reason'])}'),
        if (row['rejection_advice'] != null) ...[
          const Text('Helpful tip'),
          FathiyahMuted('${row['rejection_advice']}'),
        ],
      ],
    ),
  );

  Widget applicationStatus(Map row) {
    final (color, fill) = switch (row['status']) {
      'under_review' => (SeekerColors.amber, SeekerColors.amberFill),
      'interview' => (SeekerColors.accent, SeekerColors.blueFill),
      'rejected' => (SeekerColors.red, SeekerColors.redFill),
      'hired' => (SeekerColors.green, SeekerColors.greenFill),
      _ => (SeekerColors.muted, SeekerColors.soft),
    };
    return seekerTag(fieldLabel(row['status']), color, fill);
  }

  @override
  Widget build(BuildContext context) => FathiyahFrame(
    child: JobDataView(
      loading: busy,
      error: error,
      retry: selected == null ? load : () => open(selected!),
      header: PageHeader(
        kicker: selected == null ? '' : 'Applications',
        title: selected == null
            ? 'My Applications'
            : '${selected!['job_title'] ?? 'Job unavailable'}',
        subtitle: selected == null
            ? 'Track your job applications and check their latest status.'
            : 'Review the status history and any requests from the recruiter.',
        trailing: selected == null
            ? FilledButton(
                onPressed: () => context.go('/seeker/jobs'),
                child: const Text('Browse jobs'),
              )
            : OutlinedButton.icon(
                icon: const Icon(Icons.arrow_back),
                label: const Text('Back to applications'),
                onPressed: busy
                    ? null
                    : () {
                        setState(() {
                          selected = null;
                          history = [];
                          requests = [];
                        });
                        load();
                      },
              ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (selected == null) ...[
            if (!busy && rows.isEmpty && error == null)
              JobEmptyState(
                title: 'You have no applications yet.',
                message: 'Browse jobs and choose a role you would like to apply for.',
              ),
            if (rows.isNotEmpty) ...[
              if (offset > 0 || rows.length == 20)
                const FathiyahMuted('Summary for this page'),
              IntrinsicHeight(
                child: Row(
                  spacing: SeekerColors.gap,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (label, status) in const [
                      ('Total Applications', null),
                      ('Under Review', 'under_review'),
                      ('Interview', 'interview'),
                      ('Rejected', 'rejected'),
                    ])
                      Expanded(
                        child: FathiyahCard(
                          title: label,
                          titleStyle: const TextStyle(
                            color: SeekerColors.muted,
                            fontSize: 15,
                          ),
                          children: [
                            Text(
                              '${status == null ? rows.length : rows.where((r) => r['status'] == status).length}',
                              style: const TextStyle(
                                fontSize: 34,
                                fontWeight: FontWeight.w700,
                                height: 1.1,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: Gaps.card),
              FathiyahCard(
                title: 'Application History',
                children: [
                  const FathiyahMuted(
                    'View your submitted applications and their current status.',
                  ),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final scale =
                          MediaQuery.textScalerOf(context).scale(16) / 16;
                      final minWidth = 880 * scale;
                      return SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          width: constraints.maxWidth < minWidth
                              ? minWidth
                              : constraints.maxWidth,
                          child: DataTable(
                            horizontalMargin: 12,
                            columnSpacing: 16,
                            dataRowMaxHeight: double.infinity,
                            headingRowColor: const WidgetStatePropertyAll(
                              SeekerColors.soft,
                            ),
                            columns: [
                              for (final (label, width)
                                  in <(String, TableColumnWidth)>[
                                    ('Job Title', const FlexColumnWidth()),
                                    ('Company', const FlexColumnWidth()),
                                    (
                                      'Date Applied',
                                      FixedColumnWidth(194 * scale),
                                    ),
                                    ('Status', FixedColumnWidth(154 * scale)),
                                    ('Action', const IntrinsicColumnWidth()),
                                  ])
                                DataColumn(
                                  label: Text(label),
                                  columnWidth: width,
                                ),
                            ],
                            rows: [
                              for (final row in rows.cast<Map>())
                                DataRow(
                                  cells: [
                                    DataCell(
                                      Text(
                                        '${row['job_title'] ?? 'Job unavailable'}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      onTap: busy ? null : () => open(row),
                                    ),
                                    DataCell(
                                      Text(
                                        '${row['company_name'] ?? 'Company unavailable'}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    DataCell(
                                      Text(displayDate(row['applied_at'])),
                                    ),
                                    DataCell(applicationStatus(row)),
                                    DataCell(
                                      canWithdraw(row)
                                          ? OutlinedButton(
                                              style: OutlinedButton.styleFrom(
                                                foregroundColor:
                                                    SeekerColors.red,
                                              ),
                                              onPressed: busy
                                                  ? null
                                                  : () => withdraw(row),
                                              child: const Text('Withdraw'),
                                            )
                                          : const FathiyahMuted('None'),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
              if (rows.any((row) => row['status'] == 'rejected')) ...[
                const SizedBox(height: Gaps.card),
                FathiyahCard(
                  title: 'Application Feedback',
                  children: [
                    const FathiyahMuted(
                      'Feedback from employers can help you prepare for future opportunities.',
                    ),
                    for (final row
                        in rows
                            .where((r) => r['status'] == 'rejected')
                            .cast<Map>()) ...[
                      Text(
                        '${row['job_title'] ?? 'Job unavailable'} · ${row['company_name'] ?? 'Company unavailable'}',
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: applicationStatus(row),
                      ),
                      feedback(row),
                    ],
                  ],
                ),
              ],
            ],
            const SizedBox(height: Gaps.card),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                AvailableAction(
                  label: 'Previous',
                  onPressed: busy || offset == 0
                      ? null
                      : () {
                          offset -= 20;
                          load();
                        },
                ),
                AvailableAction(
                  label: 'Next',
                  onPressed: busy || rows.length < 20
                      ? null
                      : () {
                          offset += 20;
                          load();
                        },
                ),
              ],
            ),
          ] else ...[
            Text('${selected!['company_name'] ?? 'Company unavailable'}'),
            statusChip(selected!['status']),
            const SizedBox(height: 12),
            FactsCard(
              facts: {
                'Applied': displayDate(selected!['applied_at']),
                if (selected!['interview_at'] != null) ...{
                  'Interview': displayDate(selected!['interview_at']),
                  if (selected!['interview_mode'] != null)
                    'Interview mode': fieldLabel(selected!['interview_mode']),
                  'Interview place': selected!['interview_place'],
                  'Interview link': selected!['interview_link'],
                  'Interview note': selected!['interview_note'],
                },
              },
            ),
            const SizedBox(height: Gaps.card),
            if (canWithdraw(selected!))
              Align(
                alignment: Alignment.centerLeft,
                child: AvailableAction(
                  label: 'Withdraw application',
                  destructive: true,
                  onPressed: busy ? null : () => withdraw(selected!),
                ),
              ),
            if (selected!['status'] == 'rejected') feedback(selected!),
            const SizedBox(height: 24),
            const CardHeader(title: 'Status history'),
            for (final row in history)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    statusChip(row['to_status']),
                    const SizedBox(width: 8),
                    Text(displayDate(row['changed_at'])),
                  ],
                ),
              ),
            const SizedBox(height: 24),
            const CardHeader(title: 'Evidence requests'),
            if (requests.isEmpty) const Text('No evidence requests.'),
            for (final r in requests)
              ListTile(
                title: Text('${r['draft']}'),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Shared: ${displayDate(r['shared_at'])}'),
                    Text('${r['reply'] ?? 'Awaiting your response'}'),
                  ],
                ),
                trailing: AvailableAction(
                  label: 'Answer',
                  primary: true,
                  onPressed:
                      busy || r['replied_at'] != null || r['shared_at'] == null
                      ? null
                      : () => reply(r as Map),
                ),
              ),
          ],
        ],
      ),
    ),
  );
}

class _EvidenceReplyDialog extends StatefulWidget {
  const _EvidenceReplyDialog({required this.draft});
  final String draft;
  @override
  State<_EvidenceReplyDialog> createState() => _EvidenceReplyState();
}

class _EvidenceReplyState extends State<_EvidenceReplyDialog> {
  final controller = TextEditingController();
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Answer evidence request'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(widget.draft),
        TextField(
          controller: controller,
          maxLength: 5000,
          minLines: 2,
          maxLines: 6,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: 'Your response'),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: controller.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, controller.text.trim()),
        child: const Text('Send response'),
      ),
    ],
  );
}
