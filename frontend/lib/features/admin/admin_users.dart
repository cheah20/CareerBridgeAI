part of 'admin_workspace.dart';

extension _AdminUsers on _AdminWorkspaceState {
  Widget _userRecord(Map row) => _recordCard(
    row,
    [
      Text(
        _text(row['full_name']),
        style: Theme.of(context).textTheme.titleLarge,
      ),
      statusChip(row['account_status']),
      FactsCard(
        facts: {
          'Role': words(row['role']),
          'Created': displayDate(row['created_at']),
        },
      ),
    ],
    [
      if (row['role'] != 'admin') ...[
        for (final value in ['enable', 'disable'])
          _recordAction(
            row,
            value == 'enable' ? 'Enable account' : 'Disable account',
            '/admin/users/${row['id']}/change',
            {'action': value},
          ),
        for (final role in ['job_seeker', 'recruiter'])
          _recordAction(
            row,
            'Change to ${role == 'job_seeker' ? 'job seeker' : 'recruiter'}',
            '/admin/users/${row['id']}/change',
            {'action': 'role', 'role': role},
          ),
      ],
    ],
  );
}
