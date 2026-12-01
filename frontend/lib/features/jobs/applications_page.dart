import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/page_parts.dart';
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
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeader(
          kicker: 'Job seeker',
          title: 'Applications',
          subtitle:
              'View your applications and reply to shared evidence requests.',
        ),
        if (selected == null) ...[
          if (!busy && rows.isEmpty && error == null)
            JobEmptyState(
              title: 'You have no applications yet.',
              message:
                  'Browse jobs and choose a role you would like to apply for.',
              action: TextButton(
                onPressed: () => context.go('/seeker/jobs'),
                child: const Text('Browse jobs'),
              ),
            ),
          for (final row in rows)
            ListTile(
              title: Text('${row['job_title'] ?? 'Job unavailable'}'),
              subtitle: Text(
                '${row['company_name'] ?? 'Company unavailable'} · ${displayDate(row['applied_at'])}',
              ),
              trailing: statusChip(row['status']),
              onTap: busy ? null : () => open(row as Map),
            ),
          Row(
            children: [
              TextButton(
                onPressed: busy || offset == 0
                    ? null
                    : () {
                        offset -= 20;
                        load();
                      },
                child: const Text('Previous'),
              ),
              TextButton(
                onPressed: busy || rows.length < 20
                    ? null
                    : () {
                        offset += 20;
                        load();
                      },
                child: const Text('Next'),
              ),
            ],
          ),
        ] else ...[
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.arrow_back),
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
              label: const Text('Back to applications'),
            ),
          ),
          Text(
            '${selected!['job_title'] ?? 'Job unavailable'}',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          Text('${selected!['company_name'] ?? 'Company unavailable'}'),
          statusChip(selected!['status']),
          FactsCard(
            facts: {
              'Applied': displayDate(selected!['applied_at']),
              if (selected!['interview_at'] != null) ...{
                'Interview': displayDate(selected!['interview_at']),
                'Interview mode': selected!['interview_mode'],
                'Interview place': selected!['interview_place'],
                'Interview link': selected!['interview_link'],
                'Interview note': selected!['interview_note'],
              },
            },
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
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
              child: const Text('Withdraw application'),
            ),
          ),
          if (selected!['status'] == 'rejected' &&
              selected!['rejection_advice'] != null)
            Text('${selected!['rejection_advice']}'),
          const Text('Status history'),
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
          const Text('Evidence requests'),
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
              trailing: OutlinedButton(
                onPressed:
                    busy || r['replied_at'] != null || r['shared_at'] == null
                    ? null
                    : () => reply(r as Map),
                child: const Text('Answer'),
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
