import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/glass_tokens.dart';
import '../../core/layout/breakpoints.dart';
import '../../core/widgets/confirm.dart';
import '../../core/widgets/record_widgets.dart';
import '../jobs/job_widgets.dart';
import '../testing/skill_comparison.dart';
import 'seeker_api.dart';
import 'seeker_pages.dart';

final todayProvider = FutureProvider.autoDispose<Map<String, dynamic>>(
  (ref) async =>
      await ref.watch(seekerApiProvider).request('/today')
          as Map<String, dynamic>,
  retry: (_, _) => null,
);

class TodayCard extends ConsumerStatefulWidget {
  const TodayCard({super.key, this.onViewDrafts});

  final VoidCallback? onViewDrafts;

  @override
  ConsumerState<TodayCard> createState() => _TodayCardState();
}

class _TodayCardState extends ConsumerState<TodayCard> {
  bool _busy = false;

  Future<void> _completeStep(Map mission, Map step) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(seekerApiProvider)
          .request(
            '/missions/${mission['id']}/steps/${step['n']}/done',
            method: 'POST',
            body: {'version': mission['steps_version']},
          );
      if (!mounted) return;
      ref.invalidate(missionsProvider);
      ref.invalidate(todayProvider);
    } catch (error) {
      if (mounted) {
        ref.invalidate(missionsProvider);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _step(Map row, List<dynamic> missions, TextStyle? muted) {
    VoidCallback? complete;
    if (!_busy && row['id'] != null && row['status'] != 'done') {
      for (final mission in missions.whereType<Map>()) {
        if (mission['status'] != 'active') continue;
        final step = (mission['steps'] as List)
            .whereType<Map>()
            .where(
              (step) => step['id'] == row['id'] && step['status'] != 'done',
            )
            .firstOrNull;
        if (step != null) {
          complete = () => _completeStep(mission, step);
          break;
        }
      }
    }
    final onComplete = complete;
    final due = row['due'] ?? row['due_at'] ?? row['due_date'];
    final task = _sentence(row['task']);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        SizedBox(
          width: 20,
          height: 32,
          child: Checkbox(
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            semanticLabel: task,
            value: row['status'] == 'done',
            onChanged: onComplete == null ? null : (_) => onComplete(),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                task,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontSize: 14,
                  color: GlassTokens.of(context).text,
                ),
              ),
              if (due != null) Text('Due ${displayDate(due)}', style: muted),
            ],
          ),
        ),
      ],
    );
  }

  Widget _activity(String title, List<Widget> items, {Widget? action}) {
    return Padding(
      padding: _rowPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: GlassTokens.of(context).textSub,
            ),
          ),
          ...items,
          if (action != null) ...[const Spacer(), action],
        ],
      ),
    );
  }

  String _skillLabel(dynamic skill) => switch ('$skill'.toLowerCase()) {
    'sql' => 'SQL',
    'python' => 'Python',
    _ => fieldLabel(skill),
  };

  Future<void> _preference(
    Map row,
    Map preferences,
    String Function(dynamic) skillLabel,
  ) async {
    final missing = (row['reason']['missing_skills'] as List).cast<String>();
    String skill = missing.isEmpty ? '' : missing.first;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const ModalTitle('Review your preference'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Choose a skill gap to mark as acknowledged. Jobs stay visible. This changes only your own preferences.',
              ),
              if (missing.isEmpty)
                TextField(
                  decoration: const InputDecoration(
                    labelText: 'Skill gap to acknowledge',
                  ),
                  onChanged: (value) =>
                      setDialogState(() => skill = value.trim()),
                )
              else
                DropdownButton<String>(
                  value: skill,
                  items: [
                    for (final value in missing)
                      DropdownMenuItem(
                        value: value,
                        child: Text(skillLabel(value)),
                      ),
                  ],
                  onChanged: (value) => setDialogState(() => skill = value!),
                ),
              const Text('Save only if this is what you want.'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: skill.isEmpty || skill.length > 100
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('Confirm preference'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final saved =
          await ref
                  .read(seekerApiProvider)
                  .request(
                    '/helper-preferences',
                    method: 'POST',
                    body: {
                      'skill': skill,
                      'expected_version': preferences['version'],
                      'confirmed': true,
                    },
                  )
              as Map;
      ref.invalidate(todayProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Your preference was saved.'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => _undo('${saved['id']}'),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _undo(String edit) async {
    try {
      await ref
          .read(seekerApiProvider)
          .request('/helper-preferences/$edit/undo', method: 'POST');
      ref.invalidate(todayProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Your previous preference was restored.'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final marker = today.value?['marker'];
    final theme = Theme.of(context);
    final tokens = GlassTokens.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: tokens.textFaint);
    final itemTitle = _itemTitle.copyWith(color: tokens.text);
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: tokens.cardEdge),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 24),
            child: ScreenSize.of(context).isCompact
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 6,
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Today',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (marker is String) StatusChip(label: marker),
                        ],
                      ),
                      Text('You decide what to do next.', style: muted),
                    ],
                  )
                : Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 10,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'Today',
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (marker is String) StatusChip(label: marker),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Text(
                          'You decide what to do next.',
                          textAlign: TextAlign.end,
                          style: muted,
                        ),
                      ),
                    ],
                  ),
          ),
          const Divider(),
          today.when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => Padding(
              padding: _rowPadding,
              child: RetryMessage('$e', () => ref.invalidate(todayProvider)),
            ),
            data: (data) {
              final suggestions = (data['suggestions'] as List).cast<Map>();
              final drafts = (data['drafts'] as List).cast<Map>();
              final steps = (data['steps'] as List).cast<Map>();
              final updates = (data['updates'] as List).cast<Map>();
              final advice = (data['advice'] as List).cast<Map>();
              final preferences = data['preferences'] as Map? ?? const {};
              final ignored =
                  preferences['ignored_skill_gaps'] as List? ?? const [];
              final labels = data['skill_labels'] as Map? ?? const {};
              final plans = steps.any((step) => step['id'] != null)
                  ? ref.watch(missionsProvider)
                  : null;
              final missions = plans?.isLoading == false
                  ? plans?.value ?? const []
                  : const [];
              String skillLabel(dynamic skill) =>
                  labels['$skill'] as String? ?? _skillLabel(skill);

              Widget jobDetails(Map row) {
                final shared = row['reason']['shared_skills'] as List;
                final missing = row['reason']['missing_skills'] as List;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text('${row['title']}', style: itemTitle),
                    if (row['company'] case final String company)
                      Text(company, style: muted),
                    Text(
                      'Covers ${shared.length} of ${shared.length + missing.length} skills'
                      '${shared.isEmpty ? '' : ': ${shared.map(skillLabel).join(', ')}'}',
                      style: muted,
                    ),
                  ],
                );
              }

              Widget jobActions(Map row) => Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (row['job_id'] case final String id)
                    OutlinedButton(
                      style: _outlinedAction(context),
                      onPressed: () => context.push(
                        '/seeker/jobs/${Uri.encodeComponent(id)}',
                      ),
                      child: const Text('View job'),
                    ),
                  TextButton(
                    style: _todayAction.copyWith(
                      foregroundColor: WidgetStateProperty.resolveWith(
                        (states) => states.contains(WidgetState.disabled)
                            ? tokens.textFaint
                            : tokens.textSub,
                      ),
                    ),
                    onPressed: _busy
                        ? null
                        : () => _preference(row, preferences, skillLabel),
                    child: const Text('Not for me'),
                  ),
                ],
              );

              final activities = [
                if (steps.isNotEmpty)
                  _activity('Steps due', [
                    for (final step in steps) _step(step, missions, muted),
                  ]),
                if (suggestions.isNotEmpty)
                  _activity('Suggested job', [
                    for (final (index, row) in suggestions.indexed) ...[
                      jobDetails(row),
                      if (index < suggestions.length - 1) jobActions(row),
                    ],
                  ], action: jobActions(suggestions.last)),
                if (drafts.isNotEmpty)
                  _activity(
                    'Drafts ready',
                    [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          for (final row in drafts)
                            Text('${row['title']}', style: itemTitle),
                          Text(
                            '${drafts.length} application ${drafts.length == 1 ? 'draft' : 'drafts'} to review',
                            style: muted,
                          ),
                        ],
                      ),
                    ],
                    action: widget.onViewDrafts == null
                        ? const Text('Review your drafts.')
                        : OutlinedButton(
                            style: _outlinedAction(context),
                            onPressed: widget.onViewDrafts,
                            child: Text(
                              drafts.length == 1
                                  ? 'Review draft'
                                  : 'Review drafts',
                            ),
                          ),
                  ),
              ];
              final adviceText = advice
                  .map((row) => row['rejection_advice'])
                  .whereType<String>()
                  .where((line) => line.trim().isNotEmpty)
                  .map(_sentence)
                  .join(' ');
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _TodayGap(analysis: data['latest_analysis'] as Map?),
                  const Divider(),
                  if (adviceText.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                      child: Tooltip(
                        message: adviceText,
                        excludeFromSemantics: true,
                        child: Text(
                          adviceText,
                          style: muted,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  if (activities.isNotEmpty && ScreenSize.of(context).isCompact)
                    for (final (index, activity) in activities.indexed) ...[
                      if (index > 0) const Divider(height: 1),
                      activity,
                    ]
                  else if (activities.isNotEmpty)
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (index, activity)
                              in activities.indexed) ...[
                            if (index > 0) const VerticalDivider(width: 1),
                            Expanded(child: activity),
                          ],
                        ],
                      ),
                    ),
                  if (activities.isEmpty &&
                      updates.isEmpty &&
                      adviceText.isEmpty)
                    const Padding(
                      padding: _rowPadding,
                      child: Text(
                        'Nothing needs your attention today. Go at your own pace.',
                      ),
                    ),
                  if (ignored.isNotEmpty)
                    Padding(
                      padding: _rowPadding,
                      child: Text(
                        'Acknowledged skill gaps: ${ignored.map(skillLabel).join(', ')}',
                      ),
                    ),
                  for (final row in updates)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 24,
                      ),
                      title: const Text('Application update'),
                      trailing: statusChip(row['status']),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

