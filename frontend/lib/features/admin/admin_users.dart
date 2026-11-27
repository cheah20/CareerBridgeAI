part of 'admin_workspace.dart';

extension _AdminUsers on _AdminWorkspaceState {
  Widget _users(List rows) => AdminUsersPage(
    key: ValueKey(_offset),
    rows: rows.whereType<Map>().toList(),
    busy: _busy,
    onChange: (row, action, role) => _act(
      row,
      switch (action) {
        'enable' => 'Enable account',
        'disable' => 'Disable account',
        _ => 'Change to ${fieldLabel(role)}',
      },
      '/admin/users/${row['id']}/change',
      {'action': action, 'role': ?role},
    ),
  );
}
