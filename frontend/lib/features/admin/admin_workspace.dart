import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/glass.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/redesign_parts.dart';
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
  final _queueScroll = ScrollController();

  @override
  void dispose() {
    _queueScroll.dispose();
    super.dispose();
  }

  dynamic _data;
  DateTime? _refreshed;
  final Map<String, dynamic> _sources = {};
  final Map<String, DateTime> _sourceTimes = {};
  final Set<String> _failedSources = {};
  String? _error;
  bool _busy = false;
  int _generation = 0;
  int _offset = 0;
  String _companyStatus = 'all';
  String _search = '';
  bool _sortFindings = false;

  String get _path => switch (widget.page) {
    'overview' || 'monitoring' => '/admin/dashboard',
    'trace' => '/admin/agent-traces',
    _ => '/admin/${widget.page}',
  };

  @override
  void initState() {
    super.initState();
    _companyStatus = widget.reviewStatus == 're_review'
        ? 'pending'
        : widget.reviewStatus ?? 'all';
    Future.microtask(_load);
  }

  @override
  void didUpdateWidget(covariant AdminWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page != widget.page ||
        oldWidget.recordId != widget.recordId) {
      _companyStatus = widget.reviewStatus == 're_review'
          ? 'pending'
          : widget.reviewStatus ?? 'all';
      _search = '';
      _sortFindings = false;
      _data = null;
      _sources.clear();
      _sourceTimes.clear();
      _failedSources.clear();
      _refreshed = null;
      _offset = 0;
      Future.microtask(_load);
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    if (widget.page == 'overview' &&
        (_sourceTimes.isNotEmpty || _failedSources.isNotEmpty)) {
      ref.invalidate(helperOversightProvider);
    }
    final session = ref.read(sessionProvider);
    bool current() =>
        mounted &&
        generation == _generation &&
        ref.read(sessionProvider) == session;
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
          'companies' || 'jobs' => <dynamic>[],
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
    final api = ref.read(jobsApiProvider);
    if (widget.page == 'overview' || widget.page == 'monitoring') {
      for (final entry
          in {
            'reviews': '/admin/dashboard',
            'patrol': '/admin/patrol',
            'trace': '/admin/agent-traces?limit=5&offset=0',
            'rules': '/admin/standing-rules?limit=50&offset=0',
            'models': '/admin/models',
            'usage': '/admin/dashboard',
          }.entries.where(
            (entry) => widget.page == 'overview'
                ? entry.key != 'usage'
                : ['reviews', 'patrol', 'usage'].contains(entry.key),
          )) {
        try {
          final result = await api.call(entry.value);
          final listSource = ['trace', 'rules'].contains(entry.key);
          if (listSource
              ? result is! List || result.any((row) => row is! Map)
              : result is! Map) {
            throw const FormatException('Source unavailable');
          }
          if (!current()) return;
          setState(() {
            _sources[entry.key] = result;
            _sourceTimes[entry.key] = DateTime.now();
            _failedSources.remove(entry.key);
          });
        } catch (_) {
          if (!current()) return;
          setState(() => _failedSources.add(entry.key));
        }
      }
      if (current()) setState(() => _busy = false);
      return;
    }
    try {
      final path = '$_path?limit=50&offset=$_offset';
      final dynamic data;
      if (['companies', 'jobs'].contains(widget.page)) {
        final rows = await api.all('$_path?status=all');
        if (rows.length >= 10100) {
          throw const FormatException(
            'Too many records to load complete totals.',
          );
        }
        data = rows;
      } else {
        data = await api.call(path);
      }
      if (current()) {
        setState(() {
          _data = data;
          _refreshed = DateTime.now();
        });
      }
    } catch (e) {
      if (current()) setState(() => _error = e.toString());
    } finally {
      if (current()) setState(() => _busy = false);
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
      var category = 'Registration documents';
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('What needs to change?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.page == 'companies')
                DropdownButtonFormField<String>(
                  initialValue: category,
                  items: [
                    for (final value in [
                      'Registration documents',
                      'Company details mismatch',
                      'Incomplete proof',
                      'Business address',
                    ])
                      DropdownMenuItem(value: value, child: Text(value)),
                  ],
                  onChanged: (value) => category = value!,
                  decoration: const InputDecoration(
                    labelText: 'Reason category',
                  ),
                ),
              TextField(
                controller: reason,
                maxLength: widget.page == 'companies' ? 2900 : 3000,
                decoration: const InputDecoration(labelText: 'Reason'),
              ),
            ],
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
      body[widget.page == 'companies' ? 'reason' : 'note'] =
          widget.page == 'companies' ? '$category: $text' : text;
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
          'Selected: $selected\n${body.entries.map((e) => '${_sentence(e.key)}: ${e.key == 'expires_at'
              ? displayDate(e.value)
              : e.value is bool
              ? (e.value == true ? 'Yes' : 'No')
              : e.value is List
              ? (e.value as List).map(words).join(', ')
              : words(e.value)}').join('\n')}',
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
            child: SingleChildScrollView(child: _steps(data as Map)),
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
        if (row['verification_status'] == 'pending' ||
            row['verification_status'] == 're_review')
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
        if (row['status'] == 'pending_review')
          for (final decision in ['published', 'rejected'])
            action(
              decision == 'published' ? 'Approve job' : 'Request job changes',
              '/admin/jobs/$id/review',
              {'decision': decision},
            ),
      ],
      'bug-reports' => [
        for (final status in ['open', 'investigating', 'resolved', 'closed'])
          action(
            '${status[0].toUpperCase()}${status.substring(1)}',
            '/admin/bug-reports/$id/triage',
            {'status': status},
          ),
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

  String _sentence(dynamic value) {
    final text = words(value);
    return text.isEmpty
        ? 'Not provided'
        : '${text[0].toUpperCase()}${text.substring(1)}';
  }

  String _text(dynamic value) => value == null ? 'Not provided' : '$value';

  Widget _facts(Map<String, dynamic> values) => FactsCard(facts: values);

  Widget _evaluation(Map version) {
    final metrics = version['metrics'];
    if (metrics is! Map || metrics.isEmpty) {
      return const Text('Evaluation unavailable.');
    }
    return _facts({
      for (final metric in [
        'f1_macro',
        'accuracy',
        'precision_macro',
        'recall_macro',
        'top3_accuracy',
      ])
        if (metrics[metric] != null) _label(metric): metrics[metric],
    });
  }

  Widget _steps(Map data) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text('Rule and model references are not recorded in this view.'),
      for (final step in data['steps'] as List? ?? [])
        _facts({
          'Step': step['n'],
          'Tool': _sentence(step['tool']),
          'Status': _sentence(step['status']),
          'Result': step['result'],
        }),
      if ((data['steps'] as List? ?? []).isEmpty)
        const Text('No steps recorded.'),
    ],
  );

  bool _expired(Map row) {
    final expiry = DateTime.tryParse('${row['expires_at']}');
    return expiry == null || !expiry.isAfter(DateTime.now());
  }

  Widget _record(Map row) {
    final page = widget.page;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (page == 'trace') ...[
            Text(
              words(row['kind']),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            statusChip(row['status']),
            Text(
              row['receipt_marker'] == 'AI-assisted preparation'
                  ? 'AI-assisted preparation'
                  : 'Prepared automatically',
            ),
            _facts({
              'Steps completed': row['steps_count'],
              'Started': displayDate(row['started_at']),
              'Updated': displayDate(row['updated_at']),
              'Finished': displayDate(row['finished_at']),
            }),
            const Text('No recorded rule or model link is available.'),
          ] else if (page == 'standing-rules') ...[
            Text('Rule purpose: ${words(row['scope'])}'),
            _facts({
              'Version': row['version'],
              'Scope': words(row['scope']),
              'Enabled': row['enabled'] == true ? 'Yes' : 'No',
              'Expiry': displayDate(row['expires_at']),
            }),
            Text(
              _expired(row)
                  ? 'Expired or expiry unavailable'
                  : row['enabled'] == true
                  ? 'Enabled until expiry'
                  : 'Revoked or disabled',
            ),
            Text(
              'Configured actions: ${(row['allowed_action_ids'] as List? ?? []).map(words).join(', ')}',
            ),
          ] else if (page == 'models') ...[
            Text('Version ${_text(row['version'])}'),
            Text('Registry state: ${_sentence(row['status'])}'),
            Text('Recorded: ${displayDate(row['created_at'])}'),
            _facts({'Method': row['algorithm'], 'Trained on': row['dataset']}),
            for (final metric in [
              'f1_macro',
              'accuracy',
              'precision_macro',
              'recall_macro',
              'top3_accuracy',
            ])
              if (row['metrics'] is Map && row['metrics'][metric] != null)
                Text('${_label(metric)}: ${row['metrics'][metric]}'),
          ] else if (page == 'bug-reports') ...[
            const Text('Reported issue'),
            SelectableText(_text(row['description'])),
            statusChip(row['status']),
            Text('Reported: ${displayDate(row['created_at'])}'),
          ] else ...[
            Text(
              _text(
                row[page == 'companies'
                    ? 'name'
                    : page == 'jobs'
                    ? 'title'
                    : 'full_name'],
              ),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (page == 'jobs') Text(_text(row['company_name'])),
            statusChip(
              row['verification_status'] ??
                  row['status'] ??
                  row['account_status'],
            ),
            _facts(
              page == 'companies'
                  ? {
                      'Registration': row['registration_no'],
                      'Industry': row['industry'],
                      'Location': row['location'],
                    }
                  : {
                      'Role': words(row['role']),
                      'Created': displayDate(row['created_at']),
                    },
            ),
          ],
          ExpansionTile(
            title: const Text('Record reference'),
            children: [SelectableText(_text(row['id'] ?? row['version']))],
          ),
          Wrap(spacing: 8, runSpacing: 8, children: _actions(row)),
        ],
      ),
    );
  }

  Widget _queue(List data) {
    final companies = widget.page == 'companies';
    int findings(Map row) => (row['check_findings'] as List? ?? []).length;
    final now = DateTime.now();
    bool today(dynamic value) {
      final date = DateTime.tryParse('$value')?.toLocal();
      return date != null &&
          date.year == now.year &&
          date.month == now.month &&
          date.day == now.day;
    }

    final totals = companies
        ? {
            'Waiting review': data
                .where(
                  (r) => [
                    'pending',
                    're_review',
                  ].contains(r['verification_status']),
                )
                .length,
            'Approved': data
                .where((r) => r['verification_status'] == 'verified')
                .length,
            'Rejected': data
                .where((r) => r['verification_status'] == 'rejected')
                .length,
            'Total': data.length,
          }
        : {
            'Pending review': data
                .where((r) => r['status'] == 'pending_review')
                .length,
            'Approved today': data
                .where((r) => today(r['published_at']))
                .length,
            'Check findings': data.fold<int>(0, (n, r) => n + findings(r)),
          };
    final query = _search.trim().toLowerCase();
    final rows = data.where((r) {
      final status = r['verification_status'];
      final matches =
          _companyStatus == 'all' ||
          status == _companyStatus ||
          (_companyStatus == 'pending' && status == 're_review');
      return (widget.recordId == null || r['id'] == widget.recordId) &&
          (!companies || matches) &&
          '${r[companies ? 'name' : 'title'] ?? ''} ${r[companies ? 'registration_no' : 'company_name'] ?? ''}'
              .toLowerCase()
              .contains(query);
    }).toList();
    if (!companies && _sortFindings) {
      final arrival = {for (var i = 0; i < data.length; i++) data[i]['id']: i};
      rows.sort((a, b) {
        final count = findings(b).compareTo(findings(a));
        return count != 0
            ? count
            : arrival[a['id']]!.compareTo(arrival[b['id']]!);
      });
    }
    Widget cell(String? value) => Text(value ?? 'Not provided');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final entry in totals.entries)
              SizedBox(
                width: 210,
                child: GlassCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(entry.key),
                      Text(
                        '${entry.value}',
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        if (companies)
          Wrap(
            spacing: 8,
            children: [
              for (final entry in {
                'all': 'All',
                'pending': 'Waiting review',
                'verified': 'Approved',
                'rejected': 'Rejected',
              }.entries)
                ChoiceChip(
                  label: Text(entry.value),
                  selected: _companyStatus == entry.key,
                  onSelected: (_) => setState(() => _companyStatus = entry.key),
                ),
            ],
          ),
        Text(
          companies ? 'Verification queue' : 'Job posting queue',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        TextField(
          key: ValueKey(widget.page),
          decoration: InputDecoration(
            labelText: companies
                ? 'Search company or registration number'
                : 'Search title or company',
          ),
          onChanged: (value) => setState(() => _search = value),
        ),
        if (!companies) ...[
          const Text('Prepared automatically'),
          const Text('Zero findings means no implemented check triggered.'),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton(
                onPressed: () => setState(() => _sortFindings = true),
                child: const Text('Sort by check findings'),
              ),
              TextButton(
                onPressed: () => setState(() => _sortFindings = false),
                child: const Text('Reset to arrival order'),
              ),
            ],
          ),
          Text(_sortFindings ? 'Sorted by check findings' : 'Arrival order'),
        ],
        if (rows.isEmpty)
          const JobEmptyState(
            title: 'Nothing to review.',
            message: 'No records match this view.',
          )
        else
          GlassCard(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth < 900
                    ? 900.0
                    : constraints.maxWidth;
                final content = width - 120;
                final widths = companies
                    ? [0.24, 0.16, 0.13, 0.14, 0.13, 0.20]
                    : [0.22, 0.14, 0.24, 0.13, 0.12, 0.15];
                Widget column(int index, Widget child) =>
                    SizedBox(width: content * widths[index], child: child);
                return Scrollbar(
                  controller: _queueScroll,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: _queueScroll,
                    padding: const EdgeInsets.only(bottom: 14),
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: width,
                      child: DataTable(
                        horizontalMargin: 10,
                        columnSpacing: 20,
                        columns: [
                          for (final entry in [
                            companies ? 'Company' : 'Job title and company',
                            companies
                                ? 'Registration number'
                                : 'Location and work mode',
                            companies ? 'Proof documents' : 'Check findings',
                            'Submitted',
                            'Status',
                            'Actions',
                          ].asMap().entries)
                            DataColumn(
                              label: column(entry.key, Text(entry.value)),
                            ),
                        ],
                        dataRowMinHeight: 90,
                        dataRowMaxHeight: double.infinity,
                        rows: [
                          for (final row in rows)
                            DataRow(
                              cells: [
                                DataCell(
                                  SizedBox(
                                    width: content * widths[0],
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 12,
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            _text(
                                              row[companies ? 'name' : 'title'],
                                            ),
                                          ),
                                          if (companies) ...[
                                            for (final field in [
                                              'industry',
                                              'location',
                                            ])
                                              if ('${row[field] ?? ''}'
                                                  .trim()
                                                  .isNotEmpty)
                                                Text(
                                                  "${field == 'industry' ? 'Industry' : 'Location'}: ${row[field]}",
                                                ),
                                            if (row['verification_status'] ==
                                                    'rejected' &&
                                                row['rejection_reason'] != null)
                                              Text(
                                                'Rejection reason: ${row['rejection_reason']}',
                                              ),
                                          ] else
                                            Text(_text(row['company_name'])),
                                          TextButton(
                                            style: TextButton.styleFrom(
                                              padding: EdgeInsets.zero,
                                              minimumSize: Size.zero,
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                            ),
                                            onPressed: () => showDialog<void>(
                                              context: context,
                                              builder: (context) => AlertDialog(
                                                title: const Text(
                                                  'Record reference',
                                                ),
                                                content: SelectableText(
                                                  _text(row['id']),
                                                ),
                                                actions: [
                                                  TextButton(
                                                    onPressed: () =>
                                                        Navigator.pop(context),
                                                    child: const Text('Close'),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            child: const Text(
                                              'Reference',
                                              style: TextStyle(fontSize: 12),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                DataCell(
                                  companies
                                      ? column(1, cell(row['registration_no']))
                                      : column(
                                          1,
                                          cell(
                                            '${_text(row['location'])}\n${words(row['work_mode'])}',
                                          ),
                                        ),
                                ),
                                DataCell(
                                  companies
                                      ? column(
                                          2,
                                          TextButton(
                                            onPressed: _busy
                                                ? null
                                                : () => _proof(row),
                                            child: const Text('View proof'),
                                          ),
                                        )
                                      : SizedBox(
                                          width: content * widths[2],
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 12,
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  'Check findings: ${findings(row)}',
                                                ),
                                                Wrap(
                                                  spacing: 4,
                                                  runSpacing: 4,
                                                  children: [
                                                    for (final finding
                                                        in row['check_findings']
                                                                as List? ??
                                                            [])
                                                      Tooltip(
                                                        message:
                                                            '${finding['text']}\n${finding['why']}',
                                                        child: Chip(
                                                          label: SizedBox(
                                                            width:
                                                                content *
                                                                    widths[2] -
                                                                36,
                                                            child: Text(
                                                              '${finding['text']}',
                                                              softWrap: true,
                                                              maxLines: 2,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                ),
                                DataCell(
                                  column(
                                    3,
                                    cell(displayDate(row['created_at'])),
                                  ),
                                ),
                                DataCell(
                                  column(
                                    4,
                                    statusChip(
                                      row[companies
                                          ? 'verification_status'
                                          : 'status'],
                                    ),
                                  ),
                                ),
                                DataCell(
                                  column(
                                    5,
                                    Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: _actions(row)
                                          .skip(companies ? 1 : 0)
                                          .toList(),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _value(dynamic value) {
    if (value is List) {
      if (value.isEmpty) return const Text('Nothing to review.');
      if (widget.page == 'standing-rules') {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Current rules'),
            for (final row in value.where((row) => !_expired(row as Map)))
              _record(row as Map),
            const Text('Expired or expiry unavailable'),
            for (final row in value.where((row) => _expired(row as Map)))
              _record(row as Map),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final row in value)
            if (row is Map) _record(row),
        ],
      );
    }
    if (value is Map && widget.page == 'models') {
      final versions = (value['versions'] as List? ?? [])
          .whereType<Map>()
          .toList();
      final live = versions
          .where((row) => row['version'] == value['deployed'])
          .firstOrNull;
      String recorded(dynamic number) =>
          number is num ? '$number' : 'Not recorded';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: const Color(0xFF111827),
              borderRadius: BorderRadius.circular(20),
            ),
            child: DefaultTextStyle(
              style: Theme.of(context).textTheme.bodyMedium!
                  .copyWith(color: Colors.white),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Live now'),
                  const SizedBox(height: 8),
                  Text(
                    'Live version: ${value['deployed'] ?? 'Model unavailable'}',
                    style: const TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text('Method: ${live?['algorithm'] ?? 'Not recorded'}'),
                  Text('Data: ${live?['dataset'] ?? 'Not recorded'}'),
                  Text('Live since: ${displayDate(live?['deployed_at'])}'),
                  const Divider(height: 40, color: Color(0xFF2C3546)),
                  KeyFactsGrid(
                    inverse: true,
                    facts: {
                      'Accuracy on held-out examples': recorded(
                        live?['metrics'] is Map
                            ? live!['metrics']['accuracy']
                            : null,
                      ),
                      'Roles covered': recorded(live?['roles_covered']),
                      'Previous version':
                          value['rollback_to'] ?? 'Not recorded',
                    },
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Registry state does not establish which model a run used.',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          const CardHeader(title: 'Version history'),
          ReviewDataTable(
            headings: const [
              'Version',
              'Method and data',
              'Recorded',
              'Actions',
            ],
            total: versions.length,
            rows: [
              for (final row in versions)
                [
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Version ${_text(row['version'])}'),
                      StatusChip(
                        label: row['version'] == value['deployed']
                            ? 'Live'
                            : 'Previous',
                      ),
                    ],
                  ),
                  SizedBox(
                    width: 260,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${row['algorithm'] ?? 'Not recorded'} · ${row['dataset'] ?? 'Not recorded'}',
                        ),
                        if (row['metrics'] is Map)
                          for (final metric in (row['metrics'] as Map).entries)
                            if (metric.value is num)
                              Text(
                                '${_label('${metric.key}')}: ${metric.value}',
                              ),
                      ],
                    ),
                  ),
                  Text(displayDate(row['created_at'])),
                  Wrap(spacing: 8, children: _actions(row)),
                ],
            ],
          ),
        ],
      );
    }
    return const Text('Records unavailable.');
  }

  Widget _source(
    String key,
    String title,
    Widget Function(dynamic) content,
  ) => GlassCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        Text(
          'Last successful refresh: ${displayDate(_sourceTimes[key]?.toIso8601String())}',
        ),
        if (_failedSources.contains(key))
          const Text('Not refreshed. Source unavailable.'),
        if (!_sources.containsKey(key))
          Text(
            _busy && !_failedSources.contains(key)
                ? 'Loading source...'
                : 'Source unavailable.',
          )
        else
          content(_sources[key]),
      ],
    ),
  );

  Widget _connected() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _source(
        'reviews',
        'What needs attention?',
        (data) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Company checks: ${data['pending_companies'] ?? 'Unavailable'}',
            ),
            Text('Job reviews: ${data['pending_jobs'] ?? 'Unavailable'}'),
            TextButton(
              onPressed: () => context.go('/admin/reviews'),
              child: const Text('Open review list'),
            ),
          ],
        ),
      ),
      _source('patrol', 'Last patrol check', (data) {
        final pass = data['last_pass'];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Checked: ${displayDate(pass is Map ? pass['at'] : null)}'),
            Text(
              pass is Map && pass['findings'] is List
                  ? 'Recorded findings: ${(pass['findings'] as List).length}'
                  : 'Patrol findings unavailable.',
            ),
            const Text('Findings reset when the server restarts.'),
          ],
        );
      }),
      if (widget.page == 'overview') ...[
        _source(
          'trace',
          'What was prepared?',
          (data) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if ((data as List).isEmpty)
                const Text(
                  'No records in this view. Preparation elsewhere is not covered.',
                ),
              for (final row in data) ...[
                Text(_sentence(row['kind'])),
                statusChip(row['status']),
                Text(
                  'Recorded: ${displayDate(row['updated_at'] ?? row['started_at'])}',
                ),
                OutlinedButton(
                  onPressed: _busy ? null : () => _trace(row),
                  child: const Text('View recorded steps'),
                ),
                Text(
                  row['receipt_marker'] == 'AI-assisted preparation'
                      ? 'AI-assisted preparation'
                      : 'Prepared automatically',
                ),
              ],
              TextButton(
                onPressed: () => context.go('/admin/trace'),
                child: const Text('Open agent traces'),
              ),
            ],
          ),
        ),
        _source(
          'rules',
          'What is allowed?',
          (data) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Permissions require a current version check before each action.',
              ),
              if (_failedSources.contains('rules'))
                const Text('Current permissions unavailable.')
              else
                for (final row in data as List)
                  if (row['enabled'] == true && !_expired(row)) ...[
                    Text(
                      'Purpose: ${words(row['scope'])}; version ${row['version']}',
                    ),
                    Text(
                      'Configured actions: ${(row['allowed_action_ids'] as List? ?? []).map(words).join(', ')}',
                    ),
                    Text('Expiry: ${displayDate(row['expires_at'])}'),
                  ],
              TextButton(
                onPressed: () => context.go('/admin/standing-rules'),
                child: const Text('Open standing rules'),
              ),
            ],
          ),
        ),
        _source(
          'models',
          'Which model is live?',
          (data) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Live version: ${data['deployed'] ?? 'Model unavailable'}'),
              if (data['deployed'] == null)
                const Text('Evaluation unavailable.')
              else if (data['versions'] is List)
                for (final version in data['versions'])
                  if (version is Map && version['version'] == data['deployed'])
                    _evaluation(version),
              const Text(
                'A registry entry does not establish model use in a run.',
              ),
              TextButton(
                onPressed: () => context.go('/admin/models'),
                child: const Text('Open models and datasets'),
              ),
            ],
          ),
        ),
      ] else
        _source('usage', 'Preparation usage', (data) {
          final usage = data['ai_usage'];
          if (usage is! Map || usage['available'] != true) {
            return const Text('Usage unavailable');
          }
          return _facts({
            'Period': usage['month'],
            'Requests': usage['requests'],
            'Errors': usage['errors'],
            'Input tokens': usage['prompt_tokens'],
            'Output tokens': usage['completion_tokens'],
          });
        }),
    ],
  );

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
            'companies' => 'Company verification',
            'jobs' => 'Job review',
            'trace' => 'Agent traces',
            'models' => 'Models & datasets',
            'overview' => 'Admin overview',
            'monitoring' => 'Alerts & API usage',
            'standing-rules' => 'Standing rules',
            'bug-reports' => 'Bug reports',
            'reviews' => 'Review list',
            _ =>
              '${widget.page[0].toUpperCase()}${widget.page.substring(1).replaceAll('-', ' ')}',
          },
          subtitle: switch (widget.page) {
            'companies' => "Check each company's details and proof before recruiters can post jobs.",
            'jobs' => 'Read job details and check findings before deciding whether to publish.',
            'trace' =>
              'Inspect recorded steps and outcomes for each preparation run.',
            'models' => 'The live model changes only when you confirm it here.',
            'overview' =>
              'Check pending reviews, service status and recent activity.',
            'monitoring' =>
              'Check service alerts and monthly preparation usage.',
            'standing-rules' =>
              'Review the permissions and expiry of each standing rule.',
            'bug-reports' =>
              'Read reported problems and update their progress.',
            'reviews' =>
              'Open a company check, job review or recorded patrol notice.',
            'users' => 'Find an account and review its role and access.',
            _ => 'Review the records for this admin area.',
          },
        ),
        if (_busy) const LinearProgressIndicator(),
        if (_error != null) Text('$_error Not refreshed.'),
        if (_refreshed != null)
          Text(
            'Last successful refresh: ${displayDate(_refreshed!.toIso8601String())}',
          ),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            for (final link in {
              'overview': 'Admin overview',
              'trace': 'Agent traces',
              'standing-rules': 'Standing rules',
              'models': 'Models & datasets',
              'monitoring': 'Alerts & API usage',
              'bug-reports': 'Bug reports',
            }.entries)
              if (link.key != widget.page)
                TextButton(
                  onPressed: () => context.go('/admin/${link.key}'),
                  child: Text(link.value),
                ),
          ],
        ),
        if (widget.page == 'overview' || widget.page == 'monitoring')
          _connected(),
        if (widget.page == 'overview' && !ref.watch(sessionProvider).isPreview)
          const HelperOversightCard(),
        if (_data != null && !['overview', 'monitoring'].contains(widget.page))
          widget.page == 'reviews' && _data is Map
              ? _reviews(_data as Map)
              : ['companies', 'jobs'].contains(widget.page)
              ? _queue(_data as List)
              : _value(_data),
        if (_data is List && !['companies', 'jobs'].contains(widget.page))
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
