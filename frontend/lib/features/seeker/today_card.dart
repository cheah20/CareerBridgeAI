import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/glass_tokens.dart';
import '../testing/skill_comparison.dart';

import '../jobs/job_widgets.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/page_parts.dart';
import '../../core/widgets/redesign_parts.dart';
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

  Widget _section(String title) => Text(
    title,
    style: Theme.of(context).textTheme.titleLarge
        ?.copyWith(fontWeight: FontWeight.w600),
  );

  Widget _activity(List<Widget> children) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: SkillGapTokens.gap,
    children: children,
  );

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
          title: const Text('Review your preference'),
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
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CardHeader(
              title: 'Today',
              status: marker is String ? StatusChip(label: marker) : null,
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                'You decide what to do next.',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: GlassTokens.of(context).textSub),
              ),
            ),
            today.when(
              loading: () => const LinearProgressIndicator(),
              error: (e, _) =>
                  RetryMessage('$e', () => ref.invalidate(todayProvider)),
              data: (data) {
                final suggestions = data['suggestions'] as List;
                final drafts = data['drafts'] as List;
                final steps = data['steps'] as List;
                final updates = data['updates'] as List;
                final advice = data['advice'] as List;
                final preferences = data['preferences'] as Map;
                final labels = data['skill_labels'] as Map? ?? const {};
                String skillLabel(dynamic skill) =>
                    labels['$skill'] as String? ?? _skillLabel(skill);
                final activities = [
                  if (steps.isNotEmpty)
                    _activity([
                      _section('Steps due'),
                      for (final row in steps.cast<Map>())
                        ListTile(
                          leading: Checkbox(
                            value: row['status'] == 'done',
                            onChanged: null,
                          ),
                          title: Text(_sentence(row['task'])),
                          subtitle: Text(
                            'Due: ${displayDate(row['due'] ?? row['due_at'] ?? row['due_date'])}',
                          ),
                        ),
                    ]),
                  if (suggestions.isNotEmpty)
                    _activity([
                      _section('Suggested job'),
                      for (final row in suggestions.cast<Map>())
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final title = row['job_id'] is String
                                    ? TextButton(
                                        style: TextButton.styleFrom(
                                          alignment: Alignment.centerLeft,
                                          padding: EdgeInsets.zero,
                                        ),
                                        onPressed: () => context.push(
                                          '/seeker/jobs/${Uri.encodeComponent(row['job_id'] as String)}',
                                        ),
                                        child: Text('${row['title']}'),
                                      )
                                    : Text('${row['title']}');
                                final dismiss = OutlinedButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _preference(
                                          row,
                                          preferences,
                                          skillLabel,
                                        ),
                                  child: const Text('Not for me'),
                                );
                                if (constraints.maxWidth < 255) {
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [title, dismiss],
                                  );
                                }
                                return Row(
                                  children: [
                                    Expanded(child: title),
                                    dismiss,
                                  ],
                                );
                              },
                            ),
                            if (row['company'] case final String company)
                              Text(
                                company,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            const Text('Shared skills'),
                            Wrap(
                              spacing: 4,
                              children: [
                                for (final skill
                                    in row['reason']['shared_skills'] as List)
                                  Chip(label: Text(skillLabel(skill))),
                              ],
                            ),
                            if ((row['reason']['missing_skills'] as List)
                                .isNotEmpty) ...[
                              const Text('Missing skills'),
                              Wrap(
                                spacing: 4,
                                children: [
                                  for (final skill
                                      in row['reason']['missing_skills']
                                          as List)
                                    Chip(label: Text(skillLabel(skill))),
                                ],
                              ),
                            ],
                            Text(
                              'Skill coverage ${(row['reason']['coverage'] as num).toString().replaceFirst(RegExp(r'\.0$'), '')}%',
                            ),
                          ],
                        ),
                    ]),
                  if (drafts.isNotEmpty)
                    _activity([
                      _section('Drafts ready'),
                      for (final row in drafts.cast<Map>())
                        Text(_sentence(row['title'])),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: widget.onViewDrafts == null
                            ? const Text('Review your drafts.')
                            : OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 36),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                ),
                                onPressed: widget.onViewDrafts,
                                child: const Text('Review your drafts below'),
                              ),
                      ),
                    ]),
                ];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: SkillGapTokens.sectionGap,
                  children: [
                    _TodayGap(analysis: data['latest_analysis'] as Map?),
                    if (activities.isNotEmpty)
                      LayoutBuilder(
                        builder: (context, constraints) {
                          if (constraints.maxWidth < 720) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: SkillGapTokens.sectionGap,
                              children: activities,
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: SkillGapTokens.sectionGap,
                            children: [
                              for (final activity in activities)
                                Expanded(child: activity),
                            ],
                          );
                        },
                      ),
                    if ([
                      suggestions,
                      drafts,
                      steps,
                      updates,
                      advice,
                    ].every((rows) => rows.isEmpty))
                      const Text(
                        'Nothing needs your attention today. Go at your own pace.',
                      ),
                    if ((preferences['ignored_skill_gaps'] as List).isNotEmpty)
                      Text(
                        'Acknowledged skill gaps: ${(preferences['ignored_skill_gaps'] as List).map(skillLabel).join(', ')}',
                      ),
                    for (final row in updates.cast<Map>())
                      ListTile(
                        title: const Text('Application update'),
                        trailing: statusChip(row['status']),
                      ),
                    if (advice.isNotEmpty) _section('Advice'),
                    for (final row in advice.cast<Map>())
                      Text(_sentence(row['rejection_advice'])),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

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
    final summary =
        'You show $shown of ${core.length} core skills for ${latest?['role']}.';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: SkillGapTokens.sectionGap,
      children: [
        if (latest == null || skills.isEmpty) ...[
          Text(
            latest == null
                ? 'Analyse a resume to see which skills it shows.'
                : 'Your latest analysis for ${latest['role']} has no skill-by-skill detail. Analyse again to see your gap.',
          ),
          OutlinedButton(
            onPressed: () => context.go('/seeker/analyse'),
            child: const Text('Analyse a resume'),
          ),
        ] else ...[
          Text(
            gain == null
                ? summary
                : '$summary Showing ${top!['name']} is the step worth most: +$gain points.',
            style: Theme.of(context).textTheme.titleMedium,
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
                      found: skill['found'],
                      child: Text(
                        '${skill['name']}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
              ],
            ),
          OutlinedButton(
            onPressed: () => context.push(
              Uri(
                path: '/seeker/analyse',
                queryParameters: {'analysis': latest['id'] as String},
              ).toString(),
            ),
            child: const Text('See the whole gap'),
          ),
        ],
      ],
    );
  }
}
