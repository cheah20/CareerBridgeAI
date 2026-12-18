import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/glass_tokens.dart';
import '../../app/theme/status_palette.dart';

import '../../core/layout/bento.dart';
import '../../core/layout/breakpoints.dart';
import '../../core/widgets/confirm.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/pill_tabs.dart';
import '../../core/widgets/list_parts.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/record_widgets.dart';
import '../../core/widgets/skeleton.dart';
import '../auth/session.dart';
import '../jobs/jobs_api.dart';
import '../jobs/job_widgets.dart';
import '../jobs/resume_viewer.dart';
import 'helper_oversight_card.dart';
import 'admin_table_footer.dart';
import 'admin_accounts_page.dart';
import 'admin_users_page.dart';
import 'admin_overview_page.dart';
import 'critical_alerts.dart';
import 'ong_palette.dart';
import 'trends_export.dart'
    if (dart.library.js_interop) 'trends_export_web.dart';

part 'admin_trace.dart';
part 'admin_accounts.dart';
part 'admin_users.dart';
part 'admin_bug_reports.dart';
part 'admin_standing_rules.dart';
part 'admin_job_review.dart';
part 'admin_company_verification.dart';
part 'admin_review_queue.dart';
part 'admin_review_list.dart';
part 'admin_models.dart';
part 'admin_overview.dart';
part 'admin_alerts.dart';
part 'admin_rejection_trends.dart';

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
  static const _recordPageSize = 50;
  static const _superPages = {
    'trace',
    'models',
    'standing-rules',
    'monitoring',
    'admin-accounts',
  };

  final _queueScroll = ScrollController();
  Timer? _userSearchTimer;
  String? _userRole;
  Map? _userTotals;

  @override
  void dispose() {
    _queueScroll.dispose();
    _userSearchTimer?.cancel();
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
  String _companyStatus = 'all';
  String _search = '';
  bool _sortFindings = false;
  String _findingsFilter = 'all';
  int _page = 0;
  int _pageSize = 5;
  int _datasetPage = 0;
  int _datasetPageSize = 5;
  String _pipeline = 'all';

  void _showError(String message) {
    if (mounted) setState(() => _error = message);
  }

  void _setBusy(bool busy, {bool clearError = false}) {
    if (!mounted) return;
    setState(() {
      _busy = busy;
      if (clearError) _error = null;
    });
  }

  void _searchRecords(String value) => setState(() {
    _search = value;
    _page = 0;
  });

  void _searchUsers(String value) {
    _userSearchTimer?.cancel();
    _generation++;
    setState(() {
      _search = value;
      _page = 0;
      _busy = true;
    });
    _userSearchTimer = Timer(
      const Duration(milliseconds: 300),
      () => _load(refreshUserTotals: false),
    );
  }

  void _filterUserRole(String? role) {
    _userRole = role;
    _page = 0;
    _load(refreshUserTotals: false);
  }

  void _filterFindings(String? value) => setState(() {
    _findingsFilter = value!;
    _page = 0;
  });

  void _filterPipeline(String? value) => setState(() {
    _pipeline = value!;
    _page = 0;
  });

  void _sortByFindings(bool enabled) => setState(() => _sortFindings = enabled);

  String get _path => switch (widget.page) {
    'overview' || 'monitoring' => '/admin/dashboard',
    'trace' => '/admin/agent-traces',
    'admin-accounts' => '/admin/admin-accounts',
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
      _userSearchTimer?.cancel();
      _userRole = null;
      _userTotals = null;
      _sortFindings = false;
      _findingsFilter = 'all';
      _pipeline = 'all';
      _page = 0;
      _data = null;
      _sources.clear();
      _sourceTimes.clear();
      _failedSources.clear();
      _refreshed = null;
      _datasetPage = 0;
      Future.microtask(_load);
    }
  }

  Future<void> _load({bool refreshUserTotals = true}) async {
    _userSearchTimer?.cancel();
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
    final read = ref.read(sessionProvider);
    if (read.role != UserRole.admin || read.adminState != 'active') return;
    final superAdmin = read.isSuperAdmin;
    if (!superAdmin && _superPages.contains(widget.page)) return;
    if (read.isPreview) {
      setState(
        () => _data = switch (widget.page) {
          'overview' || 'monitoring' => {
            'users': 3,
            'active_users': 3,
            'job_seekers': 1,
            'recruiters': 1,
            'admins': 1,
            'applications': 0,
            'applications_by_status': <String, int>{},
            'pending_companies': 1,
            'pending_jobs': 1,
            'ai_usage': {
              'available': true,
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
      if (widget.page == 'monitoring') {
        setState(() {
          _sources['usage'] = _data;
          _sources['alerts'] = <Map>[];
        });
      }
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final api = ref.read(jobsApiProvider);
    if (widget.page == 'overview' || widget.page == 'monitoring') {
      if (widget.page == 'overview' && _sourceTimes.isNotEmpty) {
        ref.invalidate(helperOversightProvider);
      }
      for (final entry
          in {
            'reviews': '/admin/dashboard',
            if (superAdmin) 'patrol': '/admin/patrol',
            if (superAdmin) 'trace': '/admin/agent-traces?limit=5&offset=0',
            if (superAdmin) 'rules': '/admin/standing-rules?limit=50&offset=0',
            if (superAdmin) 'models': '/admin/models',
            'usage': '/admin/dashboard',
            if (superAdmin) 'alerts': '/admin/alerts',
          }.entries.where(
            (entry) => widget.page == 'overview'
                ? entry.key != 'usage'
                : ['alerts', 'usage'].contains(entry.key),
          )) {
        try {
          final result = await api.call(entry.value);
          final listSource = ['trace', 'rules', 'alerts'].contains(entry.key);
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
      final path = Uri(
        path: _path,
        queryParameters: {
          'limit': '$_recordPageSize',
          'offset': '0',
          if (widget.page == 'users') ...{
            if (_search.trim().isNotEmpty) 'q': _search.trim(),
            'role': ?_userRole,
          },
        },
      ).toString();
      final dynamic data;
      if (['companies', 'jobs', 'bug-reports'].contains(widget.page)) {
        final rows = await api.all(
          widget.page == 'bug-reports' ? _path : '$_path?status=all',
        );
        if (rows.length >= 10100) {
          throw const FormatException(
            'Too many records to load complete totals.',
          );
        }
        data = rows;
      } else if (_pagedRecords) {
        final rows = <dynamic>[];
        final endpoint = Uri.parse(path);
        for (var offset = 0; current(); offset += _recordPageSize) {
          final batch = await api.call(
            endpoint
                .replace(
                  queryParameters: {
                    ...endpoint.queryParameters,
                    'offset': '$offset',
                  },
                )
                .toString(),
          ) as List;
          rows.addAll(batch);
          if (batch.length < _recordPageSize ||
              (widget.page != 'users' && offset == 10000)) {
            break;
          }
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
      if (current() &&
          widget.page == 'users' &&
          (refreshUserTotals || _userTotals == null)) {
        final totals = await api.call('/admin/dashboard') as Map;
        if (current()) setState(() => _userTotals = totals);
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
    final selected =
        row['name'] ??
        row['title'] ??
        row['full_name'] ??
        row['version'] ??
        'Selected record';
    final yes = await confirmAction(
      context,
      title: '$label?',
      detail: 'Selected: $selected\n${body.entries.map((e) => '${_sentence(e.key)}: ${e.key == 'expires_at'
              ? displayDate(e.value)
              : e.value is bool
              ? (e.value == true ? 'Yes' : 'No')
              : e.value is List
              ? (e.value as List).map(_ruleLabel).join(', ')
              : e.key == 'duty'
              ? _ruleLabel(e.value)
              : fieldLabel(e.value)}').join('\n')}',
    );
    if (!yes || !mounted) return;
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
        title: ModalTitle(title),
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

  String _sentence(dynamic value) {
    final text = words(value);
    return text.isEmpty
        ? 'Not provided'
        : '${text[0].toUpperCase()}${text.substring(1)}';
  }

  String _text(dynamic value) => value == null ? 'Not provided' : '$value';

  Widget _recordCard({
    required String title,
    Widget? status,
    required Map<String, dynamic> facts,
    dynamic reference,
    List<Widget> actions = const [],
  }) => GlassCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.sectionHeading
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              ?status,
            ],
          ),
        ),
        KeyFactsGrid(facts: facts, singleRow: true),
        if (reference != null || actions.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (reference != null) _copyReference(reference),
              ...actions,
            ],
          ),
        ],
      ],
    ),
  );

  Widget _kpis(Map<String, (String, String)> cards) {
    final tiles = [
      for (final entry in cards.entries)
        Card(
          color: _companyStatus == entry.key
              ? GlassTokens.of(context).selected
              : GlassTokens.of(context).card,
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
                  // Half-width tiles on a phone put the chip under the label.
                  Flex(
                    direction: ScreenSize.of(context).isCompact ? Axis.vertical : Axis.horizontal,
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (ScreenSize.of(context).isCompact)
                        Text(entry.value.$1)
                      else
                        Expanded(child: Text(entry.value.$1)),
                      if (_companyStatus == entry.key)
                        const Chip(
                          backgroundColor: StatusPalette.infoBackground,
                          side: BorderSide.none,
                          label: Text(
                            'Viewing',
                            style: TextStyle(
                              fontSize: 11,
                              color: StatusPalette.infoText,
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
    ];
    if (ScreenSize.of(context).isCompact) return _pairs(tiles);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [for (final tile in tiles) Expanded(child: tile)],
      ),
    );
  }

  bool get _pagedRecords => const [
    'users',
    'admin-accounts',
    'trace',
    'standing-rules',
    'deletion-requests',
  ].contains(widget.page);

  Widget _pagination(int total, String noun) => AdminTableFooter(
    total: total,
    noun: noun,
    plural: noun == 'company' ? 'companies' : null,
    page: _page,
    pageSize: _pageSize,
    sizes: const [5, 10, 20],
    onPage: (page) => setState(() => _page = page),
    onSize: (size) => setState(() {
      _pageSize = size;
      _page = 0;
    }),
  );

  void _setDatasetPage(int page) => setState(() => _datasetPage = page);

  void _setDatasetPageSize(int size) => setState(() {
    _datasetPageSize = size;
    _datasetPage = 0;
  });

  List<T> _pageRows<T>(List<T> rows) => _slice(rows, _page, _pageSize);

  Widget _recordTable(List<String> headings, List<DataRow> rows) {
    // A phone gets one block per row, so the action button stays on screen.
    if (ScreenSize.of(context).isCompact) {
      return Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, row) in rows.indexed)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  border: i == 0
                      ? null
                      : Border(top: BorderSide(color: Theme.of(context).dividerColor)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 10,
                  children: [
                    row.cells.first.child,
                    Wrap(
                      spacing: 20,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.end,
                      children: [
                        for (final (j, cell) in row.cells.indexed.skip(1))
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                headings[j],
                                style: TextStyle(fontSize: 12, color: GlassTokens.of(context).textFaint),
                              ),
                              const SizedBox(height: 4),
                              cell.child,
                            ],
                          ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
    }
    return Card(
    child: LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: constraints.maxWidth),
          child: DataTable(
            horizontalMargin: 16,
            columnSpacing: 16,
            dataRowMinHeight: 48,
            dataRowMaxHeight: double.infinity,
            columns: [
              for (final heading in headings) DataColumn(label: Text(heading)),
            ],
            rows: rows,
          ),
        ),
      ),
    ),
  );
  }

  DataCell _dateCell(dynamic timestamp) =>
      DataCell(Text(displayDate(timestamp), maxLines: 1, softWrap: false));

  Widget _rowAction(String label, VoidCallback? action) => OutlinedButton(
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(0, 36),
      textStyle: const TextStyle(
        fontFamily: appFont,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12),
    ),
    onPressed: action,
    child: Text(label),
  );

  bool get _ownerPage => const {
    'trace',
    'reviews',
    'bug-reports',
    'monitoring',
    'standing-rules',
  }.contains(widget.page);

  Widget _value(dynamic value) {
    if (value is List) {
      if (widget.page == 'users') return _users(value);
      if (widget.page == 'admin-accounts') return _adminAccounts(value);
      if (widget.page == 'bug-reports') {
        if (value.isEmpty) {
          return const JobEmptyState(
            title: 'No bug reports yet.',
            message: 'Refresh to check for newly submitted reports.',
          );
        }
        return _BugReports(
          records: value.whereType<Map>().toList(),
          busy: _busy,
          details: _bugDetails,
          move: _moveBug,
          table: _bugTable,
        );
      }
      if (value.isEmpty && _ownerPage) {
        final (title, message) = switch (widget.page) {
          'trace' => (
            'No preparation runs yet.',
            'Refresh after a preparation run starts to see its recorded steps.',
          ),
          _ => (
            'No standing rules yet.',
            'Refresh to check whether any rules have been configured.',
          ),
        };
        return JobEmptyState(title: title, message: message);
      }
      if (value.isEmpty) {
        return const JobEmptyState(
          title: 'Nothing to review.',
          message: 'Records appear here when they are available.',
        );
      }
      if (widget.page == 'standing-rules') return _rules(value);
      if (widget.page == 'trace') {
        return _traceTable(value.whereType<Map>().toList());
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, row) in value.whereType<Map>().indexed) ...[
            if (index > 0) const SizedBox(height: Gaps.card),
            switch (widget.page) {
              'deletion-requests' => GlassCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 12,
                  children: [
                    CardHeader(
                      title: '${row['full_name'] ?? 'Name unavailable'}',
                      status: statusChip(row['account_status']),
                    ),
                    KeyFactsGrid(
                      facts: {
                        'Requested': displayDate(row['deletion_requested_at']),
                        'Disable after': displayDate(row['disable_after']),
                      },
                    ),
                  ],
                ),
              ),
              _ => const Text('Records unavailable.'),
            },
          ],
        ],
      );
    }
    if (value is Map && widget.page == 'models') return _models(value);
    return const Text('Records unavailable.');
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

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (session.role != UserRole.admin || session.adminState != 'active') {
      return const Text('You do not have access to this page.');
    }
    if (!session.isSuperAdmin && _superPages.contains(widget.page)) {
      return const Text('You do not have access to this page.');
    }
    final superAdmin = session.isSuperAdmin;
    if (session.isPreview && widget.preview != null) return widget.preview!;
    final refreshed = _sourceTimes.values.fold<DateTime?>(
      _refreshed,
      (latest, time) => latest == null || time.isAfter(latest) ? time : latest,
    );
    final page = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          kicker:
              _ownerPage ||
                  [
                    'companies',
                    'jobs',
                    'models',
                    'rejection-trends',
                  ].contains(widget.page)
              ? ''
              : 'Admin',
          trailing: widget.page == 'rejection-trends' && _data is List
              ? FilledButton(
                  onPressed: () => _exportTrends((_data as List).cast<Map>()),
                  child: const Text('Export anonymized CSV'),
                )
              : [
                  'companies',
                  'jobs',
                  'models',
                  'rejection-trends',
                ].contains(widget.page)
              ? null
              : Wrap(
                  spacing: 8,
                  children: [
                    if (widget.page == 'reviews' && superAdmin)
                      OutlinedButton(
                        onPressed: () => context.go('/admin/trace'),
                        child: const Text('View agent traces'),
                      ),
                    AvailableAction(
                      label: 'Refresh',
                      onPressed: _busy ? null : _load,
                    ),
                  ],
                ),
          title: switch (widget.page) {
            'companies' => 'Company verification',
            'jobs' => 'Job review',
            'trace' => 'Agent traces',
            'models' => 'AI models & datasets',
            'overview' => 'Admin dashboard',
            'users' => 'Users and roles',
            'admin-accounts' => 'Admin accounts',
            'monitoring' => 'Alerts & API usage',
            'standing-rules' => 'Standing rules',
            'bug-reports' => 'Bug reports',
            'reviews' => 'Review list',
            'rejection-trends' => 'Rejection reasons trends',
            _ =>
              '${widget.page[0].toUpperCase()}${widget.page.substring(1).replaceAll('-', ' ')}',
          },
          refreshNote: _ownerPage && refreshed != null
              ? 'Last successful refresh: ${displayDate(refreshed.toIso8601String())}'
              : null,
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
            'rejection-trends' =>
              'Counts are aggregated and small groups are hidden.',
            'users' => 'Find an account and review its role and access.',
            'admin-accounts' =>
              'Create admin accounts, reset a temporary password or unlock an expired one.',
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
        if (!_ownerPage &&
            refreshed != null &&
            ![
              'companies',
              'jobs',
              'models',
              'rejection-trends',
            ].contains(widget.page))
          Padding(
            padding: EdgeInsets.only(
              bottom: widget.page == 'reviews' ? 0 : Gaps.card,
            ),
            child: Text(
              'Last successful refresh: ${displayDate(refreshed.toIso8601String())}',
            ),
          ),
        if (widget.page == 'overview') ...[
          if (_failedSources.contains('reviews'))
            const Text('Not refreshed. Dashboard source unavailable.'),
          if (superAdmin)
            CriticalAlerts(
              (_sources['alerts'] as List? ?? const []).cast<Map>(),
            ),
          AdminOverviewPage(
            dashboard: (_sources['reviews'] ?? _data) as Map?,
            models: superAdmin ? _sources['models'] as Map? : null,
            live: true,
            showAi: superAdmin,
          ),
          const SizedBox(height: Gaps.card),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              onPressed: () => context.go('/admin/reviews'),
              child: const Text('Open review list'),
            ),
          ),
          const SizedBox(height: Gaps.card),
        ],
        if (widget.page == 'overview' && superAdmin) _connected(),
        if (widget.page == 'monitoring') _monitoring(),
        if (widget.page == 'overview' && superAdmin && !session.isPreview) ...[
          const SizedBox(height: Gaps.card),
          const HelperOversightCard(),
        ],
        if (_data != null &&
            ![
              'overview',
              'monitoring',
              'rejection-trends',
            ].contains(widget.page))
          widget.page == 'reviews' && _data is Map
              ? _reviews(_data as Map)
              : ['companies', 'jobs'].contains(widget.page)
              ? _queue(_data as List)
              : _value(
                  _pagedRecords
                      ? _slice(_data as List, _page, _recordPageSize)
                      : _data,
                ),
        if (widget.page == 'rejection-trends' && _data is List)
          _RejectionTrends(records: (_data as List).cast<Map>()),
        if (_data is List && _pagedRecords)
          AdminTableFooter(
            total: (_data as List).length,
            noun: switch (widget.page) {
              'users' => 'account',
              'admin-accounts' => 'admin account',
              'trace' => 'preparation run',
              'standing-rules' => 'standing rule',
              _ => 'deletion request',
            },
            page: _page,
            pageSize: _recordPageSize,
            sizes: const [_recordPageSize],
            onPage: _busy ? null : (page) => setState(() => _page = page),
          ),
      ],
    );
    if (![
      'companies',
      'jobs',
      'models',
      'rejection-trends',
    ].contains(widget.page)) {
      return page;
    }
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
              TextStyle(
                fontFamily: appFont,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        dataTableTheme: theme.dataTableTheme.copyWith(
          headingRowColor: WidgetStatePropertyAll(
            GlassTokens.of(context).row,
          ),
          headingTextStyle: TextStyle(
            fontFamily: appFont,
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: GlassTokens.of(context).textSub,
          ),
        ),
      ),
      child: page,
    );
  }
}

int _lastPage(int total, int size) => total == 0 ? 0 : (total - 1) ~/ size;

// Keep two tiles per row on a phone.
Widget _pairs(List<Widget> tiles) => Column(
  spacing: 12,
  children: [
    for (var i = 0; i < tiles.length; i += 2)
      IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Expanded(child: tiles[i]),
            Expanded(child: i + 1 < tiles.length ? tiles[i + 1] : const SizedBox()),
          ],
        ),
      ),
  ],
);

List<T> _slice<T>(List<T> rows, int page, int size) => rows
    .skip(page.clamp(0, _lastPage(rows.length, size)) * size)
    .take(size)
    .toList();
