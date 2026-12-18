part of 'admin_workspace.dart';

extension _AdminOverview on _AdminWorkspaceState {
  Widget _source(String key, String title, Widget Function(dynamic) content) =>
      GlassCard(
        child: BentoFill(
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
              else if (_busy && !_failedSources.contains(key))
                const Skeleton(ListBones())
              else if (!_failedSources.contains(key) ||
                  widget.page == 'overview')
                const Text('Source unavailable.'),
            ],
          ),
        ),
      );

  Widget _connected() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Gaps.card,
    children: [
      BentoRow(
        // Leave room for five runs; with none the cards would look mostly empty.
        height: (_sources['trace'] as List?)?.isNotEmpty == true ? 420 : null,
        children: [
          _source('trace', 'What was prepared?', _traceSummary),
          _source('rules', 'What is allowed?', _ruleSummary),
        ],
      ),
      BentoRow(
        height: 360,
        flex: const [8, 4],
        children: [
          _source('models', 'Which model is live?', _modelSummary),
          _source('patrol', 'Last patrol check', _patrolSummary),
        ],
      ),
    ],
  );

  // One dense line per run so five rows fit in the card.
  Widget _traceSummary(dynamic data) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if ((data as List).isEmpty)
        const Text(
          'No records in this view. Preparation elsewhere is not covered.',
        ),
      for (final row in data.take(5))
        ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          contentPadding: EdgeInsets.zero,
          title: Text(
            _sentence(row['kind']),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            '${displayDate(row['updated_at'] ?? row['started_at'])} · '
            '${row['receipt_marker'] == 'AI-assisted preparation' ? 'AI-assisted preparation' : 'Prepared automatically'}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: statusChip(row['status']),
          onTap: _busy ? null : () => _trace(row),
        ),
      const SizedBox(height: 8),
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
            ListTile(
              dense: true,
              visualDensity: VisualDensity.compact,
              contentPadding: EdgeInsets.zero,
              title: Text(_ruleLabel(row['scope'])),
              subtitle: Text(
                'Version ${row['version']} · ${_ruleActions(row)} · '
                'Expires ${displayDate(row['expires_at'])}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const StatusChip(label: 'Enabled'),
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
