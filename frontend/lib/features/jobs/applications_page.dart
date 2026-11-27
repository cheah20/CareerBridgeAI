import 'package:flutter/material.dart';

import '../../core/widgets/redesign_parts.dart';

import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/page_parts.dart';
import '../../core/widgets/list_parts.dart';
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

  @override
  Widget build(BuildContext context) => JobDataView(
    loading: busy,
    error: error,
    retry: selected == null ? load : () => open(selected!),
    header: PageHeader(
      kicker: selected == null ? 'Job seeker' : 'Applications',
      title: selected == null
          ? 'Applications'
          : '${selected!['job_title'] ?? 'Job unavailable'}',
      subtitle: selected == null
          ? 'View your applications and reply to shared evidence requests.'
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
              message:
                  'Browse jobs and choose a role you would like to apply for.',
            ),
          for (final (index, row) in rows.indexed) ...[
            if (index > 0) const SizedBox(height: Gaps.card),
            Card(
              child: ListTile(
                contentPadding: const EdgeInsets.all(16),
                title: Text(
                  '${row['job_title'] ?? 'Job unavailable'}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  '${row['company_name'] ?? 'Company unavailable'} · ${displayDate(row['applied_at'])}',
                ),
                trailing: statusChip(row['status']),
                onTap: busy ? null : () => open(row as Map),
              ),
            ),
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
          Align(
            alignment: Alignment.centerLeft,
            child: AvailableAction(
              label: 'Withdraw application',
              destructive: true,
              onPressed:
                  busy ||
                      [
                        'withdrawn',
                        'rejected',
                        'hired',
                      ].contains(selected!['status'])
                  ? null
                  : () async {
                      if (!await confirmJobAction(
                        context,
                        'Withdraw application?',
                        'This withdraws your application from this job.',
                      )) {
                        return;
                      }
                      if (!mounted) return;
                      await act(() async {
                        final row = await ref
                            .read(jobsApiProvider)
                            .call(
                              '/seeker/applications/${selected!['id']}/withdraw',
                              method: 'POST',
                            );
                        if (mounted) setState(() => selected = row as Map);
                      });
                      if (mounted && error == null) await open(selected!);
                    },
            ),
          ),
          if (selected!['status'] == 'rejected' &&
              selected!['rejection_advice'] != null)
            Text('${selected!['rejection_advice']}'),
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
