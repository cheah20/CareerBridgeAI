import 'package:flutter/material.dart';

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

  Widget _section(String title) => Padding(
    padding: const EdgeInsets.only(top: 24),
    child: Text(
      title,
      style: Theme.of(context).textTheme.titleLarge
          ?.copyWith(fontSize: 18, fontWeight: FontWeight.w600),
    ),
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
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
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
                    if (suggestions.isNotEmpty) _section('Suggested jobs'),
                    for (final row in suggestions.cast<Map>())
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text('${row['title']}')),
                              OutlinedButton(
                                onPressed: _busy
                                    ? null
                                    : () => _preference(
                                        row,
                                        preferences,
                                        skillLabel,
                                      ),
                                child: const Text('Not for me'),
                              ),
                            ],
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
                                    in row['reason']['missing_skills'] as List)
                                  Chip(label: Text(skillLabel(skill))),
                              ],
                            ),
                          ],
                          Text(
                            'Skill coverage ${(row['reason']['coverage'] as num).toString().replaceFirst(RegExp(r'\.0$'), '')}%',
                          ),
                        ],
                      ),
                    if ((preferences['ignored_skill_gaps'] as List).isNotEmpty)
                      Text(
                        'Acknowledged skill gaps: ${(preferences['ignored_skill_gaps'] as List).map(skillLabel).join(', ')}',
                      ),
                    if (drafts.isNotEmpty) _section('Drafts ready'),
                    for (final row in drafts.cast<Map>())
                      Text(_sentence(row['title'])),
                    if (drafts.isNotEmpty)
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
                    if (steps.isNotEmpty) _section('Steps due'),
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
                    for (final row in updates.cast<Map>())
                      ListTile(
                        title: const Text('Application update'),
                        trailing: statusChip(row['status']),
                      ),
                    if (advice.isNotEmpty) _section('Advice'),
                    for (final row in advice.cast<Map>())
                      Text(_sentence(row['rejection_advice'])),
                    const Text('You decide what to do next.'),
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
