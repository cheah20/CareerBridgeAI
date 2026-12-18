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
          title: const ModalTitle('Run steps'),
          content: SizedBox(
            width: 600,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: Gaps.card,
                children: [
                  KeyFactsGrid(
                    facts: {
                      'Started': displayDate(row['started_at']),
                      'Updated': displayDate(row['updated_at']),
                      'Finished': displayDate(row['finished_at']),
                    },
                  ),
                  _steps(data as Map),
                ],
              ),
            ),
          ),
          actions: [
            _copyReference(row['id']),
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
    spacing: Gaps.card,
    children: [
      const Text('Rule and model references are not recorded in this view.'),
      for (final step in data['steps'] as List? ?? [])
        KeyFactsGrid(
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

  Widget _traceTable(List<Map> records) => _recordTable(
    ['Run', 'Status', 'Preparation', 'Steps', 'Last activity', 'Action'],
    [
      for (final row in records)
        DataRow(
          cells: [
            DataCell(Text(_sentence(row['kind']))),
            DataCell(statusChip(row['status'])),
            DataCell(
              SizedBox(
                width: 124,
                child: Text(
                  row['receipt_marker'] == 'AI-assisted preparation'
                      ? 'AI-assisted preparation'
                      : 'Prepared automatically',
                ),
              ),
            ),
            DataCell(Text('${row['steps_count'] ?? 'Unavailable'}')),
            _dateCell(
              row['updated_at'] ?? row['finished_at'] ?? row['started_at'],
            ),
            DataCell(
              _rowAction('View steps', _busy ? null : () => _trace(row)),
            ),
          ],
        ),
    ],
  );
}
