import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/widgets/page_parts.dart';
import '../shell/server_status.dart';
import 'seeker_api.dart';
import 'seeker_pages.dart';

class SeekerOverviewPage extends ConsumerWidget {
  const SeekerOverviewPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resumes = ref.watch(resumesProvider);
    final missions = ref.watch(missionsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeader(
          kicker: 'Your saved progress',
          title: 'Your career this week',
          trailing: ServerStatusChip(),
        ),
        const SizedBox(height: 20),
        resumes.when(
          loading: () => const LinearProgressIndicator(),
          error: (e, _) =>
              RetryMessage('$e', () => ref.invalidate(resumesProvider)),
          data: (rows) => Text('Saved resumes: ${rows.length}'),
        ),
        missions.when(
          loading: () => const LinearProgressIndicator(),
          error: (e, _) =>
              RetryMessage('$e', () => ref.invalidate(missionsProvider)),
          data: (rows) {
            final steps = [for (final m in rows) ...m['steps'] as List];
            final skills = [
              for (final m in rows) ...m['practice']['skills'] as List,
            ];
            return StatStrip(
              items: [
                StatItem(
                  'Active plans',
                  '${rows.where((m) => m['status'] == 'active').length}',
                  'Confirmed by you',
                ),
                StatItem(
                  'Steps done',
                  '${steps.where((s) => s['status'] == 'done').length}',
                  '${steps.length} total steps',
                ),
                StatItem(
                  'Skills practised',
                  '${skills.where((s) => s['practised_at'] != null).length}',
                  '${skills.length} prepared skills',
                ),
              ],
            );
          },
        ),
        for (final link in {
          '/seeker/resume': 'Resume profile',
          '/seeker/roadmap': 'Learning roadmap',
          '/seeker/interview': 'Interview prep',
        }.entries)
          TextButton(
            onPressed: () => context.go(link.key),
            child: Text(link.value),
          ),
      ],
    );
  }
}
