import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/glass_tokens.dart';
import '../../app/theme/status_palette.dart';
import '../layout/breakpoints.dart';
import 'confirm.dart';

class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.label});
  final String label;

  static const neutral = (
    StatusPalette.neutralBackground,
    StatusPalette.neutralText,
  );
  static const colors = {
    'Applied': neutral,
    'Under review': StatusPalette.info,
    'Shortlisted': StatusPalette.shortlist,
    'Interview': StatusPalette.interview,
    'Offer': StatusPalette.success,
    'Hired': StatusPalette.success,
    'Verified': StatusPalette.success,
    'Live': StatusPalette.success,
    'Rejected': StatusPalette.danger,
    'Waiting review': StatusPalette.warning,
    'Awaiting review': StatusPalette.warning,
    'Self reported': StatusPalette.warning,
    'Self-reported': StatusPalette.warning,
    'Listed only': StatusPalette.warning,
    'Withdrawn': neutral,
    'Previous': neutral,
    'Not shown': neutral,
    'Published': StatusPalette.success,
    'Completed': StatusPalette.success,
    'Done': StatusPalette.success,
    'Active': StatusPalette.success,
    'Enabled': StatusPalette.success,
    'Pending': StatusPalette.warning,
    'Locked': StatusPalette.danger,
    'Super admin': StatusPalette.info,
    'Expired': StatusPalette.warning,
    'Running': StatusPalette.info,
    'Waiting for approval': StatusPalette.warning,
    'Standby': StatusPalette.info,
    'Paused': StatusPalette.warning,
    'Unverified company': StatusPalette.warning,
    'Unverified': StatusPalette.warning,
    'Awaiting another review': StatusPalette.warning,
    'Failed': StatusPalette.danger,
    'Passed': StatusPalette.success,
    'Documented': StatusPalette.success,
    'Missing': StatusPalette.danger,
    'Hypothetical': StatusPalette.info,
    'Disabled': StatusPalette.danger,
    'Answered': StatusPalette.success,
    'Awaiting answer': StatusPalette.warning,
  };

  @override
  Widget build(BuildContext context) {
    final pair = colors[label] ?? neutral;
    return Align(
      alignment: Alignment.centerLeft,
      widthFactor: 1,
      heightFactor: 1,
      child: Container(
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
    final t = GlassTokens.of(context);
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
          color: tile ? t.focusCard : StatusPalette.infoBackground,
          shape: tile ? BoxShape.rectangle : BoxShape.circle,
          borderRadius: tile ? BorderRadius.circular(20) : null,
        ),
        child: ExcludeSemantics(
          child: Text(
            initials,
            style: TextStyle(
              fontSize: size / 3,
              fontWeight: FontWeight.bold,
              color: tile ? t.focusText : StatusPalette.infoText,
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
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            if (subtitle.isNotEmpty)
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 13,
                  color: GlassTokens.of(context).textFaint,
                ),
              ),
          ],
        ),
      ),
    ],
  );
}

