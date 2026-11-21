import 'package:flutter/material.dart';

class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.label});
  final String label;

  static const neutral = (Color(0xFFEEF1F6), Color(0xFF374151));
  static const colors = {
    'Applied': neutral,
    'Under review': (Color(0xFFE7EEFB), Color(0xFF1F4FA8)),
    'Shortlisted': (Color(0xFFE6F4F7), Color(0xFF0B5F73)),
    'Interview': (Color(0xFFF1E9FB), Color(0xFF5B2BA0)),
    'Offer': (Color(0xFFE6F4EE), Color(0xFF04694B)),
    'Hired': (Color(0xFFE6F4EE), Color(0xFF04694B)),
    'Verified': (Color(0xFFE6F4EE), Color(0xFF04694B)),
    'Live': (Color(0xFFE6F4EE), Color(0xFF04694B)),
    'Rejected': (Color(0xFFFDECEC), Color(0xFFA3231B)),
    'Waiting review': (Color(0xFFFFF4E5), Color(0xFF8A4B06)),
    'Awaiting review': (Color(0xFFFFF4E5), Color(0xFF8A4B06)),
    'Self reported': (Color(0xFFFFF4E5), Color(0xFF8A4B06)),
    'Self-reported': (Color(0xFFFFF4E5), Color(0xFF8A4B06)),
    'Listed only': (Color(0xFFFFF4E5), Color(0xFF8A4B06)),
    'Withdrawn': neutral,
    'Previous': neutral,
    'Not shown': neutral,
    'Published': (Color(0xFFE6F4EE), Color(0xFF04694B)),
    'Completed': (Color(0xFFE6F4EE), Color(0xFF04694B)),
    'Done': (Color(0xFFE6F4EE), Color(0xFF04694B)),
    'Active': (Color(0xFFE6F4EE), Color(0xFF04694B)),
    'Running': (Color(0xFFE7EEFB), Color(0xFF1F4FA8)),
    'Waiting for approval': (Color(0xFFFFF4E5), Color(0xFF8A4B06)),
    'Standby': (Color(0xFFE7EEFB), Color(0xFF1F4FA8)),
    'Paused': (Color(0xFFFFF4E5), Color(0xFF8A4B06)),
    'Unverified company': (Color(0xFFFFF4E5), Color(0xFF8A4B06)),
    'Unverified': (Color(0xFFFFF4E5), Color(0xFF8A4B06)),
    'Awaiting another review': (Color(0xFFFFF4E5), Color(0xFF8A4B06)),
    'Failed': (Color(0xFFFDECEC), Color(0xFFA3231B)),
    'Disabled': (Color(0xFFFDECEC), Color(0xFFA3231B)),
  };

  @override
  Widget build(BuildContext context) {
    final pair = colors[label] ?? neutral;
    return Container(
      constraints: const BoxConstraints(minHeight: 26),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: pair.$1,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: pair.$2,
        ),
      ),
    );
  }
}

class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar({
    super.key,
    required this.name,
    this.size = 40,
    this.tile = false,
  });
  final String name;
  final double size;
  final bool tile;

  @override
  Widget build(BuildContext context) {
    final words = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty);
    final initials = words
        .take(2)
        .map((word) => word.characters.first)
        .join()
        .toUpperCase();
    return Semantics(
      label: name,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: tile ? const Color(0xFF111827) : const Color(0xFFE7EEFB),
          shape: tile ? BoxShape.rectangle : BoxShape.circle,
          borderRadius: tile ? BorderRadius.circular(20) : null,
        ),
        child: ExcludeSemantics(
          child: Text(
            initials,
            style: TextStyle(
              fontSize: size / 3,
              fontWeight: FontWeight.bold,
              color: tile ? Colors.white : const Color(0xFF1F4FA8),
            ),
          ),
        ),
      ),
    );
  }
}

class NameCell extends StatelessWidget {
  const NameCell({super.key, required this.name, this.subtitle = ''});
  final String name;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      InitialsAvatar(name: name),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
            if (subtitle.isNotEmpty)
              Text(
                subtitle,
                style: const TextStyle(fontSize: 13, color: Color(0xFF5F6B7A)),
              ),
          ],
        ),
      ),
    ],
  );
}

class KeyFactsGrid extends StatelessWidget {
  const KeyFactsGrid({super.key, required this.facts, this.inverse = false});
  final Map<String, dynamic> facts;
  final bool inverse;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth < 240
          ? 1
          : constraints.maxWidth < 540
          ? 2
          : 3;
      final width = (constraints.maxWidth - (columns - 1) * 20) / columns;
      return Wrap(
        spacing: 20,
        runSpacing: 20,
        children: [
          for (final entry in facts.entries)
            if (entry.value != null && '${entry.value}'.trim().isNotEmpty)
              SizedBox(
                width: width,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.key,
                      style: TextStyle(
                        fontSize: 13,
                        color: inverse
                            ? const Color(0xFFB9C2D0)
                            : const Color(0xFF5F6B7A),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${entry.value}',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: inverse ? Colors.white : const Color(0xFF111827),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      );
    },
  );
}

class AvailableAction extends StatelessWidget {
  const AvailableAction({
    super.key,
    required this.label,
    this.onPressed,
    this.primary = false,
    this.destructive = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    if (onPressed == null) return const SizedBox.shrink();
    if (primary) return FilledButton(onPressed: onPressed, child: Text(label));
    return OutlinedButton(
      style: destructive
          ? OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFA3231B),
              side: const BorderSide(color: Color(0xFFF3C2BE)),
            )
          : null,
      onPressed: onPressed,
      child: Text(label),
    );
  }
}

class NextStepCard extends StatelessWidget {
  const NextStepCard({
    super.key,
    required this.sentence,
    required this.action,
    this.onPressed,
  });
  final String sentence;
  final String action;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Next step',
            style: TextStyle(fontSize: 13, color: Color(0xFF5F6B7A)),
          ),
          const SizedBox(height: 12),
          Text(
            sentence,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 14),
          AvailableAction(label: action, primary: true, onPressed: onPressed),
        ],
      ),
    ),
  );
}

