part of 'admin_workspace.dart';

extension _AdminAlerts on _AdminWorkspaceState {
  Widget _monitoring() => _AlertQueue(
    records: (_sources['alerts'] as List? ?? const []).cast<Map>(),
    usage: _usage(),
    ready: _sources.containsKey('alerts'),
    failed: _failedSources.contains('alerts'),
    busy: _busy,
    investigate: _investigateAlert,
    resolve: _resolveAlert,
  );

  Future<void> _investigateAlert(Map row) async {
    if (row['status'] == 'open') {
      await _write('/admin/alerts/${row['id']}', 'POST', {
        'status': 'investigating',
        'expected': 'open',
      });
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_text(row['summary'])),
        content: Text(
          '${row['service']} · ${fieldLabel(row['severity'])}\n'
          'Recorded: ${displayDate(row['observed_at'])}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _resolveAlert(Map row) async {
    final result = await showDialog<({String category, String note})>(
      context: context,
      builder: (_) => _ResolutionConfirmation(
        title: 'Resolve alert?',
        summary: _text(row['summary']),
        categories: const {
          'fixed': 'Root cause fixed and verified',
          'mitigated': 'Issue mitigated',
          'rolled_back': 'Model version rolled back',
          'transient': 'False alarm or temporary failure',
        },
        noteLabel: 'Resolution note',
        confirmation: 'I confirm this alert is resolved.',
      ),
    );
    if (result == null || !mounted) return;
    await _write('/admin/alerts/${row['id']}', 'POST', {
      'status': 'resolved',
      'expected': row['status'],
      'category': result.category,
      'note': result.note,
      'confirmed': true,
    });
  }

  Widget _usage() => _source('usage', 'Preparation usage', (data) {
    final usage = data['ai_usage'];
    if (usage is! Map || usage['available'] != true) {
      return const Text(
        'Could not read this month’s preparation usage. Refresh to try again.',
      );
    }
    if (usage['requests'] == 0) {
      return const Text('No preparation runs recorded this month yet.');
    }
    return _monitoringFacts({
      'Period': usage['month'],
      'Requests': usage['requests'],
      'Errors': usage['errors'],
      'Input tokens': usage['prompt_tokens'],
      'Output tokens': usage['completion_tokens'],
    });
  });
  Widget _monitoringFacts(Map<String, dynamic> facts) => Wrap(
    spacing: 20,
    runSpacing: 12,
    children: [
      for (final entry in facts.entries)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            Text(entry.key, style: Theme.of(context).textTheme.bodySmall),
            Text(
              '${entry.value ?? 'Unavailable'}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ],
        ),
    ],
  );
}

class _AlertQueue extends StatefulWidget {
  const _AlertQueue({
    required this.records,
    required this.usage,
    required this.ready,
    required this.failed,
    required this.busy,
    required this.investigate,
    required this.resolve,
  });

  final List<Map> records;
  final Widget usage;
  final bool ready;
  final bool failed;
  final bool busy;
  final ValueChanged<Map> investigate;
  final ValueChanged<Map> resolve;

  @override
  State<_AlertQueue> createState() => _AlertQueueState();
}

class _AlertQueueState extends State<_AlertQueue> {
  var _mode = 0;
  var _page = 0;
  var _size = 5;
  var _search = '';
  String? _severity;
  String? _service;

  static const _severities = ['critical', 'warning', 'info'];
  static const _labels = [
    'All',
    'Active critical',
    'Open or investigating',
    'Resolved',
  ];

  bool _matches(Map row, int mode) => switch (mode) {
    1 => row['status'] != 'resolved' && row['severity'] == 'critical',
    2 => row['status'] != 'resolved',
    3 => row['status'] == 'resolved',
    _ => true,
  };