class KeyFactsGrid extends StatelessWidget {
  const KeyFactsGrid({
    super.key,
    required this.facts,
    this.inverse = false,
    this.singleRow = false,
  });
  final bool singleRow;
  final Map<String, dynamic> facts;
  final bool inverse;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final entries = facts.entries
          .where(
            (entry) =>
                entry.value != null && '${entry.value}'.trim().isNotEmpty,
          )
          .toList();
      final columns =
          singleRow &&
              entries.isNotEmpty &&
              constraints.maxWidth / entries.length >= 125
          ? entries.length
          : constraints.maxWidth < 240
          ? 1
          : constraints.maxWidth < 540
          ? 2
          : 3;
      final width = (constraints.maxWidth - (columns - 1) * 20) / columns;
      return Wrap(
        spacing: 20,
        runSpacing: 12,
        children: [
          for (final entry in entries)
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
                          ? GlassTokens.of(context).focusTextSub
                          : GlassTokens.of(context).textFaint,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${entry.value}',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: inverse
                          ? GlassTokens.of(context).focusText
                          : GlassTokens.of(context).text,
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
              foregroundColor: GlassTokens.of(context).danger,
              side: const BorderSide(color: StatusPalette.dangerBorder),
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
          Text(
            'Next step',
            style: TextStyle(
              fontSize: 13,
              color: GlassTokens.of(context).textFaint,
            ),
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
                      ? GlassTokens.of(context).focusCard
                      : GlassTokens.of(context).card,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${index + 1} · $stage',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: stage == current
                        ? GlassTokens.of(context).focusText
                        : GlassTokens.of(context).textFaint,
                  ),
                ),
              )
            else
              TextButton(
                style: TextButton.styleFrom(
                  backgroundColor: stage == current
                      ? GlassTokens.of(context).focusCard
                      : stage == next
                      ? GlassTokens.of(context).selected
                      : GlassTokens.of(context).card,
                  foregroundColor: stage == current
                      ? GlassTokens.of(context).focusText
                      : GlassTokens.of(context).textSub,
                ),
                onPressed: !enabled || stage != next
                    ? null
                    : () async {
                        final yes = await confirmAction(
                          context,
                          title: 'Change application status?',
                          detail: 'Move to $stage? This change is recorded in the history.',
                        );
                        if (yes && context.mounted) onMove(stage);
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
    this.columnSpacing = 20,
    this.onPrevious,
    this.onNext,
  });
  final List<String> headings;
  final List<List<Widget>> rows;
  final int total;
  final int start;
  final double columnSpacing;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Phones get one block per row instead of a squeezed table.
        if (ScreenSize.of(context).isCompact)
          for (final (i, row) in rows.indexed)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                border: i == 0
                    ? null
                    : Border(
                        top: BorderSide(color: Theme.of(context).dividerColor),
                      ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (row.isNotEmpty) row.first,
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 20,
                    runSpacing: 10,
                    children: [
                      for (final (j, cell) in row.indexed.skip(1))
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              j < headings.length ? headings[j] : '',
                              style: TextStyle(
                                fontSize: 12,
                                color: GlassTokens.of(context).textFaint,
                              ),
                            ),
                            const SizedBox(height: 4),
                            cell,
                          ],
                        ),
                    ],
                  ),
                ],
              ),
            )
        else
        LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth),
              child: DataTable(
                headingRowHeight: 44,
                dataRowMinHeight: 72,
                dataRowMaxHeight: double.infinity,
                columnSpacing: columnSpacing,
                horizontalMargin: 20,
                headingTextStyle: TextStyle(
                  fontSize: 13,
                  color: GlassTokens.of(context).textFaint,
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
                            ? GlassTokens.of(context).row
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
    this.marker,
    this.onTap,
  });
  final String title;
  final String body;
  final String time;
  final String kind;
  final String? marker;
  final bool unread;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = switch (kind) {
      'INT' => StatusPalette.interview,
      'REP' => StatusPalette.success,
      'JOB' => StatusPalette.warning,
      _ => StatusPalette.info,
    };
    // The time column squeezes the title on phones, so it moves below.
    final compact = ScreenSize.of(context).isCompact;
    final t = GlassTokens.of(context);
    final when = Text(
      time,
      style: TextStyle(fontSize: 13, color: t.textFaint),
    );
    return OwnerFocusRing(
      child: Material(
        color: t.card,
        child: InkWell(
          onTap: onTap,
          hoverColor: t.row,
          child: Padding(
            padding: EdgeInsets.all(compact ? 16 : 20),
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
                  child: Icon(switch (kind) {
                    'INT' => Icons.event_outlined,
                    'REP' => Icons.flag_outlined,
                    'JOB' => Icons.work_outline,
                    _ => Icons.notifications_outlined,
                  }, color: colors.$2),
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
                      if (compact) ...[const SizedBox(height: 2), when],
                      if (marker != null)
                        Text(
                          marker!,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      if (body.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          body,
                          style: TextStyle(
                            fontSize: 15,
                            color: t.textSub,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (!compact) when,
                    if (unread)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        // Give the unread dot its own node so screen readers hear it last.
                        child: Semantics(
                          label: 'Unread',
                          container: true,
                          child: Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: t.ink,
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
      ),
    );
  }
}
