import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/glass.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/skeleton.dart';
import '../../core/widgets/undo.dart';
import '../jobs/job_widgets.dart';
import 'fathiyah_parts.dart';
import 'seeker_api.dart';

class RetryMessage extends StatelessWidget {
  const RetryMessage(this.message, this.retry, {super.key});
  final String message;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(message),
      TextButton(onPressed: retry, child: const Text('Try again')),
    ],
  );
}

class SuggestionsCard extends StatelessWidget {
  const SuggestionsCard({
    super.key,
    required this.suggestions,
    required this.skills,
    required this.catalogue,
    required this.busy,
    required this.onAdd,
    required this.onRetry,
  });

  final AsyncValue<List<String>> suggestions;
  final List<String> skills;
  final SkillCatalogue? catalogue;
  final bool busy;
  final ValueChanged<List<String>> onAdd;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => GlassCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const CardHeader(title: 'Suggested from your resume'),
        suggestions.when(
          loading: () => const LinearProgressIndicator(),
          error: (e, _) => RetryMessage('$e', onRetry),
          data: (raw) {
            final seen = {
              for (final skill in skills)
                (catalogue?.canonical(skill) ?? skill).toLowerCase(),
            };
            final list = <String>[];
            for (final item in raw) {
              final value = (catalogue?.canonical(item) ?? item).trim();
              if (value.isEmpty || !seen.add(value.toLowerCase())) continue;
              list.add(value);
            }
            if (list.isEmpty) {
              return const FathiyahMuted(
                'No new skills suggested from your latest resume.',
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final skill in list)
                      ActionChip(
                        label: Text(skill),
                        onPressed: busy ? null : () => onAdd([skill]),
                      ),
                  ],
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.add, size: 18),
                    onPressed: busy ? null : () => onAdd(list),
                    label: const Text('Add all'),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    ),
  );
}

class SavedResumesCard extends StatelessWidget {
  const SavedResumesCard({
    super.key,
    required this.resumes,
    required this.hidden,
    required this.busy,
    required this.onDelete,
    required this.onRetry,
    required this.onUpload,
  });

  final AsyncValue<List<dynamic>> resumes;
  final Set<Object?> hidden;
  final bool busy;
  final void Function(Map row) onDelete;
  final VoidCallback onRetry;
  final VoidCallback onUpload;

  @override
  Widget build(BuildContext context) => resumes.when(
    loading: () => GlassCard(
      child: Column(
        children: [
          const CardHeader(title: 'Saved resumes'),
          Skeleton(
            Column(
              children: [
                for (final name in [.6, .45])
                  ListTile(
                    title: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: name,
                      child: const Bone(height: 14),
                    ),
                    subtitle: const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: .3,
                        child: Bone(height: 11),
                      ),
                    ),
                    trailing: const Bone(width: 24, height: 24, radius: 6),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
    error: (e, _) => RetryMessage('$e', onRetry),
    data: (rows) => GlassCard(
      child: Column(
        children: [
          const CardHeader(title: 'Saved resumes'),
          if (rows.isNotEmpty)
            const FathiyahMuted(
              'Deleting a resume also removes its saved analyses. Coach sessions and saved plans stay.',
            ),
          if (rows.every((row) => hidden.contains(row['id'])))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                children: [
                  const Text(
                    'No saved resumes yet.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 4),
                  const FathiyahMuted('Upload a resume to start your profile.'),
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: onUpload,
                    child: const Text('Upload resume'),
                  ),
                ],
              ),
            ),
          for (final row in rows)
            UndoRow(
              gone: hidden.contains(row['id']),
              child: Material(
                type: MaterialType.transparency,
                child: ListTile(
                  title: Text(
                    row['file_name'] as String,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    [
                      if (row['created_at'] != null)
                        'Uploaded ${displayDate(row['created_at']).split(',').first}',
                      if (row['file_removed'] == true)
                        'Photo removed after analysis',
                    ].join(' · '),
                  ),
                  trailing: IconButton(
                    tooltip: 'Delete resume',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: busy ? null : () => onDelete(row),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
