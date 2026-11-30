import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/glass_tokens.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/redesign_parts.dart';
import '../../core/widgets/list_parts.dart';
import '../../core/widgets/page_parts.dart';

enum _Role {
  seeker('Job seeker'),
  recruiter('Recruiter'),
  admin('Admin');

  const _Role(this.label);
  final String label;
  String get value => this == seeker ? 'job_seeker' : name;
}

class _User {
  _User(this.name, this.email, this.role, this.active, {this.record});

  final String name;
  final String email;
  _Role role;
  bool active;
  final Map? record;
}

// Made-up people for the sample list (real accounts arrive in Phase 5).
List<_User> _sampleUsers() {
  const first = [
    'Aina',
    'Hafiz',
    'Wei Jie',
    'Priya',
    'Daniel',
    'Nurul',
    'Kumar',
    'Mei Ling',
    'Arif',
    'Siti',
    'Jason',
    'Farah',
  ];
  const last = [
    'Rahman',
    'Tan',
    'Lim',
    'Raj',
    'Wong',
    'Ismail',
    'Lee',
    'Abdullah',
    'Chong',
    'Nair',
  ];
  return [
    for (var i = 0; i < 240; i++)
      _User(
        '${first[i % first.length]} ${last[(i * 7) % last.length]}',
        '${first[i % first.length].toLowerCase().replaceAll(' ', '')}.${last[(i * 7) % last.length].toLowerCase()}$i@example.com',
        i % 60 == 0
            ? _Role.admin
            : (i % 5 == 1 ? _Role.recruiter : _Role.seeker),
        i % 60 == 0 || i % 9 != 4,
      ),
  ];
}

/// Admin list of all accounts: search, filter by role, change role, turn access on or off.
class AdminUsersPage extends StatefulWidget {
  const AdminUsersPage({
    super.key,
    this.rows,
    this.totals,
    this.onSearch,
    this.onRoleFilter,
    this.onChange,
    this.busy = false,
  });

  final List<Map>? rows;
  final Map? totals;
  final ValueChanged<String>? onSearch;
  final ValueChanged<String?>? onRoleFilter;
  final void Function(Map row, String action, String? role)? onChange;
  final bool busy;

  @override
  State<AdminUsersPage> createState() => _AdminUsersPageState();
}

class _AdminUsersPageState extends State<AdminUsersPage> {
  static const _pageSize = 20;

  late final _samples = _sampleUsers();

  List<_User> get _users => widget.rows == null
      ? _samples
      : [
          for (final row in widget.rows!)
            _User(
              '${row['full_name'] ?? 'Name unavailable'}',
              '${row['email'] ?? ''}',
              switch (row['role']) {
                'admin' => _Role.admin,
                'recruiter' => _Role.recruiter,
                _ => _Role.seeker,
              },
              row['account_status'] == 'active',
              record: row,
            ),
        ];
  String _query = '';
  _Role? _roleFilter;
  int _page = 0;

  List<_User> get _shown {
    final q = _query.trim().toLowerCase();
    return _users
        .where((u) => _roleFilter == null || u.role == _roleFilter)
        .where(
          (u) =>
              q.isEmpty ||
              u.name.toLowerCase().contains(q) ||
              u.email.toLowerCase().contains(q),
        )
        .toList();
  }