const _rowPadding = EdgeInsets.symmetric(vertical: 20, horizontal: 24);
const _itemTitle = TextStyle(fontSize: 14, fontWeight: FontWeight.w600);
final _todayAction = TextButton.styleFrom(
  minimumSize: const Size(0, 32),
  maximumSize: const Size(double.infinity, 32),
  padding: const EdgeInsets.symmetric(horizontal: 12),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  visualDensity: VisualDensity.standard,
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
  textStyle: const TextStyle(
    fontFamily: appFont,
    fontSize: 13,
    fontWeight: FontWeight.w600,
  ),
);

ButtonStyle _outlinedAction(BuildContext context) => _todayAction.copyWith(
  foregroundColor: WidgetStatePropertyAll(GlassTokens.of(context).text),
  side: WidgetStatePropertyAll(
    BorderSide(color: GlassTokens.of(context).cardEdge),
  ),
);

String _sentence(dynamic value) =>
    "${'${value ?? ''}'.trim().replaceAll(RegExp(r'[.]{2,}'), '.').replaceAll(RegExp(r'[.]+$'), '')}.";

class _TodayGap extends StatelessWidget {
  const _TodayGap({required this.analysis});
  final Map? analysis;

  @override
  Widget build(BuildContext context) {
    final latest = analysis;
    final skills = (latest?['skills'] as List? ?? const []).cast<Map>();
    final core = skills.where((skill) => skill['core'] == true);
    final shown = core.where((skill) => skill['found'] != null).length;
    final top = topMissingSkill(skills);
    final gain = top?['gain'];
    final detailed = latest != null && skills.isNotEmpty;
    final theme = Theme.of(context);
    final tokens = GlassTokens.of(context);
    final compact = ScreenSize.of(context).isCompact;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        if (!detailed)
          Text(
            latest == null
                ? 'Analyse a resume to see which skills it shows.'
                : 'Your latest analysis for ${latest['role']} has no skill-by-skill detail. Analyse again to see your gap.',
          )
        else ...[
          Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'You show '),
                TextSpan(
                  text: '$shown of ${core.length}',
                  style: _itemTitle.copyWith(fontSize: 16),
                ),
                TextSpan(text: ' core skills for ${latest['role']}.'),
                if (gain != null) ...[
                  TextSpan(
                    text: " Showing ${top!['name']} is worth the most: ",
                  ),
                  TextSpan(
                    text: '+$gain points',
                    style: TextStyle(
                      color: tokens.success,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const TextSpan(text: '.'),
                ],
              ],
            ),
            style: theme.textTheme.bodyLarge,
          ),
          if (core.isNotEmpty)
            Wrap(
              spacing: SkillGapTokens.gap,
              runSpacing: SkillGapTokens.gap,
              children: [
                for (final skill in core)
                  Semantics(
                    label: switch (skill['found']) {
                      'work' => 'Used at work',
                      'listed' => 'Listed only',
                      _ => 'Not shown',
                    },
                    child: SkillProofSlot(
                      compact: true,
                      height: 28,
                      radius: const BorderRadius.all(Radius.circular(6)),
                      found: skill['found'],
                      child: Text(
                        '${skill['name']}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ],
    );
    final action = OutlinedButton(
      style: _outlinedAction(context),
      onPressed: detailed
          ? () => context.push(
              Uri(
                path: '/seeker/analyse',
                queryParameters: {'analysis': latest['id'] as String},
              ).toString(),
            )
          : () => context.go('/seeker/analyse'),
      child: Text(detailed ? 'See the whole gap' : 'Analyse a resume'),
    );
    // Stacked on a phone so the text gets the full width.
    return Padding(
      padding: _rowPadding,
      child: compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [text, action],
            )
          : Row(
              spacing: 24,
              children: [
                Expanded(child: text),
                action,
              ],
            ),
    );
  }
}
