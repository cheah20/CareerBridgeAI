import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/glass_tokens.dart';
import '../../app/theme/status_palette.dart';

import '../../core/widgets/confirm.dart';
import '../../core/widgets/faq.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/list_parts.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/record_widgets.dart';
import '../../core/widgets/theme_picker.dart';
import '../auth/auth_backend.dart';
import '../auth/session.dart';
import '../jobs/jobs_api.dart';
import '../jobs/job_widgets.dart';
import 'job_helper_settings.dart';
import '../shell/notification_count.dart';

class AccountControls extends ConsumerStatefulWidget {
  const AccountControls({super.key, required this.page});
  final String page;

  @override
  ConsumerState<AccountControls> createState() => _AccountControlsState();
}

class _AccountControlsState extends ConsumerState<AccountControls> {
  final _description = TextEditingController();
  final _subject = TextEditingController();
  String _severity = 'low';
  List<dynamic> _rows = [];
  String? _message;
  bool _busy = false;
  bool? _applicationEmails;
  bool? _deletionRequested;

  @override
  void initState() {
    super.initState();
    Future.microtask(widget.page == 'settings' ? _loadSettings : _load);
  }

  // only seekers receive application emails, so only they get the switch
  bool get _seekerSettings =>
      widget.page == 'settings' &&
      ref.read(sessionProvider).role == UserRole.jobSeeker &&
      !ref.read(sessionProvider).isPreview;

