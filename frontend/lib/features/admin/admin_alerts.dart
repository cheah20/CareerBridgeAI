part of 'admin_workspace.dart';

extension _AdminAlerts on _AdminWorkspaceState {
  Widget _monitoring() => LayoutBuilder(
    builder: (context, constraints) {
      final reviews = _source(
        'reviews',
        'What needs attention?',
        _reviewSummary,
      );
      final usage = _usage();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Gaps.card,
        children: [
          if (constraints.maxWidth < 640) ...[
            reviews,
            usage,
          ] else
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Gaps.card,
                children: [
                  Expanded(child: reviews),
                  Expanded(child: usage),
                ],
              ),
            ),
          _source('patrol', 'Last patrol check', _patrolSummary),
        ],
      );
    },
  );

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
