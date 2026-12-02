part of 'admin_workspace.dart';

extension _AdminOverview on _AdminWorkspaceState {
  Widget _source(String key, String title, Widget Function(dynamic) content) =>
      GlassCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.sectionHeading
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            if (_failedSources.contains(key))
              Text(
                widget.page == 'monitoring'
                    ? 'Could not refresh this information. Try Refresh again.'
                    : 'Not refreshed. Source unavailable.',
              ),
            if (_sources.containsKey(key))
              content(_sources[key])
            else if (!_failedSources.contains(key) || widget.page == 'overview')
              Text(
                _busy && !_failedSources.contains(key)
                    ? 'Loading source...'
                    : 'Source unavailable.',
              ),
          ],
        ),
      );

  Widget _connected() => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth < 640
          ? constraints.maxWidth
          : (constraints.maxWidth - Gaps.card) / 2;
      return Wrap(
        spacing: Gaps.card,
        runSpacing: Gaps.card,
        children: [
          for (final card in [
            _source('trace', 'What was prepared?', _traceSummary),
            _source('rules', 'What is allowed?', _ruleSummary),
            _source('models', 'Which model is live?', _modelSummary),
            _source('patrol', 'Last patrol check', _patrolSummary),
          ])
            SizedBox(width: width, child: card),
        ],
      );
    },
  );

  Widget _reviewSummary(dynamic data) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 12,
    children: [
      _monitoringFacts({
        'Company checks': data['pending_companies'],
        'Job reviews': data['pending_jobs'],
      }),
      FilledButton(
        onPressed: () => context.go('/admin/reviews'),
        child: const Text('Open review list'),
      ),
    ],
  );

  Widget _traceSummary(dynamic data) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: Gaps.card,
    children: [
      if ((data as List).isEmpty)
        const Text(
          'No records in this view. Preparation elsewhere is not covered.',
        ),
      for (final row in data.take(5))
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CardHeader(
              title: _sentence(row['kind']),
              status: statusChip(row['status']),
            ),
            KeyFactsGrid(
              facts: {
                'Recorded': displayDate(row['updated_at'] ?? row['started_at']),
                'Preparation':
                    row['receipt_marker'] == 'AI-assisted preparation'
                    ? 'AI-assisted preparation'
                    : 'Prepared automatically',
              },
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: _busy ? null : () => _trace(row),
              child: const Text('View recorded steps'),
            ),
          ],
        ),
      FilledButton(
        onPressed: () => context.go('/admin/trace'),
        child: const Text('View all traces'),
      ),
    ],
  );

  Widget _ruleSummary(dynamic data) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 12,
    children: [
      const Text(
        'Permissions require a current version check before each action.',
      ),
      if (_failedSources.contains('rules'))
        const Text('Current permissions unavailable.')
      else
        for (final row in data as List)
          if (row['enabled'] == true && !_expired(row))
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CardHeader(
                  title: _ruleLabel(row['scope']),
                  status: const StatusChip(label: 'Enabled'),
                ),
                KeyFactsGrid(
                  facts: {
                    'Version': row['version'],
                    'Configured actions': _ruleActions(row),
                    'Expiry': displayDate(row['expires_at']),
                  },
                ),
              ],
            ),
      FilledButton(
        onPressed: () => context.go('/admin/standing-rules'),
        child: const Text('Open standing rules'),
      ),
    ],
  );

  Widget _modelSummary(dynamic data) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 12,
    children: [
      KeyFactsGrid(
        facts: {'Live version': data['deployed'] ?? 'Model unavailable'},
      ),
      if (data['deployed'] == null)
        const Text('Evaluation unavailable.')
      else if (data['versions'] is List)
        for (final version in data['versions'])
          if (version is Map && version['version'] == data['deployed'])
            _evaluation(version, bordered: false),
      const Text('A registry entry does not establish model use in a run.'),
      FilledButton(
        onPressed: () => context.go('/admin/models'),
        child: const Text('Open models and datasets'),
      ),
    ],
  );

  Widget _patrolSummary(dynamic data) {
    final pass = data['last_pass'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        KeyFactsGrid(
          facts: {
            'Checked': displayDate(pass is Map ? pass['at'] : null),
            if (pass is Map && pass['findings'] is List)
              'Recorded findings': (pass['findings'] as List).length,
          },
        ),
        if (pass is! Map || pass['findings'] is! List) ...[
          const Text('Patrol findings unavailable.'),
          if (widget.page == 'monitoring')
            const Text('Refresh after the next patrol check.'),
        ],
        const Text('Findings reset when the server restarts.'),
      ],
    );
  }
}
