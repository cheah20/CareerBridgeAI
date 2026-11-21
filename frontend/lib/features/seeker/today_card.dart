import 'package:flutter/material.dart';

import '../jobs/job_widgets.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/page_parts.dart';
import 'seeker_api.dart';
import 'seeker_pages.dart';

final todayProvider = FutureProvider.autoDispose<Map<String, dynamic>>(
  (ref) async =>
      await ref.watch(seekerApiProvider).request('/today')
          as Map<String, dynamic>,
  retry: (_, _) => null,
);

class TodayCard extends ConsumerStatefulWidget {
  const TodayCard({super.key});

  @override
  ConsumerState<TodayCard> createState() => _TodayCardState();
}

class _TodayCardState extends ConsumerState<TodayCard> {
  bool _busy = false;

  Future<void> _preference(Map row, Map preferences) async {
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
                      DropdownMenuItem(value: value, child: Text(value)),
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
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHeader(title: 'Today'),
          ref
              .watch(todayProvider)
              .when(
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
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('${data['marker']}'),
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
                      for (final row in suggestions.cast<Map>())
                        ListTile(
                          title: Text('${row['title']}'),
                          subtitle: Text(
                            'Shared skills: ${(row['reason']['shared_skills'] as List).join(', ')}. '
                            'Missing skills: ${(row['reason']['missing_skills'] as List).join(', ')}. '
                            'Coverage: ${row['reason']['coverage']}%.',
                          ),
                          trailing: TextButton(
                            onPressed: _busy
                                ? null
                                : () => _preference(row, preferences),
                            child: const Text('Not for me'),
                          ),
                        ),
                      if ((preferences['ignored_skill_gaps'] as List)
                          .isNotEmpty)
                        Text(
                          'Acknowledged skill gaps: ${(preferences['ignored_skill_gaps'] as List).join(', ')}',
                        ),
                      for (final row in drafts.cast<Map>())
                        Text(
                          'Draft ready: ${row['title']}. Review it in your drafts below.',
                        ),
                      for (final row in steps.cast<Map>())
                        Text(
                          'Step due: ${row['task']}. Take it at your own pace.',
                        ),
                      for (final row in updates.cast<Map>())
                        ListTile(
                          title: const Text('Application update'),
                          trailing: statusChip(row['status']),
                        ),
                      for (final row in advice.cast<Map>())
                        Text('${row['rejection_advice']}'),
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
