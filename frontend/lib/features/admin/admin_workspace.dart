import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/glass.dart';
import '../../core/widgets/page_parts.dart';
import '../auth/session.dart';
import '../jobs/jobs_api.dart';
import '../jobs/job_widgets.dart';
import '../jobs/resume_viewer.dart';
import 'helper_oversight_card.dart';

class AdminWorkspace extends ConsumerStatefulWidget {
  const AdminWorkspace({
    super.key,
    required this.page,
    this.preview,
    this.recordId,
    this.reviewStatus,
  });
  final String page;
  final String? recordId;
  final String? reviewStatus;
  final Widget? preview;

  @override
  ConsumerState<AdminWorkspace> createState() => _AdminWorkspaceState();
}

class _AdminWorkspaceState extends ConsumerState<AdminWorkspace> {
  dynamic _data;
  String? _error;
  bool _busy = false;
  int _offset = 0;
  String _companyStatus = 'pending';

  String get _path => switch (widget.page) {
    'overview' || 'monitoring' => '/admin/dashboard',
    'trace' => '/admin/agent-traces',
    _ => '/admin/${widget.page}',
  };

  @override
  void initState() {
    super.initState();
    _companyStatus = widget.reviewStatus ?? 'pending';
    Future.microtask(_load);
  }

  @override
  void didUpdateWidget(covariant AdminWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page != widget.page ||
        oldWidget.recordId != widget.recordId) {
      _companyStatus = widget.reviewStatus ?? 'pending';
      _data = null;
      _offset = 0;
      Future.microtask(_load);
    }
  }

  Future<void> _load() async {
    if (ref.read(sessionProvider).role != UserRole.admin) return;
    if (ref.read(sessionProvider).isPreview) {
      setState(
        () => _data = switch (widget.page) {
          'overview' || 'monitoring' => {
            'users': 3,
            'pending_companies': 1,
            'pending_jobs': 1,
            'ai_usage': {
              'requests': 0,
              'prompt_tokens': 0,
              'completion_tokens': 0,
            },
          },
          'standing-rules' => [
            {
              'id': 'sample rule',
              'version': 1,
              'scope': 'failed',
              'enabled': false,
              'allowed_action_ids': ['create_incident'],
              'expires_at': null,
            },
          ],
          'companies' => [
            {
              'id': 'sample company',
              'name': 'Example company',
              'verification_status': 'pending',
            },
          ],
          'jobs' => [
            {
              'id': 'sample job',
              'title': 'Example role',
              'status': 'pending_review',
            },
          ],
          'bug-reports' => [
            {
              'id': 'sample report',
              'description': 'Example page issue',
              'status': 'open',
            },
          ],
          'reviews' => {'companies': [], 'jobs': [], 'incidents': []},
          'models' => {
            'deployed': 'v2',
            'rollback_to': 'v1',
            'versions': [
              {
                'version': 'v1',
                'status': 'previous',
                'algorithm': 'Random Forest',
                'dataset': 'sample-resumes',
                'metrics': {'f1_macro': 0.66, 'accuracy': 0.72},
              },
              {
                'version': 'v2',
                'status': 'deployed',
                'algorithm': 'Linear SVM',
                'dataset': 'sample-resumes',
                'metrics': {'f1_macro': 0.71, 'accuracy': 0.76},
              },
            ],
          },
          _ => <dynamic>[],
        },
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = ref.read(jobsApiProvider);
      final path =
          '$_path?limit=50&offset=$_offset${widget.page == 'companies' ? '&status=$_companyStatus' : ''}';
      final dynamic data;
      if (widget.recordId != null &&
          ['companies', 'jobs'].contains(widget.page)) {
        final rows = await api.all(path);
        data = rows.where((row) => row['id'] == widget.recordId).toList();
      } else {
        data = await api.call(path);
      }
      if (widget.page == 'monitoring' && data is Map) {
        data['alerts'] = await api.call('/admin/patrol');
      }
      if (mounted) setState(() => _data = data);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _act(
    Map row,
    String label,
    String path,
    Map<String, dynamic> body, {
    String method = 'POST',
  }) async {
    if (body['decision'] == 'rejected') {
      final reason = TextEditingController();
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('What needs to change?'),
          content: TextField(
            controller: reason,
            maxLength: 3000,
            decoration: const InputDecoration(labelText: 'Reason'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Review decision'),
            ),
          ],
        ),
      );
      final text = reason.text.trim();
      reason.dispose();
      if (accepted != true || !mounted) return;
      if (text.isEmpty) {
        setState(
          () => _error =
              'Add a short reason so the recruiter knows what to change.',
        );
        return;
      }
      body[widget.page == 'companies' ? 'reason' : 'note'] = text;
    }
    final selected =
        row['name'] ??
        row['title'] ??
        row['full_name'] ??
        row['version'] ??
        row['id'];
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$label?'),
        content: Text(
          'Selected: $selected\n${body.entries.map((e) => '${e.key.replaceAll('_', ' ')}: ${e.value}').join('\n')}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _busy = true);
    try {
      if (!ref.read(sessionProvider).isPreview) {
        await ref.read(jobsApiProvider).call(path, method: method, body: body);
      }
      await _load();
    } catch (e) {
      await _load();
      if (mounted) {
        setState(
          () => _error = '${e.toString()} The latest data has been reloaded.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rule(Map row, bool enabled) async {
    final expiry = TextEditingController(
      text: row['expires_at']?.toString() ?? '',
    );
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Rule ${row['id']} version ${row['version']}'),
        content: TextField(
          controller: expiry,
          decoration: const InputDecoration(labelText: 'Expiry with timezone'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Review change'),
          ),
        ],
      ),
    );
    final date = DateTime.tryParse(expiry.text);
    expiry.dispose();
    if (accepted != true || !mounted) return;
    if (enabled &&
        (date == null || !date.isUtc || !date.isAfter(DateTime.now()))) {
      setState(() => _error = 'Choose a future expiry with a timezone.');
      return;
    }
    await _act(
      row,
      enabled ? 'Enable rule' : 'Revoke rule',
      '/admin/standing-rules/${row['id']}',
      {
        'expected_version': row['version'],
        'duty': row['scope'],
        'enabled': enabled,
        'actions': row['allowed_action_ids'],
        'expires_at': date?.toUtc().toIso8601String(),
      },
      method: 'PUT',
    );
  }

  Future<void> _proof(Map row) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final response = await ref
          .read(jobsApiProvider)
          .api
          .send('/admin/companies/${row['id']}/proof', absolute: true);
      if (!mounted) return;
      setState(() => _busy = false);
      final mime = response.headers['content-type']!.split(';').first;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Company proof'),
          content: SizedBox(
            width: 850,
            height: 600,
            child: mime.startsWith('image/')
                ? Image.memory(response.bodyBytes)
                : ResumeViewer(bytes: response.bodyBytes, mime: mime),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Proof is unavailable. Please refresh and try again.',
        );
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _trace(Map row) async {
    setState(() => _busy = true);
    try {
      final data = await ref
          .read(jobsApiProvider)
          .call('/admin/agent-traces/${row['id']}');
      if (!mounted) return;
      setState(() => _busy = false);
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Run steps'),
          content: SizedBox(
            width: 600,
            child: SingleChildScrollView(child: _value(data)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _label(String key) => switch (key) {
    'id' => 'Record reference',
    'allowed_action_ids' => 'Permitted actions',
    'scope' => 'Rule purpose',
    'ai_usage' => 'Preparation usage',
    'steps_count' => 'Steps completed',
    'receipt_marker' => 'Preparation method',
    'deployed' => 'Live version',
    'rollback_to' => 'Roll back would restore',
    'versions' => 'Versions',
    'algorithm' => 'Method',
    'dataset' => 'Trained on',
    'metrics' => 'Evaluation',
    'f1_macro' => 'F1 score',
    'accuracy' => 'Accuracy',
    'precision_macro' => 'Precision',
    'recall_macro' => 'Recall',
    'top3_accuracy' => 'Top 3 accuracy',
    _ => key.replaceAll('_', ' '),
  };

  List<Widget> _actions(Map row) {
    final id = row['id'];
    Widget action(String label, String path, Map<String, dynamic> body) =>
        TextButton(
          onPressed: _busy ? null : () => _act(row, label, path, body),
          child: Text(label),
        );
    return switch (widget.page) {
      'trace' => [
        TextButton(
          onPressed: _busy ? null : () => _trace(row),
          child: const Text('View steps'),
        ),
      ],
      'users' => [
        if (row['role'] != 'admin') ...[
          for (final value in ['enable', 'disable'])
            action(
              value == 'enable' ? 'Enable account' : 'Disable account',
              '/admin/users/$id/change',
              {'action': value},
            ),
          for (final role in ['job_seeker', 'recruiter'])
            action(
              'Change to ${role == 'job_seeker' ? 'job seeker' : 'recruiter'}',
              '/admin/users/$id/change',
              {'action': 'role', 'role': role},
            ),
        ],
      ],
      'companies' => [
        TextButton(
          onPressed: _busy ? null : () => _proof(row),
          child: const Text('View proof'),
        ),
        for (final decision in ['verified', 'rejected'])
          action(
            decision == 'verified'
                ? 'Verify company'
                : 'Request company changes',
            '/admin/companies/$id/review',
            {'decision': decision},
          ),
      ],
      'jobs' => [
        for (final decision in ['published', 'rejected'])
          action(
            decision == 'published' ? 'Approve job' : 'Request job changes',
            '/admin/jobs/$id/review',
            {'decision': decision},
          ),
      ],
      'bug-reports' => [
        for (final status in ['open', 'investigating', 'resolved', 'closed'])
          action(status, '/admin/bug-reports/$id/triage', {'status': status}),
      ],
      'standing-rules' => [
        for (final enabled in [true, false])
          TextButton(
            onPressed: _busy ? null : () => _rule(row, enabled),
            child: Text(enabled ? 'Enable or edit expiry' : 'Revoke'),
          ),
      ],
      'models' => [
        if (row['version'] != null && row['status'] != 'deployed')
          action(
            'Make this version live',
            '/admin/models/${row['version']}/deploy',
            {},
          ),
        if (row['status'] == 'deployed' &&
            _data is Map &&
            (_data as Map)['rollback_to'] != null)
          action(
            'Roll back to ${(_data as Map)['rollback_to']}',
            '/admin/models/rollback',
            {},
          ),
      ],
      _ => [],
    };
  }

  Widget _reviews(Map data) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final section in ['companies', 'jobs', 'incidents']) ...[
        Text(switch (section) {
          'companies' => 'Company checks',
          'jobs' => 'Job reviews',
          _ => 'Patrol notices',
        }, style: Theme.of(context).textTheme.headlineSmall),
        if ((data[section] as List? ?? []).isEmpty)
          const JobEmptyState(
            title: 'No records awaiting review.',
            message: 'New records appear here when they are ready for review.',
          ),
        for (final row in data[section] as List? ?? [])
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (section == 'incidents') ...[
                  const Text('Standing rule used'),
                  Text('Rule version: ${row['rule_version'] ?? 'Unavailable'}'),
                ] else ...[
                  if (section == 'jobs')
                    Text('${row['job_title'] ?? 'Job unavailable'}'),
                  Text('${row['company_name'] ?? 'Company unavailable'}'),
                  statusChip(row['verification_status'] ?? row['status']),
                ],
                Text(
                  '${section == 'incidents' ? 'Recorded' : 'Submitted'}: ${displayDate(row['created_at'])}',
                ),
                if (section != 'incidents')
                  TextButton(
                    onPressed: () => context.go(
                      '/admin/$section?record=${row['id']}&status=${row['verification_status'] ?? 'pending'}',
                    ),
                    child: Text(
                      section == 'companies' ? 'Review company' : 'Review job',
                    ),
                  ),
              ],
            ),
          ),
      ],
    ],
  );

  Widget _value(dynamic value) {
    if (value is List) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (value.isEmpty) const Text('Nothing to review.'),
          for (final row in value)
            GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (row is Map &&
                      [
                        'companies',
                        'jobs',
                        'users',
                        'deletion-requests',
                      ].contains(widget.page)) ...[
                    Text(
                      '${row[widget.page == 'companies'
                              ? 'name'
                              : widget.page == 'jobs'
                              ? 'title'
                              : 'full_name'] ?? 'Name unavailable'}',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    if (widget.page == 'jobs')
                      Text('${row['company_name'] ?? 'Company unavailable'}'),
                  ],
                  if (row is Map && widget.page == 'companies') ...[
                    statusChip(row['verification_status']),
                    FactsCard(
                      facts: {
                        'Registration': row['registration_no'],
                        'Industry': row['industry'],
                        'Location': row['location'],
                      },
                    ),
                    Material(
                      type: MaterialType.transparency,
                      child: ExpansionTile(
                        title: const Text('Record reference'),
                        children: [SelectableText('${row['id']}')],
                      ),
                    ),
                  ] else
                    _value(row),
                  if (row is Map) Wrap(children: _actions(row)),
                ],
              ),
            ),
        ],
      );
    }
    if (value is Map) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final entry in value.entries)
            Padding(
              padding: const EdgeInsets.all(4),
              child: entry.value is Map || entry.value is List
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_label(entry.key.toString())),
                        _value(entry.value),
                      ],
                    )
                  : Text(
                      '${_label(entry.key.toString())}: ${entry.value ?? 'Unavailable'}',
                    ),
            ),
        ],
      );
    }
    return Text('$value');
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (session.role != UserRole.admin) {
      return const Text('You do not have access to this page.');
    }
    if (session.isPreview && widget.preview != null) return widget.preview!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          kicker: 'Admin',
          trailing: Wrap(
            spacing: 8,
            children: [
              if (widget.page == 'reviews')
                OutlinedButton(
                  onPressed: () => context.go('/admin/trace'),
                  child: const Text('View agent traces'),
                ),
              OutlinedButton(
                onPressed: _busy ? null : _load,
                child: const Text('Refresh or retry'),
              ),
            ],
          ),
          title: switch (widget.page) {
            'trace' => 'Agent traces',
            'models' => 'AI models',
            'reviews' => 'Review list',
            _ => widget.page.replaceAll('-', ' '),
          },
          subtitle: session.isPreview
              ? 'Sample data'
              : widget.page == 'models'
              ? 'The live model changes only when you confirm it here.'
              : widget.page == 'reviews'
              ? 'Open a company check, job review or recorded patrol notice.'
              : 'View current records and choose the next action.',
        ),
        if (widget.page == 'companies')
          DropdownButton<String>(
            value: _companyStatus,
            items: [
              for (final status in [
                'pending',
                're_review',
                'verified',
                'rejected',
              ])
                DropdownMenuItem(
                  value: status,
                  child: Text(status.replaceAll('_', ' ')),
                ),
            ],
            onChanged: _busy
                ? null
                : (value) {
                    setState(() {
                      _companyStatus = value!;
                      _offset = 0;
                    });
                    _load();
                  },
          ),
        if (_busy) const LinearProgressIndicator(),
        if (_error != null) Text(_error!),
        if (widget.page == 'overview' && !ref.watch(sessionProvider).isPreview)
          const HelperOversightCard(),
        if (_data != null)
          widget.page == 'reviews' && _data is Map
              ? _reviews(_data as Map)
              : _value(_data),
        if (_data is List)
          Row(
            children: [
              TextButton(
                onPressed: _busy || _offset == 0
                    ? null
                    : () {
                        _offset -= 50;
                        _load();
                      },
                child: const Text('Previous'),
              ),
              TextButton(
                onPressed:
                    _busy || (_data as List).length < 50 || _offset >= 10000
                    ? null
                    : () {
                        _offset += 50;
                        _load();
                      },
                child: const Text('Next'),
              ),
            ],
          ),
      ],
    );
  }
}
