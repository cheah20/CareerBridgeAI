part of 'admin_workspace.dart';

extension _AdminUsers on _AdminWorkspaceState {
  Widget _users(List rows) => AdminUsersPage(
    rows: rows.whereType<Map>().toList(),
    busy: _busy,
    totals: _userTotals,
    canChangeRoles: ref.read(sessionProvider).isSuperAdmin,
    showAdmins: ref.read(sessionProvider).isSuperAdmin,
    onSearch: _searchUsers,
    onRoleFilter: _filterUserRole,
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
