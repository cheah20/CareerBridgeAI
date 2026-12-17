import 'package:flutter/material.dart';

import '../../app/theme/glass_tokens.dart';
import '../../core/layout/bento.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/record_widgets.dart';
import '../../core/widgets/list_parts.dart';
import '../../core/widgets/page_parts.dart';
import '../shell/server_status.dart';
import '../jobs/job_widgets.dart';

/// Admin dashboard with sample numbers (real data arrives in Phases 5 and 6).
class AdminOverviewPage extends StatefulWidget {
  const AdminOverviewPage({
    super.key,
    this.dashboard,
    this.models,
    this.live = false,
    this.showAi = true,
  });

  final Map? dashboard;
  final Map? models;
  final bool live;

  /// A regular admin sees account and review numbers, not model or agent data.
  final bool showAi;

  @override
  State<AdminOverviewPage> createState() => _AdminOverviewPageState();
}

class _AdminOverviewPageState extends State<AdminOverviewPage> {
  DateTime _refreshed = DateTime.now();
  bool _refreshing = false;

  // Short wait so the admin can see the refresh happen (idea from Ong's page).
  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    await Future<void>.delayed(const Duration(milliseconds: 800));
    if (!mounted) return;
    setState(() {
      _refreshing = false;
      _refreshed = DateTime.now();
    });
  }

  // Sample counts per application status; they add up to the active total.
  static const _statuses = [
    ('applied', 'Applied', 1420),
    ('under_review', 'Under review', 980),
    ('shortlisted', 'Shortlisted', 512),
    ('interview', 'Interview', 301),
    ('offer', 'Offer', 96),
    ('hired', 'Hired', 74),
    ('rejected', 'Rejected', 88),
    ('withdrawn', 'Withdrawn', 20),
  ];

  String get _time {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(_refreshed.hour)}:${two(_refreshed.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final dashboard = widget.dashboard ?? const {};
    final breakdown = dashboard['applications_by_status'] as Map?;
    final statuses = [
      for (final (status, label, sample) in _statuses)
        (label, widget.live ? (breakdown?[status] as int?) ?? 0 : sample),
    ];
    final total = statuses.fold<int>(0, (sum, s) => sum + s.$2);
    final most = statuses.fold<int>(0, (max, s) => s.$2 > max ? s.$2 : max);
    final models = widget.models ?? const {};
    final deployed = models['deployed'];
    final model = (models['versions'] as List? ?? [])
        .whereType<Map>()
        .where((row) => deployed != null && row['version'] == deployed)
        .firstOrNull;
    String value(String key, String sample) =>
        widget.live ? '${dashboard[key] ?? 'Unavailable'}' : sample;
    final users = dashboard['users'];
    final active = dashboard['active_users'];
    // fields a regular admin no longer receives stay hidden instead of showing 0
    final runs = widget.live ? dashboard['agent_runs'] : '0';
    final errors = !widget.live || dashboard['errors'] != null;
    final applications = GlassCard(
      child: BentoFill(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const CardHeader(title: 'Applications by status'),
            if (widget.live && breakdown == null)
              const Text('No status counts to display.')
            else
              for (final (label, count) in statuses)
                _StatusRow(
                  label: label,
                  count: count,
                  share: most == 0 ? 0 : count / most,
                  color: _statusColor(t, label),
                ),
          ],
        ),
      ),
    );
    final modelCard = GlassCard(
      child: BentoFill(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CardHeader(
              title: 'Current AI model',
              status: StatusChip(
                label: widget.live
                    ? (deployed == null ? 'Unavailable' : 'Active')
                    : 'Online',
              ),
            ),
            _Fact(
              label: 'Version',
              value: widget.live
                  ? '${deployed ?? 'Unavailable'}'
                  : 'v2, linear SVM with TF-IDF',
            ),
            _Fact(
              label: 'Deployed',
              value: widget.live
                  ? displayDate(model?['deployed_at'])
                  : '18 Oct 2026',
            ),
          ],
        ),
      ),
    );
    final errorsCard = GlassCard(
      child: BentoFill(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CardHeader(
              title: widget.live ? 'Recorded errors' : 'Recent errors',
              trailing: widget.live ? null : 'Last 24 hours',
            ),
            if (widget.live)
              _Fact(label: 'Failed runs', value: value('errors', '0'))
            else ...[
              _Fact(label: 'Critical errors', badge: StatusChip(label: '0')),
              _Fact(label: 'Warnings', badge: StatusChip(label: '3')),
              _Fact(label: 'System health', badge: StatusChip(label: 'Good')),
            ],
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.live)
          PageHeader(
            kicker: 'Admin dashboard',
            title: 'Everything running smoothly',
            subtitle:
                'System overview and numbers at a glance. Last refreshed at $_time.',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ServerStatusChip(),
                const SizedBox(width: 8),
                const StatusChip(label: 'Sample data'),
                const SizedBox(width: 12),
                FilledButton.icon(
                  onPressed: _refreshing ? null : _refresh,
                  icon: _refreshing
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh, size: 18),
                  label: Text(_refreshing ? 'Refreshing…' : 'Refresh data'),
                ),
              ],
            ),
          ),
        const _SectionTitle('Users per role'),
        StatStrip(
          items: [
            StatItem(
              'Total users',
              value('users', '12,845'),
              active is int ? '$active active' : 'All accounts',
              leading: users is int && active is int
                  ? Semantics(
                      label: '$active of $users accounts active',
                      excludeSemantics: true,
                      child: ScoreRing(
                        score: users == 0 ? 0 : (active * 100 / users).round(),
                        size: 52,
                      ),
                    )
                  : null,
            ),
            StatItem(
              'Job seekers',
              value('job_seekers', '10,240'),
              'All seeker accounts',
            ),
            StatItem(
              'Recruiters',
              value('recruiters', '2,580'),
              'Employer accounts',
            ),
            StatItem('Admins', value('admins', '25'), 'Admin accounts'),
          ],
        ),
        const SizedBox(height: Gaps.card),
        _SectionTitle('System operations'),
        StatStrip(
          items: [
            StatItem(
              'Company reviews',
              value('pending_companies', '18'),
              'Waiting for checking',
            ),
            StatItem(
              'Job reviews',
              value('pending_jobs', '42'),
              'New posts to approve',
            ),
            StatItem(
              widget.live ? 'Applications' : 'Active applications',
              value('applications', _format(total)),
              'Across all jobs',
            ),
            if (widget.live && widget.showAi && runs != null)
              StatItem('Preparation runs', '$runs', 'Recorded runs')
            else if (!widget.live)
              const StatItem(
                'API requests today',
                '842k',
                'Within the daily limit',
              ),
          ],
        ),
        const SizedBox(height: Gaps.card),
        if (widget.showAi)
          BentoRow(
            height: 356,
            flex: const [8, 4],
            children: [
              applications,
              LayoutBuilder(
                builder: (context, box) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: Gaps.card,
                  children: [
                    for (final card in [modelCard, if (errors) errorsCard])
                      box.hasBoundedHeight ? Expanded(child: card) : card,
                  ],
                ),
              ),
            ],
          )
        else
          applications,
      ],
    );
  }

  static String _format(int n) {
    final s = n.toString();
    return s.length > 3
        ? '${s.substring(0, s.length - 3)},${s.substring(s.length - 3)}'
        : s;
  }

  // Green for good outcomes, amber while waiting, red for rejected, grey for the rest.
  static Color _statusColor(GlassTokens t, String status) => switch (status) {
    'Offer' || 'Hired' => t.success,
    'Shortlisted' || 'Interview' => t.accent,
    'Rejected' => t.danger,
    'Withdrawn' => t.textFaint,
    _ => t.warning,
  };
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: t.text,
        ),
      ),
    );
  }
}

/// One application status: name, a bar against the largest status, and the count.
class _StatusRow extends StatelessWidget {
  const _StatusRow({
    required this.label,
    required this.count,
    required this.share,
    required this.color,
  });

  final String label;
  final int count;
  final double share;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: Text(label, style: TextStyle(fontSize: 14, color: t.text)),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: share,
                minHeight: 8,
                backgroundColor: t.row,
                color: color,
              ),
            ),
          ),
          SizedBox(
            width: 64,
            child: Text(
              _AdminOverviewPageState._format(count),
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: t.text,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A label with either a plain value or a small badge.
class _Fact extends StatelessWidget {
  const _Fact({required this.label, this.value, this.badge});

  final String label;
  final String? value;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: TextStyle(fontSize: 14, color: t.textSub),
            ),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child:
                  badge ??
                  Text(
                    value ?? '',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: t.text,
                    ),
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
