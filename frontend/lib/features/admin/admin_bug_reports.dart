part of 'admin_workspace.dart';

extension _AdminBugReports on _AdminWorkspaceState {
  Widget _bugRecord(Map row) => _recordCard(
    title: _text(row['description']),
    status: statusChip(row['status']),
    reference: row['id'],
    facts: {
      'Reported': displayDate(row['created_at']),
      'Severity': fieldLabel(row['severity']),
    },
    actions: [
      for (final status in ['open', 'investigating', 'resolved', 'closed'])
        _recordAction(
          row,
          '${status[0].toUpperCase()}${status.substring(1)}',
          '/admin/bug-reports/${row['id']}/triage',
          {'status': status},
        ),
    ],
  );
}