class StageStepper extends StatelessWidget {
  const StageStepper({
    super.key,
    required this.current,
    this.next,
    required this.onMove,
    this.enabled = true,
  });
  final String current;
  final String? next;
  final ValueChanged<String> onMove;
  final bool enabled;
  static const stages = [
    'Applied',
    'Under review',
    'Shortlisted',
    'Interview',
    'Offer',
    'Hired',
  ];

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(6),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final (index, stage) in stages.indexed)
            if (stage != next || !enabled)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: stage == current
                      ? const Color(0xFF111827)
                      : Colors.white,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${index + 1} · $stage',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: stage == current
                        ? Colors.white
                        : const Color(0xFF5F6B7A),
                  ),
                ),
              )
            else
              TextButton(
                style: TextButton.styleFrom(
                  backgroundColor: stage == current
                      ? const Color(0xFF111827)
                      : stage == next
                      ? const Color(0xFFE7EEFB)
                      : Colors.white,
                  foregroundColor: stage == current
                      ? Colors.white
                      : const Color(0xFF4B5563),
                ),
                onPressed: !enabled || stage != next
                    ? null
                    : () async {
                        final yes = await showDialog<bool>(
                          context: context,
                          builder: (context) => AlertDialog(
                            title: const Text('Change application status?'),
                            content: Text(
                              'Move to $stage? This change is recorded in the history.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(context, false),
                                child: const Text('Cancel'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(context, true),
                                child: const Text('Confirm'),
                              ),
                            ],
                          ),
                        );
                        if (yes == true && context.mounted) onMove(stage);
                      },
                child: Text('${index + 1} · $stage'),
              ),
        ],
      ),
    ),
  );
}

class ReviewDataTable extends StatelessWidget {
  const ReviewDataTable({
    super.key,
    required this.headings,
    required this.rows,
    required this.total,
    this.start = 0,
    this.onPrevious,
    this.onNext,
  });
  final List<String> headings;
  final List<List<Widget>> rows;
  final int total;
  final int start;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth),
              child: DataTable(
                headingRowHeight: 44,
                dataRowMinHeight: 72,
                dataRowMaxHeight: double.infinity,
                columnSpacing: 20,
                horizontalMargin: 20,
                headingTextStyle: const TextStyle(
                  fontSize: 13,
                  color: Color(0xFF5F6B7A),
                ),
                columns: [
                  for (final heading in headings)
                    DataColumn(label: Text(heading)),
                ],
                rows: [
                  for (final row in rows)
                    DataRow(
                      color: WidgetStateProperty.resolveWith(
                        (states) => states.contains(WidgetState.hovered)
                            ? const Color(0xFFF8FAFD)
                            : null,
                      ),
                      cells: [for (final cell in row) DataCell(cell)],
                    ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Showing ${rows.isEmpty ? 0 : start + 1}–${start + rows.length} of $total',
                  style: const TextStyle(fontSize: 13),
                ),
              ),
              AvailableAction(label: 'Previous', onPressed: onPrevious),
              const SizedBox(width: 8),
              AvailableAction(label: 'Next', onPressed: onNext),
            ],
          ),
        ),
      ],
    ),
  );
}

class NotificationListItem extends StatelessWidget {
  const NotificationListItem({
    super.key,
    required this.title,
    required this.body,
    required this.time,
    required this.kind,
    required this.unread,
    this.onTap,
  });
  final String title;
  final String body;
  final String time;
  final String kind;
  final bool unread;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = switch (kind) {
      'INT' => const (Color(0xFFF1E9FB), Color(0xFF5B2BA0)),
      'REP' => const (Color(0xFFE6F4EE), Color(0xFF04694B)),
      'JOB' => const (Color(0xFFFFF4E5), Color(0xFF8A4B06)),
      _ => const (Color(0xFFE7EEFB), Color(0xFF1F4FA8)),
    };
    return Material(
      color: Colors.white,
      child: InkWell(
        onTap: onTap,
        hoverColor: const Color(0xFFF8FAFD),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.$1,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  kind,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: colors.$2,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontWeight: unread
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      body,
                      style: const TextStyle(
                        fontSize: 15,
                        color: Color(0xFF4B5563),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    time,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF5F6B7A),
                    ),
                  ),
                  if (unread)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      // its own node, so a screen reader hears it after the item
                      child: Semantics(
                        label: 'Unread',
                        container: true,
                        child: Container(
                          width: 10,
                          height: 10,
                          decoration: const BoxDecoration(
                            color: Color(0xFF2F6FDB),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
