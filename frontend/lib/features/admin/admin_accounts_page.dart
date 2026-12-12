import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme/glass_tokens.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/record_widgets.dart';
import '../jobs/job_widgets.dart';

typedef AdminAccountAction = Future<Map<String, dynamic>?> Function(String id);
typedef CreateAdminAccount =
    Future<Map<String, dynamic>?> Function(String email, String fullName);

/// Super-admin list of admin accounts, with creation and password recovery.
class AdminAccountsPage extends StatefulWidget {
  const AdminAccountsPage({
    super.key,
    this.rows,
    this.onCreate,
    this.onReset,
    this.onUnlock,
    this.busy = false,
  });

  final List<Map>? rows;
  final CreateAdminAccount? onCreate;
  final AdminAccountAction? onReset;
  final AdminAccountAction? onUnlock;
  final bool busy;

  @override
  State<AdminAccountsPage> createState() => _AdminAccountsPageState();
}

class _AdminAccountsPageState extends State<AdminAccountsPage> {
  static const _sample = [
    {
      'id': 'sample-super',
      'full_name': 'Aina Rahman',
      'email': 'aina@example.com',
      'admin_state': 'active',
      'is_super_admin': true,
      'created_by_name': 'Bootstrap',
    },
    {
      'id': 'sample-pending',
      'full_name': 'Hafiz Tan',
      'email': 'hafiz@example.com',
      'admin_state': 'pending',
      'is_super_admin': false,
      'temp_password_expires_at': '2026-12-19T09:00:00Z',
      'created_by_name': 'Aina Rahman',
    },
    {
      'id': 'sample-locked',
      'full_name': 'Mei Ling Wong',
      'email': 'meiling@example.com',
      'admin_state': 'locked',
      'is_super_admin': false,
      'created_by_name': 'Aina Rahman',
    },
  ];

  Future<Map<String, dynamic>?> _run(
    Future<Map<String, dynamic>?> Function() action,
    String failure,
  ) async {
    try {
      final result = await action();
      final password = result?['temporary_password'];
      if (mounted && password is String && password.isNotEmpty) {
        await _showPassword(password);
      }
      return result;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$failure $e')));
      }
      return null;
    }
  }

  Future<void> _add() async {
    final input = await showDialog<(String, String)>(
      context: context,
      builder: (context) => const _AddAdminDialog(),
    );
    if (input == null || !mounted) return;
    await _run(
      () => widget.onCreate!(input.$1, input.$2),
      'Could not create the admin account.',
    );
  }

  Future<void> _confirm(
    Map row,
    String title,
    String message,
    String action,
    AdminAccountAction run,
  ) async {
    final name = '${row['full_name'] ?? 'this admin'}';
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$title $name?'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await _run(() => run('${row['id']}'), 'Could not update this admin account.');
  }

  Future<void> _showPassword(String password) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Temporary password'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Copy it now and share it with the admin. It is shown only once.',
          ),
          const SizedBox(height: 16),
          SelectableText(
            password,
            key: const Key('admin-temp-password'),
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('admin-copy-password'),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: password));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Password copied.')),
                  );
                }
              },
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('Copy password'),
            ),
          ),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final sample = widget.rows == null;
    final rows = widget.rows ?? _sample;
    final heading = Theme.of(context).textTheme.sectionHeading;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (sample)
          const PageHeader(
            kicker: 'Admin',
            title: 'Admin accounts',
            subtitle: 'Create admin accounts and help them back in.',
            trailing: StatusChip(label: 'Sample data'),
          ),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text('Admin accounts', style: heading)),
                  FilledButton.icon(
                    key: const Key('add-admin'),
                    onPressed: widget.busy || widget.onCreate == null
                        ? null
                        : _add,
                    icon: const Icon(Icons.person_add_alt_1, size: 18),
                    label: const Text('Add admin'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const _HeaderRow(),
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 32),
                  child: Text(
                    'No admin accounts yet.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      color: GlassTokens.of(context).textSub,
                    ),
                  ),
                ),
              for (final row in rows.whereType<Map>())
                _AccountRow(
                  row: row,
                  busy: widget.busy,
                  onReset: widget.onReset == null
                      ? null
                      : () => _confirm(
                          row,
                          'Reset',
                          'A new temporary password is issued and this admin gets 7 more days to finish setup.',
                          'Reset password',
                          widget.onReset!,
                        ),
                  onUnlock: widget.onUnlock == null
                      ? null
                      : () => _confirm(
                          row,
                          'Unlock',
                          'A new temporary password is issued and this admin gets 7 more days to finish setup.',
                          'Unlock',
                          widget.onUnlock!,
                        ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AddAdminDialog extends StatefulWidget {
  const _AddAdminDialog();

  @override
  State<_AddAdminDialog> createState() => _AddAdminDialogState();
}

class _AddAdminDialogState extends State<_AddAdminDialog> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _name = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add admin'),
    content: SizedBox(
      width: 420,
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              key: const Key('admin-email'),
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email'),
              validator: (value) {
                final text = (value ?? '').trim();
                return text.contains('@') && text.contains('.')
                    ? null
                    : 'Enter a valid email address.';
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('admin-name'),
              controller: _name,
              decoration: const InputDecoration(labelText: 'Full name'),
              validator: (value) =>
                  (value ?? '').trim().isEmpty ? 'Enter the full name.' : null,
            ),
            const SizedBox(height: 16),
            const Text(
              'They receive a temporary password and 7 days to finish setting up their account.',
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        key: const Key('admin-create'),
        onPressed: () {
          if (_form.currentState!.validate()) {
            Navigator.pop(context, (_email.text.trim(), _name.text.trim()));
          }
        },
        child: const Text('Create admin'),
      ),
    ],
  );
}

