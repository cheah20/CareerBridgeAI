part of 'admin_workspace.dart';

const _bugStatuses = {
  'open': 'Open',
  'investigating': 'In progress',
  'resolved': 'Resolved',
  'closed': 'Closed',
};

String _bugTitle(Map row) =>
    '${row['subject'] ?? row['description'] ?? 'Bug report'}';

extension _AdminBugReports on _AdminWorkspaceState {
  Widget _bugTable(List<Map> records) => _recordTable(
    ['Report', 'Status', 'Priority', 'Reporter role', 'Reported', 'Action'],
    [
      for (final row in records)
        DataRow(
          cells: [
            DataCell(
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: Text(
                  _bugTitle(row),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            DataCell(Text(_bugStatuses[row['status']] ?? 'Unavailable')),
            DataCell(Text(fieldLabel(row['severity']))),
            DataCell(Text(fieldLabel(row['reporter_role']))),
            _dateCell(row['created_at']),
            DataCell(
              _rowAction(
                row['status'] == 'open' ? 'Start fix' : 'View report',
                _busy ? null : () => _bugDetails(row),
              ),
            ),
          ],
        ),
    ],
  );

  Future<void> _bugDetails(Map row) async {
    final status = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: ModalTitle(_bugTitle(row)),
        scrollable: true,
        content: SizedBox(
          width: 520,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Gaps.card,
            children: [
              SelectableText(_text(row['description'])),
              for (final (key, label) in [
                ('environment', 'Environment'),
                ('steps_to_reproduce', 'Steps to reproduce'),
                ('expected', 'Expected behavior'),
                ('actual', 'Actual behavior'),
              ])
                if (row[key] case final String value
                    when value.trim().isNotEmpty)
                  SelectableText('$label\n$value'),
            ],
          ),
        ),
        actions: [
          _copyReference(row['id']),
          for (final entry in _bugStatuses.entries)
            if (entry.key != row['status'])
              OutlinedButton(
                onPressed: () => Navigator.pop(context, entry.key),
                child: Text(entry.value),
              ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (mounted && status != null) await _moveBug(row, status);
  }

  Future<void> _moveBug(Map row, String status) async {
    if (_busy || status == row['status']) return;
    if (status == 'resolved') {
      final result = await showDialog<({String category, String note})>(
        context: context,
        builder: (_) => _ResolutionConfirmation(
          title: 'Confirm bug resolution',
          summary: _bugTitle(row),
          categories: const {
            'frontend': 'Fixed and verified in the frontend',
            'backend': 'Fixed and verified in the backend',
            'preparation': 'Fixed in preparation or PDF processing',
            'duplicate': 'Duplicate report',
            'cannot_reproduce': 'Cannot reproduce or working as intended',
          },
          noteLabel: 'Fix summary or verification notes',
          confirmation:
              'I verified this report and confirm it is ready to resolve.',
          reminder: ['high', 'critical'].contains(row['severity'])
              ? 'Retest the reproduction steps before resolving a high-priority report.'
              : null,
        ),
      );
      if (result == null || !mounted) return;
      await _write('/admin/bug-reports/${row['id']}/triage', 'POST', {
        'status': status,
        'category': result.category,
        'note': result.note,
        'confirmed': true,
      });
    } else {
      await _act(
        {'title': _bugTitle(row)},
        _bugStatuses[status]!,
        '/admin/bug-reports/${row['id']}/triage',
        {'status': status},
      );
    }
  }
}

class _BugReports extends StatefulWidget {
  const _BugReports({
    required this.records,
    required this.busy,
    required this.details,
    required this.move,
    required this.table,
  });

  final List<Map> records;
  final bool busy;
  final ValueChanged<Map> details;
  final void Function(Map, String) move;
  final Widget Function(List<Map>) table;

  @override
  State<_BugReports> createState() => _BugReportsState();
}

class _BugReportsState extends State<_BugReports> {
  var _board = true;
  var _urgent = false;
  String? _priority;
  String? _role;
  String? _status;
  var _search = '';
  var _page = 0;

  @override
  Widget build(BuildContext context) {
    final roles = {
      for (final row in widget.records)
        if (row['reporter_role'] case final String role) role: fieldLabel(role),
    };
    final visible = widget.records.where((row) {
      final status = row['status'];
      final priority = row['severity'];
      return (!_urgent ||
              (status == 'open' && ['high', 'critical'].contains(priority))) &&
          (_priority == null || priority == _priority) &&
          (_role == null || row['reporter_role'] == _role) &&
          (_status == null || status == _status) &&
          '${_bugTitle(row)} ${row['description'] ?? ''}'
              .toLowerCase()
              .contains(_search);
    }).toList();
    const pageSize = 10;
    final lastPage = visible.isEmpty ? 0 : (visible.length - 1) ~/ pageSize;
    final page = _page.clamp(0, lastPage);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gaps.card,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: PillTabs<bool>(
            tabs: const {true: 'Kanban board', false: 'Table'},
            value: _board,
            onChanged: (value) => setState(() => _board = value),
          ),
        ),
        Wrap(
          spacing: Gaps.card,
          runSpacing: Gaps.card,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilterChip(
              label: const Text('High-priority open'),
              selected: _urgent,
              onSelected: (value) => setState(() {
                _urgent = value;
                _page = 0;
              }),
            ),
            _filter('Priority', _priority, const {
              'low': 'Low',
              'medium': 'Medium',
              'high': 'High',
              'critical': 'Critical',
            }, (value) => _priority = value),
            _filter('Reporter role', _role, roles, (value) => _role = value),
            _filter(
              'Status',
              _status,
              _bugStatuses,
              (value) => _status = value,
            ),
            SizedBox(
              width: 230,
              child: TextField(
                decoration: const InputDecoration(labelText: 'Search reports'),
                onChanged: (value) => setState(() {
                  _search = value.trim().toLowerCase();
                  _page = 0;
                }),
              ),
            ),
          ],
        ),
        // Three lanes side by side are too narrow to read on a phone.
        if (_board && ScreenSize.of(context).isCompact)
          Column(
            spacing: Gaps.card,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final status in _bugStatuses.keys.take(3))
                _lane(status, visible),
            ],
          )
        else if (_board)
          Row(
            spacing: Gaps.card,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _lane('open', visible)),
              Expanded(child: _lane('investigating', visible)),
              Expanded(child: _lane('resolved', visible)),
            ],
          )
        else ...[
          widget.table(visible.skip(page * pageSize).take(pageSize).toList()),
          AdminTableFooter(
            total: visible.length,
            noun: 'bug report',
            page: page,
            pageSize: pageSize,
            sizes: const [pageSize],
            onPage: (value) => setState(() => _page = value),
          ),
        ],
      ],
    );
  }

  Widget _filter(
    String label,
    String? current,
    Map<String, String> values,
    ValueChanged<String?> change,
  ) => DropdownButton<String>(
    value: values.containsKey(current) ? current : '',
    items: [
      DropdownMenuItem(value: '', child: Text('All ${label.toLowerCase()}')),
      for (final entry in values.entries)
        DropdownMenuItem(value: entry.key, child: Text(entry.value)),
    ],
    onChanged: (value) => setState(() {
      change(value == '' ? null : value);
      _page = 0;
    }),
  );

  Widget _lane(String status, List<Map> visible) {
    final rows = visible
        .where(
          (row) =>
              row['status'] == status ||
              (status == 'resolved' && row['status'] == 'closed'),
        )
        .toList();
    return DragTarget<Map>(
      onWillAcceptWithDetails: (detail) {
        final current = detail.data['status'];
        return !widget.busy &&
            current != status &&
            !(current == 'closed' && status == 'resolved');
      },
      onAcceptWithDetails: (detail) => widget.move(detail.data, status),
      builder: (context, candidates, rejected) => GlassCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: Gaps.card,
          children: [
            Row(
              spacing: 8,
              children: [
                Icon(
                  Icons.circle,
                  size: OngPalette.dotSize,
                  color: switch (status) {
                    'open' => OngPalette.amber,
                    'investigating' => OngPalette.progress,
                    _ => OngPalette.green,
                  },
                ),
                Flexible(
                  child: Text(
                    '${_bugStatuses[status]} (${rows.length})',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            if (candidates.isNotEmpty) const Text('Drop to move report'),
            if (rows.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(
                  spacing: 6,
                  children: [
                    Icon(
                      Icons.inbox_outlined,
                      color: GlassTokens.of(context).textFaint,
                    ),
                    Text(
                      'No reports',
                      style: TextStyle(color: GlassTokens.of(context).textSub),
                    ),
                  ],
                ),
              ),
            for (final row in rows)
              Draggable<Map>(
                data: row,
                maxSimultaneousDrags: widget.busy ? 0 : 1,
                feedback: Material(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      _bugTitle(row),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _bugTitle(row),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          fieldLabel(row['severity']),
                          style: TextStyle(
                            color: switch (row['severity']) {
                              'critical' ||
                              'high' => GlassTokens.of(context).danger,
                              'medium' => GlassTokens.of(context).warning,
                              _ => GlassTokens.of(context).ink,
                            },
                          ),
                        ),
                        if (row['status'] == 'closed') const Text('Closed'),
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            TextButton(
                              onPressed: widget.busy
                                  ? null
                                  : () => widget.details(row),
                              child: Text(
                                row['status'] == 'open'
                                    ? 'Start fix'
                                    : 'View report',
                              ),
                            ),
                            PopupMenuButton<String>(
                              enabled: !widget.busy,
                              tooltip: 'Move to',
                              onSelected: (status) => widget.move(row, status),
                              itemBuilder: (_) => [
                                for (final entry in _bugStatuses.entries)
                                  if (entry.key != row['status'])
                                    PopupMenuItem(
                                      value: entry.key,
                                      child: Text(entry.value),
                                    ),
                              ],
                              child: const Padding(
                                padding: EdgeInsets.all(8),
                                child: Text('Move to'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ResolutionConfirmation extends StatefulWidget {
  const _ResolutionConfirmation({
    required this.title,
    required this.summary,
    required this.categories,
    required this.noteLabel,
    required this.confirmation,
    this.reminder,
  });

  final String title;
  final String summary;
  final Map<String, String> categories;
  final String noteLabel;
  final String confirmation;
  final String? reminder;

  @override
  State<_ResolutionConfirmation> createState() =>
      _ResolutionConfirmationState();
}

class _ResolutionConfirmationState extends State<_ResolutionConfirmation> {
  bool _confirmed = false;
  String? _category;
  var _note = '';

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: ModalTitle(widget.title),
    scrollable: true,
    content: SizedBox(
      width: 480,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Gaps.card,
        children: [
          Text(widget.summary),
          if (widget.reminder case final String reminder) Text(reminder),
          DropdownButtonFormField<String>(
            decoration: const InputDecoration(labelText: 'Resolution outcome'),
            items: [
              for (final entry in widget.categories.entries)
                DropdownMenuItem(value: entry.key, child: Text(entry.value)),
            ],
            onChanged: (value) => setState(() => _category = value),
          ),
          TextField(
            maxLength: 2000,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: widget.noteLabel,
              helperText:
                  'Enter at least 10 characters. Keep personal details out.',
            ),
            onChanged: (value) => setState(() => _note = value.trim()),
          ),
          CheckboxListTile(
            title: Text(widget.confirmation),
            value: _confirmed,
            onChanged: (value) => setState(() => _confirmed = value ?? false),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _confirmed && _category != null && _note.length >= 10
            ? () => Navigator.pop(context, (category: _category!, note: _note))
            : null,
        child: const Text('Confirm resolve'),
      ),
    ],
  );
}