  Future<void> _loadSettings() async {
    await _loadEmails();
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      final data = ref.read(sessionProvider).isPreview
          ? {'requested': false}
          : await ref.read(jobsApiProvider).call('/account/deletion-request')
                as Map;
      if (mounted) {
        setState(() => _deletionRequested = data['requested'] == true);
      }
    } catch (e) {
      if (mounted) setState(() => _message = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadEmails() async {
    if (!_seekerSettings) return;
    setState(() => _busy = true);
    try {
      final data =
          await ref.read(jobsApiProvider).call('/seeker/emails') as Map;
      if (mounted) {
        setState(() {
          _applicationEmails = data['application_emails'] == true;
          _message = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _message = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setEmails(bool enabled) async {
    setState(() => _busy = true);
    try {
      final data =
          await ref
                  .read(jobsApiProvider)
                  .call(
                    '/seeker/emails',
                    method: 'PUT',
                    body: {'enabled': enabled},
                  )
              as Map;
      if (mounted) {
        setState(() {
          _applicationEmails = data['application_emails'] == true;
          _message = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _message = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _description.dispose();
    _subject.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant AccountControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page != widget.page) {
      _rows = [];
      _message = null;
      _applicationEmails = null;
      _deletionRequested = null;
      Future.microtask(widget.page == 'settings' ? _loadSettings : _load);
    }
  }

  String get _path => widget.page == 'notifications'
      ? '/${ref.read(sessionProvider).role!.apiValue == 'job_seeker' ? 'seeker' : ref.read(sessionProvider).role!.apiValue}/notifications'
      : '/bug-reports';

  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      final rows = ref.read(sessionProvider).isPreview
          ? <dynamic>[]
          : await ref.read(jobsApiProvider).call(_path) as List;
      if (mounted) {
        setState(() {
          _rows = rows;
          _message = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _message = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send(
    String path, {
    Map<String, dynamic>? body,
    String method = 'POST',
  }) async {
    setState(() => _busy = true);
    try {
      if (!ref.read(sessionProvider).isPreview) {
        await ref.read(jobsApiProvider).call(path, method: method, body: body);
      }
      if (widget.page == 'settings') {
        await _loadSettings();
      } else {
        await _load();
      }
      if (widget.page == 'notifications') {
        ref.invalidate(unreadNotificationCountProvider);
      }
      if (mounted) {
        setState(() {
          _message = 'Your request was received.';
          _description.clear();
          _subject.clear();
        });
      }
    } catch (e) {
      if (mounted) setState(() => _message = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deletion(bool cancel) async {
    final session = ref.read(sessionProvider);
    final yes = await confirmAction(
      context,
      title: cancel ? 'Cancel deletion request?' : 'Request account deletion?',
      detail: 'Selected account: ${session.displayName}\n${cancel ? 'Keep your account.' : 'Your account is scheduled for disabling after 30 days. You can cancel the request.'}',
    );
    if (yes && mounted) {
      await _send(
        '/account/deletion-request',
        method: cancel ? 'DELETE' : 'POST',
      );
    }
  }

  Future<void> _markAll() async {
    setState(() => _busy = true);
    try {
      for (final row in _rows.where((row) => row['read_at'] == null)) {
        if (!mounted) return;
        if (!ref.read(sessionProvider).isPreview) {
          await ref
              .read(jobsApiProvider)
              .call('$_path/${row['id']}/read', method: 'POST');
        }
      }
      await _load();
      ref.invalidate(unreadNotificationCountProvider);
    } catch (_) {
      if (mounted) {
        setState(() {
          _message =
              'Some notifications could not be marked as read. Try again.';
          _busy = false;
        });
      }
    }
  }

  bool _today(dynamic row) {
    final date = DateTime.tryParse('${row['created_at']}')?.toLocal();
    final now = DateTime.now();
    return date != null &&
        date.year == now.year &&
        date.month == now.month &&
        date.day == now.day;
  }

  String _notificationGroup(Map row) => row['read_at'] == null
      ? 'New'
      : _today(row)
      ? 'Today'
      : 'Earlier';

  Widget _notifications() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final group in ['New', 'Today', 'Earlier'])
        if (_rows.any((row) => _notificationGroup(row) == group)) ...[
          const SizedBox(height: 24),
          Text(
            group,
            style: const TextStyle(
              fontSize: 14,
              color: StatusPalette.accountHint,
            ),
          ),
          const SizedBox(height: 10),
          GlassCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final row in _rows.where(
                  (row) => _notificationGroup(row) == group,
                ))
                  _notification(row),
              ],
            ),
          ),
        ],
    ],
  );

  Widget _notification(Map row) {
    final title = '${row['title'] ?? 'Notification'}';
    var body = '${row['body'] ?? ''}'.trim();
    String? marker;
    for (final label in ['Prepared automatically', 'AI-assisted preparation']) {
      if (body.startsWith('$label.')) {
        marker = label;
        body = body.substring(label.length + 1).trim();
        break;
      }
    }
    String comparable(String text) =>
        text.trim().toLowerCase().replaceFirst(RegExp(r'[.!?]+$'), '');
    return NotificationListItem(
      title: title,
      body: comparable(body) == comparable(title) ? '' : body,
      marker: marker,
      time: displayDate(row['created_at']),
      kind: '${row['kind']}'.contains('interview')
          ? 'INT'
          : '${row['kind']}'.contains('report')
          ? 'REP'
          : '${row['kind']}'.contains('job')
          ? 'JOB'
          : 'notice',
      unread: row['read_at'] == null,
      onTap: _busy || row['read_at'] != null
          ? null
          : () => _send('$_path/${row['id']}/read'),
    );
  }

  Widget _reportsTable() {
    final t = GlassTokens.of(context);
    final head = TextStyle(color: t.textSub, fontWeight: FontWeight.w600);
    TableRow line(List<Widget> cells) => TableRow(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.cardEdge)),
      ),
      children: [
        for (final cell in cells)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
            child: Align(alignment: Alignment.centerLeft, child: cell),
          ),
      ],
    );
    return GlassCard(
      padding: const EdgeInsets.all(12),
      child: Table(
        columnWidths: const {
          0: FixedColumnWidth(120),
          2: IntrinsicColumnWidth(),
        },
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          line([
            Text('Date', style: head),
            Text('Subject', style: head),
            Text('Status', style: head),
          ]),
          for (final row in _rows)
            line([
              Text(displayDate(row['created_at'])),
              Text(
                '${row['subject'] ?? '${row['description'] ?? 'Reported problem'}'.split('\n').first}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              statusChip(row['status']),
            ]),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final recruiter = ref.watch(sessionProvider).role == UserRole.recruiter;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          kicker: widget.page == 'support' ? 'Account' : '',
          title: switch (widget.page) {
            'settings' => 'Account settings',
            'notifications' => 'Notifications',
            _ => 'Help and bug reports',
          },
          trailing: switch (widget.page) {
            'notifications' => AvailableAction(
              label: _rows.any((row) => row['read_at'] == null)
                  ? 'Mark all as read'
                  : 'Refresh',
              primary: true,
              onPressed: _busy
                  ? null
                  : _rows.any((row) => row['read_at'] == null)
                  ? _markAll
                  : _load,
            ),
            'settings' => AvailableAction(
              label: 'Retry email settings',
              onPressed: !_busy && _seekerSettings && _applicationEmails == null
                  ? _loadEmails
                  : null,
            ),
            _ => AvailableAction(
              label: 'Refresh',
              onPressed: _busy ? null : _load,
            ),
          },
          subtitle: switch (widget.page) {
            'notifications' =>
              '${_rows.where((row) => row['read_at'] == null).length} unread. Open a notification to mark it as read.',
            'settings' =>
              'Choose what CareerBridge sends and manage your account.',
            _ => 'Report a problem and check the progress of your reports.',
          },
        ),
        if (_busy) const LinearProgressIndicator(),
        if (_message != null) Text(_message!),
        if (widget.page == 'settings') ...[
          const GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CardHeader(title: 'Theme'),
                ThemePicker(),
              ],
            ),
          ),
          const SizedBox(height: Gaps.card),
          if (_seekerSettings) const JobHelperSettings(),
          if (_applicationEmails != null) ...[
            if (_seekerSettings) const SizedBox(height: Gaps.card),
            GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const CardHeader(title: 'Email'),
                  OwnerFocusRing(
                    child: SwitchListTile(
                      value: _applicationEmails!,
                      onChanged: _busy ? null : _setEmails,
                      title: const Text('Email me when an application changes'),
                      subtitle: const Text(
                        'Interview invitations are always emailed.',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (_seekerSettings || _applicationEmails != null)
            const SizedBox(height: Gaps.card),
          const _GoogleLink(),
          const SizedBox(height: Gaps.card),
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const CardHeader(title: 'Delete account'),
                const Text(
                  'You can cancel a deletion request before your account is disabled.',
                ),
                if (_deletionRequested == null)
                  OutlinedButton(
                    onPressed: _busy ? null : _loadSettings,
                    child: const Text('Retry account settings'),
                  )
                else
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                      side: BorderSide(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    onPressed: _busy
                        ? null
                        : () => _deletion(_deletionRequested!),
                    child: Text(
                      _deletionRequested!
                          ? 'Cancel deletion request'
                          : 'Request account deletion',
                    ),
                  ),
              ],
            ),
          ),
        ] else ...[
          if (widget.page == 'support') ...[
            GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CardHeader(
                    title: recruiter
                        ? 'Submit support ticket'
                        : 'Report a problem',
                  ),
                  const Text(
                    'Describe what happened and what you expected. Leave out private information.',
                  ),
                  const SizedBox(height: 12),
                  if (recruiter)
                    TextField(
                      controller: _subject,
                      maxLength: 160,
                      decoration: const InputDecoration(
                        labelText: 'Subject (optional)',
                      ),
                    ),
                  TextField(
                    controller: _description,
                    maxLength: 4000,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'Problem description',
                    ),
                  ),
                  DropdownButtonFormField<String>(
                    decoration: const InputDecoration(labelText: 'Severity'),
                    initialValue: _severity,
                    items: [
                      for (final value in ['low', 'medium', 'high', 'critical'])
                        DropdownMenuItem(
                          value: value,
                          child: Text(fieldLabel(value)),
                        ),
                    ],
                    onChanged: (value) => setState(() => _severity = value!),
                  ),
                  const SizedBox(height: 16),
                  Align(
                    alignment: recruiter
                        ? Alignment.centerLeft
                        : Alignment.centerRight,
                    child: FilledButton(
                      onPressed: _busy
                          ? null
                          : () {
                              if (_description.text.trim().isEmpty) {
                                setState(
                                  () =>
                                      _message = 'Please describe the problem.',
                                );
                                return;
                              }
                              _send(
                                '/bug-reports',
                                body: {
                                  'severity': _severity,
                                  'description': _description.text.trim(),
                                  if (_subject.text.trim().isNotEmpty)
                                    'subject': _subject.text.trim(),
                                },
                              );
                            },
                      child: const Text('Send bug report'),
                    ),
                  ),
                ],
              ),
            ),
            if (recruiter) ...[
              const SizedBox(height: Gaps.card),
              const GlassCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CardHeader(title: 'Support hours'),
                    Text(
                      'Monday to Friday, 9 am to 6 pm.\nWe usually reply within 2 working days.',
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 24),
            CardHeader(title: recruiter ? 'Previous reports' : 'Your reports'),
          ],
          if (!_busy && _rows.isEmpty && _message == null)
            JobEmptyState(
              title: widget.page == 'notifications'
                  ? 'You have no notifications yet.'
                  : 'You have no bug reports yet.',
              message: widget.page == 'notifications'
                  ? 'Check back after an application or account update.'
                  : 'Reports you send appear here with their current status.',
            ),
          if (widget.page == 'notifications') _notifications(),
          if (widget.page == 'support' && recruiter && _rows.isNotEmpty)
            _reportsTable(),
          if (widget.page == 'support' && !recruiter)
            for (final (index, row) in _rows.indexed) ...[
              if (index > 0) const SizedBox(height: Gaps.card),
              Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.all(16),
                  title: Text('${row['description'] ?? 'Reported problem'}'),
                  subtitle: Text(displayDate(row['created_at'])),
                  trailing: statusChip(row['status']),
                ),
              ),
            ],
          if (widget.page == 'support' && recruiter) ...[
            const SizedBox(height: Gaps.section),
            const Faq(recruiterFaq),
          ],
        ],
      ],
    );
  }
}

