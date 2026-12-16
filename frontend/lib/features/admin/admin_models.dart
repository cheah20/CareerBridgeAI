part of 'admin_workspace.dart';

const _metrics = {
  'accuracy': 'Accuracy',
  'precision_macro': 'Precision',
  'recall_macro': 'Recall',
  'f1_macro': 'F1 score',
  'top3_accuracy': 'Top three accuracy',
};

extension _AdminModels on _AdminWorkspaceState {
  Widget _evaluation(Map version, {bool bordered = true}) {
    final metrics = version['metrics'];
    if (metrics is! Map || metrics.isEmpty) {
      return const Text('Evaluation unavailable.');
    }
    final facts = {
      for (final metric in [
        'f1_macro',
        'accuracy',
        'precision_macro',
        'recall_macro',
        'top3_accuracy',
      ])
        if (metrics[metric] != null) _metrics[metric]!: metrics[metric],
    };
    return bordered ? FactsCard(facts: facts) : KeyFactsGrid(facts: facts);
  }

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
          const StatusChip(label: 'Not recorded'),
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
        title: ModalTitle(
          '${row['version']} · ${row['algorithm'] ?? 'Not recorded'}',
        ),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                FactsCard(
                  facts: {
                    'Method': row['algorithm'],
                    'Pipeline': row['pipeline'],
                    'Dataset': row['dataset'],
                    'Trained': displayDate(row['created_at']),
                  },
                ),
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
          const StatusChip(label: 'Not recorded'),
        if (accuracy && scores['accuracy'] is num) ...[
          Text(percent(scores['accuracy'])),
          SizedBox(
            width: 90,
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
                    SizedBox(
                      width: 208,
                      child: DropdownButtonFormField<String>(
                        initialValue: _pipeline,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Pipeline',
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: 'all',
                            child: Text('All pipelines'),
                          ),
                          for (final pipeline in pipelines)
                            DropdownMenuItem(
                              value: pipeline,
                              child: Text(
                                pipeline,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: _filterPipeline,
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 260,
                      child: TextField(
                        decoration: const InputDecoration(
                          labelText: 'Search versions, methods or datasets',
                        ),
                        onChanged: _searchRecords,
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
                  LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minWidth: constraints.maxWidth,
                        ),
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
                                        StatusPalette.activeModelRow,
                                      )
                                    : null,
                                cells: [
                                  DataCell(
                                    SizedBox(
                                      width: 270,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 12,
                                        ),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.baseline,
                                              textBaseline:
                                                  TextBaseline.alphabetic,
                                              spacing: 8,
                                              children: [
                                                Chip(
                                                  label: Text(
                                                    '${row['version']}',
                                                    style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      fontFeatures: [
                                                        FontFeature.tabularFigures(),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                                Expanded(
                                                  child: TextButton(
                                                    onPressed: () =>
                                                        _modelDetails(row),
                                                    style: _reviewNameStyle,
                                                    child: Text(
                                                      '${row['algorithm'] ?? 'Not recorded'}',
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                ),
                                              ],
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
                                      width: 150,
                                      child: text(row['pipeline']),
                                    ),
                                  ),
                                  DataCell(
                                    SizedBox(
                                      width: 130,
                                      child: _modelMetrics(row, pills: false),
                                    ),
                                  ),
                                  DataCell(
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 80,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 12,
                                        ),
                                        child: _modelMetrics(
                                          row,
                                          accuracy: false,
                                        ),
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
                    ),
                  ),
                _pagination(rows.length, 'model version'),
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
                        for (final row in _slice(
                          datasets.values.toList(),
                          _datasetPage,
                          _datasetPageSize,
                        ))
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
                AdminTableFooter(
                  total: datasets.length,
                  noun: 'dataset',
                  page: _datasetPage,
                  pageSize: _datasetPageSize,
                  sizes: const [5, 10, 20],
                  onPage: _setDatasetPage,
                  onSize: _setDatasetPageSize,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
