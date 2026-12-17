import 'package:flutter/material.dart';

import '../../app/theme/glass_tokens.dart';
import '../../core/layout/breakpoints.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/record_widgets.dart';

class ProfileEditButton extends StatelessWidget {
  const ProfileEditButton({
    super.key,
    required this.label,
    required this.editing,
    this.onPressed,
  });

  final String label;
  final bool editing;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: onPressed,
    icon: Icon(editing ? Icons.check : Icons.edit_outlined, size: 16),
    label: Text(editing ? 'Done editing' : label),
  );
}

class ProfileSection extends StatelessWidget {
  const ProfileSection({
    super.key,
    required this.title,
    required this.children,
    this.editing = false,
    this.busy = false,
    this.onEdit,
  });

  final String title;
  final List<Widget> children;
  final bool editing;
  final bool busy;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final heading = Text(
      title,
      style: Theme.of(context).textTheme.sectionHeading
          ?.copyWith(color: t.text),
    );
    final action = onEdit == null
        ? null
        : ProfileEditButton(
            label: 'Edit ${title.toLowerCase()}',
            editing: editing,
            onPressed: busy ? null : onEdit,
          );
    final header = ScreenSize.of(context).isCompact
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [heading, ?action],
          )
        : Row(
            children: [
              Expanded(child: heading),
              if (action != null) ...[const SizedBox(width: 12), action],
            ],
          );
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Padding(padding: const EdgeInsets.only(bottom: 4), child: header),
          ...children,
        ],
      ),
    );
  }
}

class ProfileHeaderCard extends StatelessWidget {
  const ProfileHeaderCard({
    super.key,
    required this.name,
    required this.headline,
    required this.location,
    required this.openToWork,
    required this.editing,
    this.busy = false,
    this.onEdit,
    this.editFields,
  });

  final String name;
  final String headline;
  final String location;
  final bool openToWork;
  final bool editing;
  final bool busy;
  final VoidCallback? onEdit;
  final Widget? editFields;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final theme = Theme.of(context);
    final avatar = InitialsAvatar(
      name: name.trim().isEmpty ? '?' : name.trim(),
      size: 64,
    );
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              name.trim().isEmpty ? 'Your profile' : name.trim(),
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                color: t.text,
              ),
            ),
            if (openToWork && !editing)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: t.successSoft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'Open to work',
                  style: TextStyle(
                    color: t.success,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),
        if (headline.trim().isNotEmpty)
          Text(
            headline.trim(),
            style: TextStyle(fontSize: 15, color: t.textSub),
          ),
        if (location.trim().isNotEmpty)
          Row(
            children: [
              Icon(Icons.place_outlined, size: 16, color: t.textSub),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  location.trim(),
                  style: TextStyle(fontSize: 14, color: t.textSub),
                ),
              ),
            ],
          ),
      ],
    );
    final button = ProfileEditButton(
      label: 'Edit headline',
      editing: editing,
      onPressed: busy ? null : onEdit,
    );
    final compact = ScreenSize.of(context).isCompact;
    return GlassCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          if (compact) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                avatar,
                const SizedBox(width: 16),
                Expanded(child: details),
              ],
            ),
            Align(alignment: Alignment.centerLeft, child: button),
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                avatar,
                const SizedBox(width: 16),
                Expanded(child: details),
                const SizedBox(width: 12),
                button,
              ],
            ),
          if (editing && editFields != null) editFields!,
        ],
      ),
    );
  }
}

class ProfileCompletenessCard extends StatelessWidget {
  const ProfileCompletenessCard({super.key, required this.percent});

  final int percent;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHeader(title: 'Profile completeness'),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: percent.clamp(0, 100) / 100,
                    minHeight: 8,
                    backgroundColor: t.row,
                    color: t.accent,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '$percent%',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: t.text,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
