part of 'admin_workspace.dart';

extension _AdminBugReports on _AdminWorkspaceState {
  Widget _bugRecord(Map row) => _recordCard(
    row,
    [
      Text(
        _text(row['description']),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      statusChip(row['status']),
      Text('Reported: ${displayDate(row['created_at'])}'),
    ],
    [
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
