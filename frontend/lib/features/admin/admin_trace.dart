part of 'admin_workspace.dart';

extension _AdminTrace on _AdminWorkspaceState {
  Future<void> _trace(Map row) async {
    _setBusy(true);
    try {
      final data = await ref
          .read(jobsApiProvider)
          .call('/admin/agent-traces/${row['id']}');
      if (!mounted) return;
      _setBusy(false);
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
      _showError(e.toString());
    } finally {
      _setBusy(false);
    }
  }

  Widget _steps(Map data) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text('Rule and model references are not recorded in this view.'),
      for (final step in data['steps'] as List? ?? [])
        FactsCard(
          facts: {
            'Step': step['n'],
            'Tool': _sentence(step['tool']),
            'Status': _sentence(step['status']),
            'Result': step['result'],
          },
        ),
      if ((data['steps'] as List? ?? []).isEmpty)
        const Text('No steps recorded.'),
    ],
  );

  Widget _traceRecord(Map row) => _recordCard(
    row,
    [
      Text(words(row['kind']), style: Theme.of(context).textTheme.titleLarge),
      statusChip(row['status']),
      Text(
        row['receipt_marker'] == 'AI-assisted preparation'
            ? 'AI-assisted preparation'
            : 'Prepared automatically',
      ),
      FactsCard(
        facts: {
          'Steps completed': row['steps_count'],
          'Started': displayDate(row['started_at']),
          'Updated': displayDate(row['updated_at']),
          'Finished': displayDate(row['finished_at']),
        },
      ),
      const Text('No recorded rule or model link is available.'),
    ],
    [
      TextButton(
        onPressed: _busy ? null : () => _trace(row),
        child: const Text('View steps'),
      ),
    ],
  );
}
