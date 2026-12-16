part of 'admin_workspace.dart';

const _ruleLabels = {
  'failed': 'Failed preparation',
  'stuck': 'Stuck preparation',
  'approval': 'Waiting for approval',
  'candidate': 'Waiting for candidate evidence',
  'role_guard': 'Request outside the helper role',
  'request_errors': 'Service request errors',
  'data_size': 'Record storage size',
  'prep_late': 'Late preparation',
  'create_incident': 'Open an incident',
  'prepare_evidence_request': 'Prepare an evidence request',
};

String _ruleLabel(dynamic value) =>
    _ruleLabels[value] ?? 'Unrecognised rule setting';

String _ruleActions(Map row) =>
    (row['allowed_action_ids'] as List? ?? []).map(_ruleLabel).join(', ');

extension _AdminStandingRules on _AdminWorkspaceState {
  Future<void> _rule(Map row, bool enabled) async {
    final expiry = TextEditingController(
      text: row['expires_at']?.toString() ?? '',
    );
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: ModalTitle(
          '${_ruleLabel(row['scope'])} rule · Version ${row['version']}',
        ),
        content: TextField(
          controller: expiry,
          decoration: const InputDecoration(labelText: 'Expiry with timezone'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Review change'),
          ),
        ],
      ),
    );
    final date = DateTime.tryParse(expiry.text);
    expiry.dispose();
    if (accepted != true || !mounted) return;
    if (enabled &&
        (date == null || !date.isUtc || !date.isAfter(DateTime.now()))) {
      _showError('Choose a future expiry with a timezone.');
      return;
    }
    await _act(
      row,
      enabled ? 'Enable rule' : 'Revoke rule',
      '/admin/standing-rules/${row['id']}',
      {
        'expected_version': row['version'],
        'duty': row['scope'],
        'enabled': enabled,
        'actions': row['allowed_action_ids'],
        'expires_at': date?.toUtc().toIso8601String(),
      },
      method: 'PUT',
    );
  }

  bool _expired(Map row) {
    final expiry = DateTime.tryParse('${row['expires_at']}');
    return expiry == null || !expiry.isAfter(DateTime.now());
  }

  Widget _rules(List rows) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('Current rules', style: Theme.of(context).textTheme.sectionHeading),
      for (final row in rows.whereType<Map>().where(
        (row) => !_expired(row),
      )) ...[const SizedBox(height: Gaps.card), _ruleRecord(row)],
      const SizedBox(height: Gaps.card),
      Text(
        'Expired or expiry unavailable',
        style: Theme.of(context).textTheme.sectionHeading,
      ),
      for (final row in rows.whereType<Map>().where(_expired)) ...[
        const SizedBox(height: Gaps.card),
        _ruleRecord(row),
      ],
    ],
  );

  Widget _ruleRecord(Map row) {
    final expired = _expired(row);
    final enabled = row['enabled'] == true && !expired;
    return _recordCard(
      title: _ruleLabel(row['scope']),
      status: StatusChip(
        label: enabled
            ? 'Enabled'
            : expired
            ? 'Expired'
            : 'Disabled',
      ),
      reference: row['id'],
      facts: {
        'Version': row['version'],
        'Expiry': displayDate(row['expires_at']),
        'Permitted actions': _ruleActions(row),
      },
      actions: [
        if (enabled)
          AvailableAction(
            label: 'Revoke',
            destructive: true,
            onPressed: _busy ? null : () => _rule(row, false),
          ),
        FilledButton(
          onPressed: _busy ? null : () => _rule(row, true),
          child: Text(enabled ? 'Edit expiry' : 'Enable rule'),
        ),
      ],
    );
  }
}