const _flex = [4, 2, 2, 2, 3];

class _HeaderRow extends StatelessWidget {
  const _HeaderRow();

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final style = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      color: t.textSub,
    );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.cardEdge)),
      ),
      child: Row(
        children: [
          for (final (i, label) in [
            'Admin',
            'State',
            'Setup deadline',
            'Created by',
            'Actions',
          ].indexed)
            Expanded(flex: _flex[i], child: Text(label, style: style)),
        ],
      ),
    );
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({
    required this.row,
    required this.busy,
    this.onReset,
    this.onUnlock,
  });

  final Map row;
  final bool busy;
  final VoidCallback? onReset;
  final VoidCallback? onUnlock;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final superAdmin = row['is_super_admin'] == true;
    final state = superAdmin
        ? 'Super admin'
        : switch (row['admin_state']) {
            'pending' => 'Pending',
            'locked' => 'Locked',
            _ => 'Active',
          };
    final deadline = switch (state) {
      'Pending' => displayDate(row['temp_password_expires_at']),
      'Locked' => 'Expired',
      _ => '—',
    };
    final creator =
        row['created_by_name'] ??
        row['admin_created_by'] ??
        (superAdmin ? 'Bootstrap' : '—');
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: t.cardEdge.withValues(alpha: 0.5)),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: _flex[0],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${row['full_name'] ?? 'Name unavailable'}',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: t.text,
                  ),
                ),
                if (row['email'] != null)
                  Text(
                    '${row['email']}',
                    style: TextStyle(fontSize: 14, color: t.textSub),
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          Expanded(
            flex: _flex[1],
            child: Align(
              alignment: Alignment.centerLeft,
              child: StatusChip(label: state),
            ),
          ),
          Expanded(
            flex: _flex[2],
            child: Text(deadline, style: TextStyle(fontSize: 14, color: t.text)),
          ),
          Expanded(
            flex: _flex[3],
            child: Text(
              '$creator',
              style: TextStyle(fontSize: 14, color: t.textSub),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            flex: _flex[4],
            child: superAdmin
                ? Text(
                    'Protected',
                    style: TextStyle(fontSize: 14, color: t.textFaint),
                  )
                : Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      _AccountButton(
                        key: Key('admin-reset-${row['id']}'),
                        label: 'Reset password',
                        onPressed: busy ? null : onReset,
                      ),
                      if (state == 'Locked')
                        _AccountButton(
                          key: Key('admin-unlock-${row['id']}'),
                          label: 'Unlock',
                          onPressed: busy ? null : onUnlock,
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _AccountButton extends StatelessWidget {
  const _AccountButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      minimumSize: const Size(0, 40),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    ),
    child: Text(label),
  );
}
