part of 'admin_workspace.dart';

extension _AdminBugReports on _AdminWorkspaceState {
  Widget _bugTable(List<Map> records) => _recordTable(
    ['Report', 'Status', 'Severity', 'Reported', 'Action'],
    [
      for (final row in records)
        DataRow(
          cells: [
            DataCell(
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: Text(
                  _text(row['description']),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            DataCell(statusChip(row['status'])),
            DataCell(Text(fieldLabel(row['severity']))),
            _dateCell(row['created_at']),
            DataCell(
              _rowAction('View report', _busy ? null : () => _bugDetails(row)),
            ),
          ],
        ),
    ],
  );

  Future<void> _bugDetails(Map row) async {
    final status = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Bug report'),
        scrollable: true,
        content: SizedBox(
          width: 520,
          child: SelectableText(_text(row['description'])),
        ),
        actions: [
          _copyReference(row['id']),
          for (final status in ['open', 'investigating', 'resolved', 'closed'])
            OutlinedButton(
              onPressed: () => Navigator.pop(context, status),
              child: Text(fieldLabel(status)),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (!mounted || status == null) return;
    await _act(
      row,
      fieldLabel(status),
      '/admin/bug-reports/${row['id']}/triage',
      {'status': status},
    );
  }
}
