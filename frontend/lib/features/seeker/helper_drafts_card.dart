import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/glass_tokens.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/list_parts.dart';
import '../../core/widgets/record_widgets.dart';
import 'seeker_api.dart';
import 'seeker_pages.dart';

// Drafts the job helper prepared; nothing here is ever sent for the seeker.
class HelperDraftsCard extends ConsumerWidget {
  const HelperDraftsCard({super.key});

  Future<void> _dismiss(WidgetRef ref, BuildContext context, Map row) async {
    try {
      await ref
          .read(seekerApiProvider)
          .request('/drafts/${row['id']}/dismiss', method: 'POST');
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    }
    ref.invalidate(helperDraftsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(helperDraftsProvider)
        .when(
          loading: () => const LinearProgressIndicator(),
          error: (e, _) =>
              RetryMessage('$e', () => ref.invalidate(helperDraftsProvider)),
          data: (rows) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardHeader(title: 'Drafts ready for you'),
              if (rows.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Turn on "Prepare application drafts" in Settings and drafts for your best job matches appear here.',
                    ),
                  ),
                ),
              for (final (index, row) in rows.cast<Map>().indexed) ...[
                if (index > 0) const SizedBox(height: Gaps.card),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${row['job_title']}',
                          style: Theme.of(context).textTheme.sectionHeading,
                        ),
                        Text('${row['marker']}'),
                        if (row['state'] == 'stale')
                          const Text(
                            'Your profile or the job changed after this draft was written. Check it before you use it.',
                          ),
                        const SizedBox(height: 8),
                        SelectableText('${row['draft']}'),
                        const SizedBox(height: 8),
                        const Text('Where each skill came from'),
                        for (final claim in (row['claims'] as List).cast<Map>())
                          Text(
                            '${claim['skill']}: ${claim['evidence'] == 'work' ? 'used at work' : 'listed'} in ${claim['source'] ?? 'your resume analysis'}',
                          ),
                        if ((row['missing_skills'] as List).isNotEmpty)
                          Text(
                            'These skills are not claimed as experience: ${(row['missing_skills'] as List).join(', ')}',
                          ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            AvailableAction(
                              label: 'Dismiss',
                              destructive: true,
                              onPressed: () => _dismiss(ref, context, row),
                            ),
                            FilledButton(
                              onPressed: () => Clipboard.setData(
                                ClipboardData(text: '${row['draft']}'),
                              ),
                              child: const Text('Copy draft'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: Gaps.card),
              const Text(
                'Drafts are private. Nothing is sent or applied for you; you decide what to use.',
              ),
            ],
          ),
        );
  }
}
