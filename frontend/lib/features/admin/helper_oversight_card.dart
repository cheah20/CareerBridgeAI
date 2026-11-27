import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/page_parts.dart';
import '../../core/widgets/glass.dart';
import '../seeker/seeker_api.dart';
import '../jobs/job_widgets.dart';
import '../seeker/seeker_pages.dart';

final helperOversightProvider =
    FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
      final data =
          await ref
                  .watch(seekerApiProvider)
                  .requestAt('/admin/helper-oversight', absolute: true)
              as Map<String, dynamic>;
      return data;
    }, retry: (_, _) => null);

class HelperOversightCard extends ConsumerWidget {
  const HelperOversightCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => GlassCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const CardHeader(title: 'Preparation overview'),
        ref
            .watch(helperOversightProvider)
            .when(
              loading: () => const LinearProgressIndicator(),
              error: (e, _) => RetryMessage(
                '$e',
                () => ref.invalidate(helperOversightProvider),
              ),
              data: (data) {
                final queued = data['queued'] as Map;
                final usage = data['usage'] as Map;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (queued.isEmpty)
                      const Text('No preparation is waiting.'),
                    for (final item in queued.entries)
                      Text(
                        '${fieldLabel('${item.key}')}: ${item.value} waiting',
                      ),
                    Text('Failed in the last day: ${data['failed']}'),
                    Text('Drafts prepared in the last day: ${data['drafts']}'),
                    Text(
                      'Summaries prepared in the last day: ${data['digests']}',
                    ),
                    Text(
                      'Summary emails with an unknown outcome for over an hour: ${data['unknown_digest_mail'] ?? 0}',
                    ),
                    if (usage['available'] != true)
                      const Text('Usage counts are unavailable.')
                    else ...[
                      Text('Requests this month: ${usage['requests']}'),
                      Text('Input tokens: ${usage['prompt_tokens']}'),
                      Text('Output tokens: ${usage['completion_tokens']}'),
                    ],
                    const Text(
                      'Late preparation is checked after 45 minutes. Checks need an active standing rule before acting.',
                    ),
                  ],
                );
              },
            ),
      ],
    ),
  );
}