  @override
  Widget build(BuildContext context) {
    final services =
        widget.records.map((row) => '${row['service']}').toSet().toList()
          ..sort();
    final visible =
        widget.records
            .where(
              (row) =>
                  _matches(row, _mode) &&
                  (_severity == null || _severity == row['severity']) &&
                  (_service == null || _service == row['service']) &&
                  "${row['summary']} ${row['service']} ${row['id']}"
                      .toLowerCase()
                      .contains(_search),
            )
            .toList()
          ..sort((a, b) {
            final state = (a['status'] == 'resolved' ? 1 : 0).compareTo(
              b['status'] == 'resolved' ? 1 : 0,
            );
            if (state != 0) return state;
            final severity = _severities
                .indexOf(a['severity'] as String)
                .compareTo(_severities.indexOf(b['severity'] as String));
            if (severity != 0) return severity;
            return ('${b['observed_at'] ?? ''}').compareTo(
              '${a['observed_at'] ?? ''}',
            );
          });
    final last = visible.isEmpty ? 0 : (visible.length - 1) ~/ _size;
    final page = _page.clamp(0, last);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gaps.card,
      children: [
        if (widget.ready)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Gaps.card,
            children: [
              for (final (index, label) in _labels.indexed)
                Expanded(
                  child: GlassCard(
                    selected: _mode == index,
                    child: TextButton(
                      onPressed: () => setState(() {
                        _mode = index;
                        _page = 0;
                      }),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(label),
                          Text(
                            '${widget.records.where((row) => _matches(row, index)).length}',
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                          if (_mode == index)
                            const Text(
                              'Viewing',
                              style: TextStyle(color: OngPalette.blue),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        widget.usage,
        if (widget.failed) const Text('Could not refresh the alert list.'),
        const Text('Patrol findings reset when the server restarts.'),
        if (widget.ready)
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Gaps.card,
              children: [
                Text(
                  'System alerts',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Wrap(
                  spacing: Gaps.card,
                  runSpacing: Gaps.card,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _filter(
                      'severities',
                      _severity,
                      _severities,
                      (value) => _severity = value,
                    ),
                    _filter(
                      'services',
                      _service,
                      services,
                      (value) => _service = value,
                    ),
                    SizedBox(
                      width: 250,
                      child: TextField(
                        decoration: const InputDecoration(
                          labelText: 'Search alerts',
                        ),
                        onChanged: (value) => setState(() {
                          _search = value.trim().toLowerCase();
                          _page = 0;
                        }),
                      ),
                    ),
                  ],
                ),
                if (visible.isEmpty)
                  const Text('No alerts match these filters.'),
                for (final row in visible.skip(page * _size).take(_size))
                  ListTile(
                    title: Text('${row['summary']}'),
                    subtitle: Text(
                      "${row['service']} · ${displayDate(row['observed_at'])}",
                    ),
                    leading: Icon(
                      Icons.circle,
                      size: OngPalette.dotSize,
                      color: switch (row['severity']) {
                        'critical' => OngPalette.red,
                        'warning' => OngPalette.amber,
                        _ => OngPalette.blue,
                      },
                    ),
                    trailing: Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(fieldLabel(row['severity'])),
                        Chip(
                          label: Text(fieldLabel(row['status'])),
                          side: BorderSide(
                            color: switch (row['status']) {
                              'resolved' => OngPalette.green,
                              'investigating' => OngPalette.amber,
                              _ => OngPalette.blue,
                            },
                          ),
                        ),
                        OutlinedButton(
                          onPressed: widget.busy
                              ? null
                              : () => widget.investigate(row),
                          child: Text(
                            row['status'] == 'resolved'
                                ? 'View'
                                : 'Investigate',
                          ),
                        ),
                        if (row['status'] != 'resolved')
                          OutlinedButton(
                            onPressed: widget.busy
                                ? null
                                : () => widget.resolve(row),
                            child: const Text('Resolve'),
                          ),
                      ],
                    ),
                  ),
                Row(
                  spacing: Gaps.card,
                  children: [
                    OutlinedButton(
                      onPressed: page > 0
                          ? () => setState(() => _page = page - 1)
                          : null,
                      child: const Text('Previous'),
                    ),
                    Text('Page ${page + 1} of ${last + 1}'),
                    OutlinedButton(
                      onPressed: page < last
                          ? () => setState(() => _page = page + 1)
                          : null,
                      child: const Text('Next'),
                    ),
                    DropdownButton<int>(
                      value: _size,
                      items: [
                        for (final size in [5, 10, 20])
                          DropdownMenuItem(
                            value: size,
                            child: Text('$size per page'),
                          ),
                      ],
                      onChanged: (size) => setState(() {
                        _size = size!;
                        _page = 0;
                      }),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _filter(
    String label,
    String? value,
    List<String> options,
    ValueChanged<String?> change,
  ) => DropdownButton<String>(
    value: options.contains(value) ? value : '',
    items: [
      DropdownMenuItem(value: '', child: Text('All $label')),
      for (final option in options)
        DropdownMenuItem(value: option, child: Text(fieldLabel(option))),
    ],
    onChanged: (value) => setState(() {
      change(value == '' ? null : value);
      _page = 0;
    }),
  );
}
