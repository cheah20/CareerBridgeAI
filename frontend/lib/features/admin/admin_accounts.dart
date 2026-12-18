part of 'admin_workspace.dart';

extension _AdminAccounts on _AdminWorkspaceState {
  Widget _adminAccounts(List rows) => AdminAccountsPage(
    rows: rows.whereType<Map>().toList(),
    busy: _busy,
    onCreate: _createAdmin,
    onReset: (id) => _adminPassword(id, 'reset'),
    onUnlock: (id) => _adminPassword(id, 'unlock'),
  );

  Future<Map<String, dynamic>?> _createAdmin(String email, String fullName) async {
    final result = await ref.read(jobsApiProvider).call(
      '/admin/admin-accounts',
      method: 'POST',
      body: {'email': email, 'full_name': fullName},
    );
    await _load();
    return result is Map<String, dynamic> ? result : null;
  }

  Future<Map<String, dynamic>?> _adminPassword(String id, String action) async {
    final result = await ref
        .read(jobsApiProvider)
        .call('/admin/admin-accounts/$id/$action', method: 'POST');
    await _load();
    return result is Map<String, dynamic> ? result : null;
  }
}
