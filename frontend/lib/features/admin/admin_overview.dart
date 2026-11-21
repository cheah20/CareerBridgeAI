part of 'admin_workspace.dart';

extension _AdminOverview on _AdminWorkspaceState {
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
                          'Purpose: ${_ruleLabel(row['scope'])}, version ${row['version']}',
                        ),
                        Text('Configured actions: ${_ruleActions(row)}'),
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
          _usage(),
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
}
