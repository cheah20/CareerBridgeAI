part of 'admin_workspace.dart';

extension _AdminUsers on _AdminWorkspaceState {
  Widget _userRecord(Map row) => _recordCard(
    title: _text(row['full_name']),
    status: statusChip(row['account_status']),
    reference: row['id'],
    facts: {
      'Role': fieldLabel(row['role']),
      'Created': displayDate(row['created_at']),
    },
    actions: [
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