class NotificationsBell extends StatelessWidget {
  const NotificationsBell({super.key, required this.onPressed, this.unread});
  final VoidCallback onPressed;
  final int? unread;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Notifications',
    onPressed: onPressed,
    icon: Badge(
      isLabelVisible: (unread ?? 0) > 0,
      label: Text('$unread'),
      child: const Icon(Icons.notifications_outlined),
    ),
  );
}

class _GoogleLink extends ConsumerStatefulWidget {
  const _GoogleLink();

  @override
  ConsumerState<_GoogleLink> createState() => _GoogleLinkState();
}

class _GoogleLinkState extends ConsumerState<_GoogleLink> {
  String? _error;

  Future<void> _link() async {
    setState(() => _error = null);
    try {
      await ref.read(authBackendProvider).linkGoogle();
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final linked = ref.watch(authBackendProvider).googleLinked;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CardHeader(title: 'Google account'),
          Text(
            linked
                ? 'Your Google account is linked. You can log in with Google or your password.'
                : 'Link Google to log in without typing your password.',
          ),
          if (_error != null) Text(_error!),
          if (!linked)
            OutlinedButton(
              key: const Key('link-google'),
              onPressed: _link,
              child: const Text('Link Google account'),
            ),
        ],
      ),
    );
  }
}