  // Ask first, because these changes lock people out or give them new rights.
  Future<void> _confirm(
    String title,
    String message,
    String action,
    String done,
    VoidCallback onYes,
  ) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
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
    if (yes == true && mounted) {
      setState(onYes);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
    }
  }

  void _toggle(_User u) {
    if (u.record != null) {
      widget.onChange?.call(u.record!, u.active ? 'disable' : 'enable', null);
      return;
    }
    u.active
        ? _confirm(
            'Disable ${u.name}?',
            'They will not be able to log in until you enable the account again.',
            'Disable',
            '${u.name} is disabled.',
            () => u.active = false,
          )
        : _confirm(
            'Enable ${u.name}?',
            'They will be able to log in again.',
            'Enable',
            '${u.name} is enabled.',
            () => u.active = true,
          );
  }

  void _changeRole(_User u, _Role role) {
    if (u.record != null) {
      widget.onChange?.call(
        u.record!,
        'role',
        role == _Role.seeker ? 'job_seeker' : 'recruiter',
      );
      return;
    }
    _confirm(
      'Make ${u.name} a ${role.label.toLowerCase()}?',
      'Their menu and pages change the next time they log in.',
      'Change role',
      '${u.name} is now a ${role.label.toLowerCase()}.',
      () => u.role = role,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final sample = widget.rows == null;
    final shown = sample ? _shown : _users;
    final pages = (shown.length / _pageSize).ceil().clamp(1, 1 << 20);
    final page = _page.clamp(0, pages - 1);
    final start = page * _pageSize;
    final slice = sample ? shown.skip(start).take(_pageSize).toList() : shown;
    String count(String key, bool Function(_User) test) => sample
        ? '${_users.where(test).length}'
        : '${widget.totals?[key] ?? '…'}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.rows == null)
          const PageHeader(
            kicker: 'Admin',
            title: 'Users and roles',
            subtitle: 'Find an account, change its role, or turn its access off and on.',
            trailing: StatusChip(label: 'Sample data'),
          ),
        StatStrip(
          items: [
            StatItem(
              'Total users',
              count('users', (_) => true),
              'All accounts',
            ),
            StatItem(
              'Active',
              count('active_users', (u) => u.active),
              'Can log in',
            ),
            StatItem(
              'Recruiters',
              count('recruiters', (u) => u.role == _Role.recruiter),
              'Employer accounts',
            ),
            StatItem(
              'Admins',
              count('admins', (u) => u.role == _Role.admin),
              'Granted by the developer',
            ),
          ],
        ),
        const SizedBox(height: Gaps.card),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardHeader(title: 'User management list'),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('user-search'),
                      maxLength: sample ? null : 160,
                      decoration: InputDecoration(
                        labelText: sample
                            ? 'Search by name or email'
                            : 'Search by name',
                        counterText: '',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged:
                          widget.onSearch ??
                          (v) => setState(() {
                            _query = v;
                            _page = 0;
                          }),
                    ),
                  ),
                  const SizedBox(width: 16),
                  SizedBox(
                    width: 220,
                    child: DropdownButtonFormField<_Role?>(
                      isExpanded: true,
                      initialValue: _roleFilter,
                      decoration: const InputDecoration(labelText: 'Role'),
                      items: [
                        const DropdownMenuItem(
                          value: null,
                          child: Text('All roles'),
                        ),
                        for (final r in _Role.values)
                          DropdownMenuItem(value: r, child: Text(r.label)),
                      ],
                      onChanged: (v) {
                        setState(() {
                          _roleFilter = v;
                          _page = 0;
                        });
                        widget.onRoleFilter?.call(v?.value);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              const _HeaderRow(),
              if (slice.isEmpty && !widget.busy)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 32),
                  child: Text(
                    'No accounts match. Try a shorter search or another role.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15, color: t.textSub),
                  ),
                ),
              for (final u in slice)
                _UserRow(
                  user: u,
                  onToggle: widget.busy ? null : () => _toggle(u),
                  onRole: widget.busy ? null : (r) => _changeRole(u, r),
                ),
              if (sample) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text(
                      shown.isEmpty
                          ? '0 accounts'
                          : 'Showing ${start + 1}–${start + slice.length} of ${shown.length}',
                      style: TextStyle(fontSize: 14, color: t.textSub),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Previous page',
                      onPressed: page > 0
                          ? () => setState(() => _page = page - 1)
                          : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Text(
                      'Page ${page + 1} of $pages',
                      style: TextStyle(fontSize: 14, color: t.text),
                    ),
                    IconButton(
                      tooltip: 'Next page',
                      onPressed: page < pages - 1
                          ? () => setState(() => _page = page + 1)
                          : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

// Column widths shared by the header and every row.
const _flex = [5, 2, 2, 3];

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
            'Name',
            'Role',
            'Status',
            'Actions',
          ].indexed)
            Expanded(
              flex: _flex[i],
              child: Text(label, style: style),
            ),
        ],
      ),
    );
  }
}

class _UserRow extends StatelessWidget {
  const _UserRow({
    required this.user,
    required this.onToggle,
    required this.onRole,
  });

  final _User user;
  final VoidCallback? onToggle;
  final ValueChanged<_Role>? onRole;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final isAdmin = user.role == _Role.admin;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: t.cardEdge.withValues(alpha: 0.5)),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            flex: _flex[0],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.name,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: t.text,
                  ),
                ),
                if (user.email.isNotEmpty)
                  Text(
                    user.email,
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
              child: StatusChip(label: user.role.label),
            ),
          ),
          Expanded(
            flex: _flex[2],
            child: Align(
              alignment: Alignment.centerLeft,
              child: StatusChip(
                label:
                    user.active && user.record?['deletion_requested_at'] != null
                    ? 'Deletion requested'
                    : user.active
                    ? 'Active'
                    : 'Disabled',
              ),
            ),
          ),
          Expanded(
            flex: _flex[3],
            // Admin accounts are managed by the developer, so they cannot be changed here.
            child: isAdmin
                ? Text(
                    'Protected',
                    style: TextStyle(fontSize: 14, color: t.textFaint),
                  )
                : Wrap(
                    spacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      // Fixed width so "Change role" lines up on every row.
                      TextButton(
                        onPressed:
                            !user.active &&
                                user.record?['deletion_requested_at'] != null
                            ? null
                            : onToggle,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(84, 40),
                          foregroundColor: user.active ? t.danger : t.success,
                          textStyle: const TextStyle(
                            fontFamily: appFont,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        child: Text(
                          user.record == null
                              ? (user.active ? 'Disable' : 'Enable')
                              : (user.active
                                    ? 'Disable account'
                                    : 'Enable account'),
                        ),
                      ),
                      PopupMenuButton<_Role>(
                        tooltip: 'Change role',
                        enabled: onRole != null,
                        onSelected: onRole,
                        itemBuilder: (context) => [
                          for (final r in [_Role.seeker, _Role.recruiter])
                            if (r != user.role)
                              PopupMenuItem(
                                value: r,
                                child: Text('Make ${r.label.toLowerCase()}'),
                              ),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Text(
                            'Change role',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: t.accent,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
