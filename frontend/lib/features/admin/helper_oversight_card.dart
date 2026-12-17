import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/glass_tokens.dart';
import '../../core/layout/bento.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/list_parts.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/skeleton.dart';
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
  Widget build(BuildContext context, WidgetRef ref) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const CardHeader(title: 'Preparation overview'),
      ref
          .watch(helperOversightProvider)
          .when(
            loading: () => const Skeleton(ListBones()),
            error: (e, _) => RetryMessage(
              '$e',
              () => ref.invalidate(helperOversightProvider),
            ),
            data: (data) {
              final t = GlassTokens.of(context);
              final queued = data['queued'] as Map;
              final usage = data['usage'] as Map;
              final most = queued.values.whereType<num>().fold<num>(
                1,
                (max, n) => n > max ? n : max,
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Gaps.card,
                children: [
                  BentoRow(
                    flex: const [4, 3],
                    children: [
                      StatStrip(
                        items: [
                          StatItem('Failed', '${data['failed']}', 'Last day'),
                          StatItem('Drafts', '${data['drafts']}', 'Last day'),
                          StatItem(
                            'Summaries',
                            '${data['digests']}',
                            'Last day',
                          ),
                          if (data['unknown_digest_mail'] != null)
                            StatItem(
                              'Unknown mail',
                              '${data['unknown_digest_mail']}',
                              'Summary emails, over an hour',
                            ),
                        ],
                      ),
                      if (usage['available'] == true)
                        StatStrip(
                          items: [
                            StatItem(
                              'Requests',
                              '${usage['requests']}',
                              'This month',
                            ),
                            StatItem(
                              'Input tokens',
                              '${usage['prompt_tokens']}',
                              'This month',
                            ),
                            StatItem(
                              'Output tokens',
                              '${usage['completion_tokens']}',
                              'This month',
                            ),
                          ],
                        )
                      else
                        const GlassCard(
                          child: Text('Usage counts are unavailable.'),
                        ),
                    ],
                  ),
                  GlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const CardHeader(title: 'Waiting to prepare'),
                        if (queued.isEmpty)
                          const Padding(
                            padding: EdgeInsets.only(bottom: 14),
                            child: Text('No preparation is waiting.'),
                          ),
                        for (final item in queued.entries)
                          LevelBar(
                            label: fieldLabel('${item.key}'),
                            value: item.value is num ? item.value / most : 0,
                            color: t.accent,
                            caption: '${item.value} waiting',
                          ),
                        Text(
                          'Late preparation is checked after 45 minutes. Checks need an active standing rule before acting.',
                          style: TextStyle(fontSize: 12, color: t.textSub),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
    ],
  );
}
