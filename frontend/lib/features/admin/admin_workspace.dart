import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  String _findingsFilter = 'all';
  int _page = 0;
  int _pageSize = 5;
  String _pipeline = 'all';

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
      _findingsFilter = 'all';
      _pipeline = 'all';
      _page = 0;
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
          'models' => {'deployed': null, 'versions': <dynamic>[]},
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
    if (widget.page == 'jobs' && row['draft_version'] != null) {
      body['expected_version'] = row['draft_version'];
    }
    if (widget.page == 'companies' && body['decision'] == 'verified') {
      final confirmed = await _confirmNote(
        title: 'Confirm company approval',
        content: Text(
          '${row['name']} will be marked Verified. Recruiters can submit job postings for review.',
        ),
        minimum: 0,
        fieldLabel: 'Review note',
        confirmation: 'I have verified the registration number and supporting proof documents.',
      );
      if (confirmed == null || !mounted) return;
      await _write(path, method, body);
      return;
    }
    if (widget.page == 'jobs' && body['decision'] == 'published') {
      final needsNote =
          row['company_verified'] != true ||
          (row['check_findings'] as List? ?? []).isNotEmpty;
      final note = await _confirmNote(
        title: '$label?',
        content: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: needsNote ? const Color(0xFFFFF4E5) : null,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            needsNote
                ? "${row['title']} needs a review note because the company is unverified or the check returned findings."
                : "Publish ${row['title']}?",
          ),
        ),
        minimum: needsNote ? 10 : 0,
        fieldLabel: 'Review note',
        confirmation: 'I have reviewed the job description and check findings and approve publishing this listing.',
      );
      if (note == null || !mounted) return;
      if (note.isNotEmpty) body['note'] = note;
      await _write(path, method, body);
      return;
    }
    if (body['decision'] == 'rejected') {
      var reason = '';
      final company = widget.page == 'companies';
      final categories = company
          ? [
              'Invalid or expired SSM certificate',
              'Submitted profile does not match uploaded PDF',
              'Incomplete or unreadable supporting PDF document',
              'Unverifiable business address or personal email domain',
              'Suspected shell or fraudulent company',
            ]
          : ['Job description', 'Requirements', 'Posting details', 'Other'];
      String? category = company ? categories.first : null;
      final form = GlobalKey<FormState>();
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('What needs to change?'),
          content: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: category,
                  items: [
                    for (final value in categories)
                      DropdownMenuItem(value: value, child: Text(value)),
                  ],
                  onChanged: (value) => category = value,
                  validator: (value) =>
                      value == null ? 'Choose a category.' : null,
                  decoration: const InputDecoration(
                    labelText: 'Reason category',
                  ),
                ),
                TextFormField(
                  onChanged: (value) => reason = value.trim(),
                  validator: (value) =>
                      (value ?? '').trim().characters.length < 10
                      ? 'Enter at least 10 characters so the recruiter knows what to change.'
                      : null,
                  maxLength: widget.page == 'companies' ? 2900 : 3000,
                  minLines: 3,
                  maxLines: 5,
                  decoration: const InputDecoration(labelText: 'Reason'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                if (form.currentState!.validate()) Navigator.pop(context, true);
              },
              child: const Text('Confirm Reject'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
      if (company) {
        body['reason'] = '$category: $reason';
      } else {
        body['category'] = category;
        body['note'] = reason;
      }
      await _write(path, method, body);
      return;
    }
    final selected =
        row['name'] ??
        row['title'] ??
        row['full_name'] ??
        row['version'] ??
        'Selected record';
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$label?'),
        content: Text(
          'Selected: $selected\n${body.entries.where((e) => e.key != 'expected_version' || widget.page != 'jobs').map((e) => '${_sentence(e.key)}: ${e.key == 'expires_at'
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
    await _write(path, method, body);
  }

  Future<String?> _confirmNote({
    required String title,
    required Widget content,
    required int minimum,
    required String fieldLabel,
    String? confirmation,
  }) {
    final form = GlobalKey<FormState>();
    var note = '';
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  content,
                  if (minimum > 0) ...[
                    const SizedBox(height: 16),
                    TextFormField(
                      decoration: InputDecoration(labelText: fieldLabel),
                      maxLength: 3000,
                      onChanged: (value) => note = value.trim(),
                      validator: (value) =>
                          (value ?? '').trim().characters.length < minimum
                          ? 'Enter at least $minimum characters.'
                          : null,
                    ),
                  ],
                  if (confirmation != null)
                    FormField<bool>(
                      initialValue: false,
                      validator: (value) => value == true ? null : 'Please confirm that you have reviewed this change.',
                      builder: (field) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          CheckboxListTile(
                            value: field.value,
                            onChanged: field.didChange,
                            title: Text(confirmation),
                          ),
                          if (field.hasError)
                            Text(
                              field.errorText!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(context, note);
            },
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
  }

  Future<void> _write(
    String path,
    String method,
    Map<String, dynamic> body,
  ) async {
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
        title: Text('${words(row['scope'])} rule · Version ${row['version']}'),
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

  Future<void> _jobDetails(Map row) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: PageHeader(
        kicker: '${row['company_name'] ?? 'Job review'}',
        title: '${row['title']}',
        subtitle: 'Review the posting and the check findings before deciding.',
      ),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: statusChip(row['status']),
              ),
              if ('${row['description'] ?? ''}'.trim().isNotEmpty)
                SelectableText('${row['description']}'),
              _facts({
                'Location': row['location'],
                'Work mode': words(row['work_mode']),
                'Work type': words(row['work_type']),
                'Required skills': (row['required_skills'] as List?)?.join(
                  ', ',
                ),
                'Closing date': row['application_deadline'] == null
                    ? null
                    : displayDate(row['application_deadline']),
              }),
              const CardHeader(title: 'Check findings'),
              if ((row['check_findings'] as List? ?? []).isEmpty)
                const Text('The check returned no findings.'),
              for (final finding in row['check_findings'] as List? ?? [])
                ListTile(
                  title: Text('${finding['text']}'),
                  subtitle: Text('${finding['why']}'),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    ),
  );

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
          title: const Text('Company profile and proof'),
          content: SizedBox(
            width: 1000,
            height: 600,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const CardHeader(title: 'Submitted company details'),
                        _facts({
                          'Company': row['name'],
                          'Registration number': row['registration_no'],
                          'Industry': row['industry'],
                          'Location': row['location'],
                          'Contact person': row['contact_person'],
                          'Reference': row['id'],
                        }),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 20),
                Expanded(
                  flex: 2,
                  child: mime.startsWith('image/')
                      ? Image.memory(response.bodyBytes)
                      : ResumeViewer(bytes: response.bodyBytes, mime: mime),
                ),
              ],
            ),
          ),
          actions: [
            if (['pending', 're_review'].contains(row['verification_status']))
              for (final approve in [true, false])
                OutlinedButton(
                  onPressed: () {
                    Navigator.pop(context);
                    _act(
                      row,
                      approve ? 'Approve' : 'Reject',
                      '/admin/companies/${row['id']}/review',
                      {'decision': approve ? 'verified' : 'rejected'},
                    );
                  },
                  child: Text(approve ? 'Approve' : 'Reject'),
                ),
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
          ] else if (page == 'bug-reports') ...[
            Text(
              _text(row['description']),
              style: Theme.of(context).textTheme.titleMedium,
            ),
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
          _copyReference(row['id']),
          Wrap(spacing: 8, runSpacing: 8, children: _actions(row)),
        ],
      ),
    );
  }

  Widget _kpis(Map<String, (String, String)> cards) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final entry in cards.entries) ...[
          if (entry.key != cards.keys.first) const SizedBox(width: 12),
          Expanded(
            child: Card(
              color: _companyStatus == entry.key
                  ? const Color(0xFFF8FAFF)
                  : Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(
                  width: _companyStatus == entry.key ? 2 : 1,
                  color: _companyStatus == entry.key
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).dividerColor,
                ),
              ),
              child: InkWell(
                onTap: () => setState(() {
                  _companyStatus = entry.key;
                  _page = 0;
                }),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: Text(entry.value.$1)),
                          if (_companyStatus == entry.key)
                            const Chip(
                              backgroundColor: Color(0xFFE7EEFB),
                              side: BorderSide.none,
                              label: Text(
                                'Viewing',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF1F4FA8),
                                ),
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                        ],
                      ),
                      Text(
                        entry.value.$2,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      Text(switch (entry.key) {
                        'all' => 'Click to view all',
                        'pending' => 'Needs admin action',
                        'verified' => 'Verified employers',
                        'rejected' => 'Failed verification',
                        'findings' => 'Checks to review',
                        'active' => 'Currently in use',
                        'pipeline' => 'Live version',
                        _ => 'Available for deploy or rollback',
                      }, style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    ),
  );

  Widget _pagination(int total) {
    final pages = (total / _pageSize).ceil();
    final current = pages == 0 ? 0 : _page.clamp(0, pages - 1);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Showing ${total == 0 ? 0 : current * _pageSize + 1} to ${(current * _pageSize + _pageSize).clamp(0, total)} of $total',
          ),
          const Text('Rows per page'),
          DropdownButton<int>(
            value: _pageSize,
            items: [
              for (final size in [5, 10, 20])
                DropdownMenuItem(value: size, child: Text('$size')),
            ],
            onChanged: (size) => setState(() {
              _pageSize = size!;
              _page = 0;
            }),
          ),
          OutlinedButton(
            onPressed: current == 0
                ? null
                : () => setState(() => _page = current - 1),
            child: const Text('Prev'),
          ),
          for (var page = 0; page < pages; page++)
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                backgroundColor: page == current
                    ? Theme.of(context).colorScheme.primary
                    : null,
                foregroundColor: page == current ? Colors.white : null,
              ),
              onPressed: () => setState(() => _page = page),
              child: Text('${page + 1}'),
            ),
          OutlinedButton(
            onPressed: current + 1 >= pages
                ? null
                : () => setState(() => _page = current + 1),
            child: const Text('Next'),
          ),
        ],
      ),
    );
  }

  List<T> _pageRows<T>(List<T> rows) {
    final pages = (rows.length / _pageSize).ceil();
    final current = pages == 0 ? 0 : _page.clamp(0, pages - 1);
    return rows.skip(current * _pageSize).take(_pageSize).toList();
  }

  Widget _queue(List data) {
    final companies = widget.page == 'companies';
    int findings(Map row) => (row['check_findings'] as List? ?? []).length;
    bool waiting(Map row) => companies
        ? ['pending', 're_review'].contains(row['verification_status'])
        : row['status'] == 'pending_review';
    final cards = companies
        ? <String, (String, String)>{
            'all': ('All submissions', '${data.length}'),
            'pending': (
              'Waiting review',
              '${data.where((r) => waiting(r)).length}',
            ),
            'verified': (
              'Approved',
              '${data.where((r) => r['verification_status'] == 'verified').length}',
            ),
            'rejected': (
              'Rejected',
              '${data.where((r) => r['verification_status'] == 'rejected').length}',
            ),
          }
        : <String, (String, String)>{
            'all': ('All job posts', '${data.length}'),
            'pending': (
              'Waiting review',
              '${data.where((r) => waiting(r)).length}',
            ),
            'findings': (
              'Has check findings',
              '${data.where((r) => findings(r) > 0).length}',
            ),
          };
    final query = _search.trim().toLowerCase();
    final rows = data.where((r) {
      final matches =
          _companyStatus == 'all' ||
          (_companyStatus == 'pending' && waiting(r)) ||
          (companies && r['verification_status'] == _companyStatus) ||
          (!companies && _companyStatus == 'findings' && findings(r) > 0);
      return (widget.recordId == null || r['id'] == widget.recordId) &&
          matches &&
          (companies ||
              _findingsFilter == 'all' ||
              (_findingsFilter == 'has') == (findings(r) > 0)) &&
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
    final contact = companies && data.any((r) => r['contact_person'] != null);
    Widget text(dynamic value) => Text('${value ?? 'Not recorded'}');
    Widget mono(dynamic value) => Chip(
      label: Text(
        '${value ?? 'Not recorded'}',
        style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
      ),
    );
    Widget decisions(Map row) => Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        if (waiting(row))
          for (final approve in [true, false])
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: approve
                    ? const Color(0xFF04694B)
                    : Theme.of(context).colorScheme.error,
                side: BorderSide(
                  color: approve
                      ? const Color(0xFF04694B)
                      : Theme.of(context).colorScheme.error,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                visualDensity: VisualDensity.compact,
              ),
              onPressed: _busy
                  ? null
                  : () => _act(
                      row,
                      approve ? 'Approve' : 'Reject',
                      '/admin/${widget.page}/${row['id']}/review',
                      {
                        'decision': approve
                            ? (companies ? 'verified' : 'published')
                            : 'rejected',
                      },
                    ),
              child: Text(approve ? 'Approve' : 'Reject'),
            ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _kpis(cards),
        const SizedBox(height: 24),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            companies
                                ? 'Verification queue'
                                : 'Job review queue',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          Chip(
                            label: Text(
                              'Displaying: ${cards[_companyStatus]?.$1 ?? 'All'} (${rows.length})',
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    if (!companies)
                      DropdownButton<String>(
                        value: _findingsFilter,
                        items: const [
                          DropdownMenuItem(value: 'all', child: Text('All')),
                          DropdownMenuItem(
                            value: 'has',
                            child: Text('Has findings'),
                          ),
                          DropdownMenuItem(
                            value: 'none',
                            child: Text('No findings'),
                          ),
                        ],
                        onChanged: (value) => setState(() {
                          _findingsFilter = value!;
                          _page = 0;
                        }),
                      ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 280,
                      child: TextField(
                        key: ValueKey(widget.page),
                        decoration: InputDecoration(
                          labelText: companies
                              ? 'Search company or registration number'
                              : 'Search title or company',
                        ),
                        onChanged: (value) => setState(() {
                          _search = value;
                          _page = 0;
                        }),
                      ),
                    ),
                  ],
                ),
                if (!companies) ...[
                  const Text('Prepared automatically'),
                  const Text(
                    'Zero findings means no implemented check triggered.',
                  ),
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
                ],
                if (rows.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(28),
                    child: Text(
                      'No records match the selected filter or search.',
                    ),
                  )
                else
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final width = constraints.maxWidth < 900
                          ? 900.0
                          : constraints.maxWidth;
                      final headings = [
                        companies ? 'Company profile' : 'Job title',
                        companies ? 'Registration number' : 'Location',
                        if (contact) 'Contact person',
                        companies ? 'Proof documents' : 'Check findings',
                        if (companies) 'Submitted',
                        'Status',
                        'Actions',
                      ];
                      final fractions = companies
                          ? (contact
                                ? [0.20, 0.13, 0.12, 0.13, 0.13, 0.11, 0.18]
                                : [0.23, 0.15, 0.15, 0.14, 0.12, 0.21])
                          : [0.25, 0.13, 0.28, 0.12, 0.22];
                      final usable = width - 20 - 12 * (headings.length - 1);
                      Widget cell(int index, Widget child) => SizedBox(
                        width: usable * fractions[index],
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: child,
                        ),
                      );
                      return Scrollbar(
                        controller: _queueScroll,
                        thumbVisibility: true,
                        child: SingleChildScrollView(
                          controller: _queueScroll,
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.only(bottom: 14),
                          child: SizedBox(
                            width: width,
                            child: DataTable(
                              horizontalMargin: 10,
                              columnSpacing: 12,
                              dataRowMinHeight: 90,
                              dataRowMaxHeight: double.infinity,
                              columns: [
                                for (final (i, heading) in headings.indexed)
                                  DataColumn(label: cell(i, Text(heading))),
                              ],
                              rows: [
                                for (final row in _pageRows(rows))
                                  DataRow(
                                    cells: [
                                      DataCell(
                                        cell(
                                          0,
                                          Column(
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              if (companies)
                                                TextButton(
                                                  onPressed: _busy
                                                      ? null
                                                      : () => _proof(row),
                                                  child: Text(
                                                    _text(row['name']),
                                                    style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                    ),
                                                  ),
                                                )
                                              else
                                                TextButton(
                                                  onPressed: () =>
                                                      _jobDetails(row),
                                                  child: Text(
                                                    _text(row['title']),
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
                                                    Text('${row[field]}'),
                                                if (row['verification_status'] ==
                                                        'rejected' &&
                                                    row['rejection_reason'] !=
                                                        null)
                                                  Container(
                                                    padding:
                                                        const EdgeInsets.all(8),
                                                    color: Theme.of(context)
                                                        .colorScheme
                                                        .errorContainer,
                                                    child: Text(
                                                      'Rejection reason: ${row['rejection_reason']}',
                                                    ),
                                                  ),
                                              ] else ...[
                                                Text('${row['id']}'),
                                                text(row['company_name']),
                                                if (row['company_verified'] !=
                                                    true)
                                                  const StatusChip(
                                                    label: 'Unverified company',
                                                  ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ),
                                      DataCell(
                                        cell(
                                          1,
                                          companies
                                              ? mono(row['registration_no'])
                                              : text(row['location']),
                                        ),
                                      ),
                                      if (contact)
                                        DataCell(
                                          cell(2, text(row['contact_person'])),
                                        ),
                                      DataCell(
                                        cell(
                                          contact ? 3 : 2,
                                          companies
                                              ? Align(
                                                  alignment:
                                                      Alignment.centerLeft,
                                                  child: ActionChip(
                                                    label: Text(
                                                      '${row['proof_file_name'] ?? 'View proof'}',
                                                    ),
                                                    onPressed: _busy
                                                        ? null
                                                        : () => _proof(row),
                                                  ),
                                                )
                                              : Column(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    if (findings(row) == 0)
                                                      const Text('No findings'),
                                                    for (final finding
                                                        in row['check_findings']
                                                                as List? ??
                                                            []) ...[
                                                      Tooltip(
                                                        message:
                                                            '${finding['text']}\n${finding['why']}',
                                                        child: Text(
                                                          '• ${finding['text']}',
                                                        ),
                                                      ),
                                                      if (finding['field'] !=
                                                              null ||
                                                          finding['level'] !=
                                                              null)
                                                        Chip(
                                                          label: Text(
                                                            fieldLabel(
                                                              '${finding['field'] ?? finding['level']}',
                                                            ),
                                                          ),
                                                        ),
                                                    ],
                                                  ],
                                                ),
                                        ),
                                      ),
                                      if (companies)
                                        DataCell(
                                          cell(
                                            contact ? 4 : 3,
                                            Text(
                                              displayDate(
                                                row['submitted_at'] ??
                                                    row['created_at'],
                                              ),
                                            ),
                                          ),
                                        ),
                                      DataCell(
                                        cell(
                                          headings.length - 2,
                                          statusChip(
                                            row[companies
                                                ? 'verification_status'
                                                : 'status'],
                                          ),
                                        ),
                                      ),
                                      DataCell(
                                        cell(
                                          headings.length - 1,
                                          decisions(row),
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
                _pagination(rows.length),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _value(dynamic value) {
    if (value is List) {
      if (value.isEmpty) {
        return const JobEmptyState(
          title: 'Nothing to review.',
          message: 'Records appear here when they are available.',
        );
      }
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
    if (value is Map && widget.page == 'models') return _models(value);
    return const Text('Records unavailable.');
  }

  static const _metrics = {
    'accuracy': 'Accuracy',
    'precision_macro': 'Precision',
    'recall_macro': 'Recall',
    'f1_macro': 'F1 score',
    'top3_accuracy': 'Top three accuracy',
  };

  Map _scores(Map? row) => row?['metrics'] as Map? ?? {};

  Map<String, String> _recordedScores(Map? row, [Map? other]) => {
    for (final key in {
      ..._metrics.keys,
      ..._scores(row).keys,
      ..._scores(other).keys,
    })
      _metrics[key] ?? words(key): _scores(row)[key] is num
          ? '${_scores(row)[key]}'
          : 'Not recorded',
  };

  Future<void> _switchModel(
    Map? live,
    Map target, {
    bool rollback = false,
  }) async {
    final before = _scores(live);
    final after = _scores(target);
    final needsReason =
        rollback ||
        {..._metrics.keys, ...before.keys, ...after.keys}.any(
          (key) =>
              before[key] is! num ||
              after[key] is! num ||
              after[key] < before[key],
        );
    Widget comparison(String heading, Map? row, Map? other) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CardHeader(title: heading),
        Text('Version ${row?['version'] ?? 'unavailable'}'),
        if (_scores(row).values.any((value) => value is num)) ...[
          for (final metric in _recordedScores(row, other).entries)
            if (metric.value != 'Not recorded')
              Text('${metric.key}: ${metric.value}'),
        ] else
          const Chip(label: Text('Not recorded')),
      ],
    );
    final reason = await _confirmNote(
      title: rollback
          ? 'Roll back to ${target['version']}?'
          : 'Deploy ${target['version']}?',
      minimum: 10,
      fieldLabel: 'Reason',
      confirmation: 'I confirm switching the active model for this pipeline.',
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: comparison('Current version', live, target)),
              const SizedBox(width: 16),
              Expanded(child: comparison('Target version', target, live)),
            ],
          ),
          if (needsReason) ...[
            const SizedBox(height: 12),
            const Text('Enter a reason because a score is lower or missing.'),
          ],
        ],
      ),
    );
    if (reason == null || !mounted) return;
    await _write(
      rollback
          ? '/admin/models/rollback'
          : "/admin/models/${target['version']}/deploy",
      'POST',
      {
        'current_version': live?['version'],
        'target_version': target['version'],
        'reason': reason,
      },
    );
  }

  Future<void> _modelDetails(Map row) {
    final data = _data as Map;
    final live = (data['versions'] as List? ?? [])
        .whereType<Map>()
        .where((version) => version['version'] == data['deployed'])
        .firstOrNull;
    final rollback = row['version'] == data['rollback_to'];
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          '${row['version']} · ${row['algorithm'] ?? 'Not recorded'}',
        ),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _facts({
                  'Method': row['algorithm'],
                  'Pipeline': row['pipeline'],
                  'Dataset': row['dataset'],
                  'Trained': displayDate(row['created_at']),
                }),
                _modelMetrics(row),
                if (row['notes'] != null) Text('${row['notes']}'),
                if (row['features'] != null)
                  Text('Recorded inputs: ${row['features']}'),
              ],
            ),
          ),
        ),
        actions: [
          StatusChip(
            label: row['version'] == data['deployed'] ? 'Active' : 'Standby',
          ),
          if (row['version'] != data['deployed'])
            OutlinedButton(
              onPressed: () {
                Navigator.pop(context);
                _switchModel(live, row, rollback: rollback);
              },
              child: Text(rollback ? 'Roll back' : 'Deploy'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _modelMetrics(Map row, {bool accuracy = true, bool pills = true}) {
    final scores = _scores(row);
    String percent(num value) => '${(value * 100).toStringAsFixed(1)}%';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (accuracy && scores['accuracy'] is! num)
          const Chip(label: Text('Not recorded')),
        if (accuracy && scores['accuracy'] is num) ...[
          Text(percent(scores['accuracy'])),
          SizedBox(
            width: 130,
            child: LinearProgressIndicator(
              value: (scores['accuracy'] as num).toDouble().clamp(0, 1),
            ),
          ),
        ],
        if (pills)
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final metric in {
                'precision_macro': 'P',
                'recall_macro': 'R',
                'f1_macro': 'F1',
              }.entries)
                if (scores[metric.key] is num)
                  Chip(
                    label: Text(
                      '${metric.value}: ${percent(scores[metric.key])}',
                    ),
                  ),
            ],
          ),
      ],
    );
  }

  Widget _models(Map value) {
    final versions = (value['versions'] as List? ?? [])
        .whereType<Map>()
        .toList();
    final live = versions
        .where((row) => row['version'] == value['deployed'])
        .firstOrNull;
    final pipelines = versions
        .map((row) => '${row['pipeline'] ?? 'Resume career categories'}')
        .toSet();
    final rows = versions.where((row) {
      final active = row['version'] == value['deployed'];
      final pipeline = '${row['pipeline'] ?? 'Resume career categories'}';
      return (_companyStatus == 'all' ||
              (_companyStatus == 'active' && active) ||
              (_companyStatus == 'standby' && !active) ||
              (_companyStatus == 'pipeline' &&
                  pipeline ==
                      (live?['pipeline'] ?? 'Resume career categories'))) &&
          (_pipeline == 'all' || pipeline == _pipeline) &&
          '${row['version']} ${row['algorithm']} ${row['dataset']} $pipeline'
              .toLowerCase()
              .contains(_search.trim().toLowerCase());
    }).toList();
    final datasets = <String, Map>{};
    for (final row in versions) {
      if ('${row['dataset'] ?? ''}'.trim().isNotEmpty) {
        datasets.putIfAbsent(
          '${row['dataset']}|${row['dataset_source']}',
          () => row,
        );
      }
    }
    Widget text(dynamic value) => Text('${value ?? 'Not recorded'}');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _kpis({
          'all': ('Total model versions', '${versions.length}'),
          'active': (
            'Active in use',
            '${versions.where((r) => r['version'] == value['deployed']).length}',
          ),
          'pipeline': (
            'Resume career categories',
            '${value['deployed'] ?? 'Not recorded'}',
          ),
          'standby': (
            'Standby or rollback ready',
            '${versions.where((r) => r['version'] != value['deployed']).length}',
          ),
        }),
        const SizedBox(height: 24),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'AI Model Version Registry',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          Chip(
                            label: Text(
                              'Displaying: ${_companyStatus == 'all' ? 'All model versions' : _companyStatus} (${rows.length})',
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    DropdownButton<String>(
                      value: _pipeline,
                      items: [
                        const DropdownMenuItem(
                          value: 'all',
                          child: Text('All pipelines'),
                        ),
                        for (final pipeline in pipelines)
                          DropdownMenuItem(
                            value: pipeline,
                            child: Text(pipeline),
                          ),
                      ],
                      onChanged: (value) => setState(() {
                        _pipeline = value!;
                        _page = 0;
                      }),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 260,
                      child: TextField(
                        decoration: const InputDecoration(
                          labelText: 'Search versions, methods or datasets',
                        ),
                        onChanged: (value) => setState(() {
                          _search = value;
                          _page = 0;
                        }),
                      ),
                    ),
                  ],
                ),
                if (rows.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(28),
                    child: Text(
                      'No model versions match the selected filter or search.',
                    ),
                  )
                else
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columnSpacing: 12,
                      horizontalMargin: 12,
                      dataRowMinHeight: 90,
                      dataRowMaxHeight: double.infinity,
                      columns: [
                        for (final heading in [
                          'Version and method',
                          'Task or pipeline',
                          'Accuracy',
                          'P / R / F1',
                          'Trained',
                          'Status',
                          'Actions',
                        ])
                          DataColumn(label: Text(heading)),
                      ],
                      rows: [
                        for (final row in _pageRows(rows))
                          DataRow(
                            color: row == live
                                ? const WidgetStatePropertyAll(
                                    Color(0xFFF2FAF5),
                                  )
                                : null,
                            cells: [
                              DataCell(
                                SizedBox(
                                  width: 160,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12,
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Chip(
                                          label: Text(
                                            '${row['version']}',
                                            style: const TextStyle(
                                              fontFamily: 'monospace',
                                            ),
                                          ),
                                        ),
                                        TextButton(
                                          onPressed: () => _modelDetails(row),
                                          child: Text(
                                            '${row['algorithm'] ?? 'Not recorded'}',
                                          ),
                                        ),
                                        Text(
                                          'Dataset: ${row['dataset'] ?? 'Not recorded'}',
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              DataCell(
                                SizedBox(
                                  width: 100,
                                  child: text(row['pipeline']),
                                ),
                              ),
                              DataCell(
                                SizedBox(
                                  width: 95,
                                  child: _modelMetrics(row, pills: false),
                                ),
                              ),
                              DataCell(
                                SizedBox(
                                  width: 125,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12,
                                    ),
                                    child: _modelMetrics(row, accuracy: false),
                                  ),
                                ),
                              ),
                              DataCell(
                                SizedBox(
                                  width: 95,
                                  child: Text(
                                    row['created_at'] == null
                                        ? 'Not recorded'
                                        : displayDate(row['created_at']),
                                  ),
                                ),
                              ),
                              DataCell(
                                StatusChip(
                                  label: row == live ? 'Active' : 'Standby',
                                ),
                              ),
                              DataCell(
                                SizedBox(
                                  width: 125,
                                  child: Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      OutlinedButton(
                                        onPressed: _busy || row == live
                                            ? null
                                            : () => _switchModel(
                                                live,
                                                row,
                                                rollback:
                                                    row['version'] ==
                                                    value['rollback_to'],
                                              ),
                                        child: Text(
                                          row == live
                                              ? 'In use'
                                              : row['version'] ==
                                                    value['rollback_to']
                                              ? 'Roll back'
                                              : 'Deploy',
                                        ),
                                      ),
                                      OutlinedButton(
                                        onPressed: () => _modelDetails(row),
                                        child: const Text('Details'),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                _pagination(rows.length),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const CardHeader(title: 'Training & Evaluation Datasets'),
                if (datasets.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(28),
                    child: Text(
                      'No datasets recorded. Dataset details appear here when they are recorded in the registry.',
                    ),
                  )
                else
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columnSpacing: 20,
                      dataRowMinHeight: 80,
                      dataRowMaxHeight: double.infinity,
                      columns: [
                        for (final heading in [
                          'Name',
                          'Pipeline',
                          'Records and split',
                          'Licence and source',
                          'Last updated',
                        ])
                          DataColumn(label: Text(heading)),
                      ],
                      rows: [
                        for (final row in datasets.values)
                          DataRow(
                            cells: [
                              DataCell(
                                SizedBox(
                                  width: 180,
                                  child: text(row['dataset']),
                                ),
                              ),
                              DataCell(
                                SizedBox(
                                  width: 120,
                                  child: text(row['pipeline']),
                                ),
                              ),
                              DataCell(
                                SizedBox(
                                  width: 140,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      text(row['dataset_size']),
                                      text(row['dataset_split']),
                                    ],
                                  ),
                                ),
                              ),
                              DataCell(
                                SizedBox(
                                  width: 180,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      text(row['dataset_licence']),
                                      text(row['dataset_source']),
                                    ],
                                  ),
                                ),
                              ),
                              DataCell(
                                SizedBox(
                                  width: 100,
                                  child: Text(
                                    displayDate(row['dataset_updated_at']),
                                  ),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _copyReference(dynamic id) => AvailableAction(
    label: 'Copy reference',
    onPressed: id == null
        ? null
        : () async {
            await Clipboard.setData(ClipboardData(text: '$id'));
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Reference copied.')),
              );
            }
          },
  );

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

  Widget _connected() => LayoutBuilder(
    builder: (context, constraints) => Wrap(
      spacing: 16,
      runSpacing: 16,
      children: [
        SizedBox(
          width: (constraints.maxWidth - 16) / 2,
          child: _source(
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
        ),
        if (widget.page == 'overview') ...[
          SizedBox(
            width: (constraints.maxWidth - 16) / 2,
            child: _source(
              'trace',
              'What was prepared?',
              (data) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if ((data as List).isEmpty)
                    const Text(
                      'No records in this view. Preparation elsewhere is not covered.',
                    ),
                  for (final row in data.take(5)) ...[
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
                    child: const Text('View all traces'),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(
            width: (constraints.maxWidth - 16) / 2,
            child: _source(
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
          ),
          SizedBox(
            width: (constraints.maxWidth - 16) / 2,
            child: _source(
              'models',
              'Which model is live?',
              (data) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Live version: ${data['deployed'] ?? 'Model unavailable'}',
                  ),
                  if (data['deployed'] == null)
                    const Text('Evaluation unavailable.')
                  else if (data['versions'] is List)
                    for (final version in data['versions'])
                      if (version is Map &&
                          version['version'] == data['deployed'])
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
        SizedBox(
          width: (constraints.maxWidth - 16) / 2,
          child: _source('patrol', 'Last patrol check', (data) {
            final pass = data['last_pass'];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Checked: ${displayDate(pass is Map ? pass['at'] : null)}',
                ),
                Text(
                  pass is Map && pass['findings'] is List
                      ? 'Recorded findings: ${(pass['findings'] as List).length}'
                      : 'Patrol findings unavailable.',
                ),
                const Text('Findings reset when the server restarts.'),
              ],
            );
          }),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (session.role != UserRole.admin) {
      return const Text('You do not have access to this page.');
    }
    if (session.isPreview && widget.preview != null) return widget.preview!;
    final page = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          kicker: ['companies', 'jobs', 'models'].contains(widget.page)
              ? ''
              : 'Admin',
          trailing: ['companies', 'jobs', 'models'].contains(widget.page)
              ? null
              : Wrap(
                  spacing: 8,
                  children: [
                    if (widget.page == 'reviews')
                      OutlinedButton(
                        onPressed: () => context.go('/admin/trace'),
                        child: const Text('View agent traces'),
                      ),
                    AvailableAction(
                      label: 'Refresh or retry',
                      onPressed: _busy ? null : _load,
                    ),
                  ],
                ),
          title: switch (widget.page) {
            'companies' => 'Company verification',
            'jobs' => 'Job review',
            'trace' => 'Agent traces',
            'models' => 'AI models & datasets',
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
        if (_error != null)
          JobEmptyState(
            title: 'Not refreshed.',
            message: _error!,
            action: OutlinedButton(
              onPressed: _busy ? null : _load,
              child: const Text('Try again'),
            ),
          ),
        if (_refreshed != null &&
            !['companies', 'jobs', 'models'].contains(widget.page))
          Text(
            'Last successful refresh: ${displayDate(_refreshed!.toIso8601String())}',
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
              AvailableAction(
                label: 'Previous',
                onPressed: _busy || _offset == 0
                    ? null
                    : () {
                        _offset -= 50;
                        _load();
                      },
              ),
              AvailableAction(
                label: 'Next',
                onPressed:
                    _busy || (_data as List).length < 50 || _offset >= 10000
                    ? null
                    : () {
                        _offset += 50;
                        _load();
                      },
              ),
            ],
          ),
      ],
    );
    if (!['companies', 'jobs', 'models'].contains(widget.page)) return page;
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        textTheme: theme.textTheme.copyWith(
          displaySmall: theme.textTheme.displaySmall?.copyWith(
            fontSize: 28,
            fontWeight: FontWeight.w700,
          ),
          titleLarge: theme.textTheme.titleLarge?.copyWith(
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
          bodyMedium: theme.textTheme.bodyMedium?.copyWith(fontSize: 15),
        ),
        cardTheme: theme.cardTheme.copyWith(
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: theme.dividerColor),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: theme.outlinedButtonTheme.style?.copyWith(
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            minimumSize: const WidgetStatePropertyAll(Size(0, 32)),
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            ),
            textStyle: const WidgetStatePropertyAll(
              TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        dataTableTheme: const DataTableThemeData(
          headingRowColor: WidgetStatePropertyAll(Color(0xFFF1F4F8)),
          headingTextStyle: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Color(0xFF4B5563),
          ),
        ),
      ),
      child: page,
    );
  }
}
