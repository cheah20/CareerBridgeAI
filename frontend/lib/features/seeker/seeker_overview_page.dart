import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/widgets/page_parts.dart';
import '../admin/job_helper_settings.dart';
import '../auth/session.dart';
import '../shell/server_status.dart';
import 'helper_drafts_card.dart';
import 'today_card.dart';
import 'seeker_api.dart';
import 'seeker_pages.dart';

class SeekerOverviewPage extends ConsumerWidget {
  const SeekerOverviewPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resumes = ref.watch(resumesProvider);
    final missions = ref.watch(missionsProvider);
    final session = ref.watch(sessionProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          kicker: 'Your saved progress',
          title: 'Welcome back',
          subtitle:
              'Discover opportunities and keep track of your career progress.',
          trailing: FilledButton.icon(
            onPressed: () => context.go('/seeker/analyse'),
            icon: const Icon(Icons.upload_file),
            label: const Text('Upload a resume'),
          ),
        ),
        const SizedBox(height: 20),
        const Align(alignment: Alignment.centerLeft, child: ServerStatusChip()),
        const TodayCard(),
        ref
            .watch(latestAnalysesProvider)
            .when(
              loading: () => const LinearProgressIndicator(),
              error: (e, _) => RetryMessage(
                '$e',
                () => ref.invalidate(latestAnalysesProvider),
              ),
              data: (rows) => Text(
                rows.isEmpty
                    ? 'No analysis yet. Upload a resume to get started.'
                    : 'Latest analysis score: ${rows.first['score']}',
              ),
            ),
        ref
            .watch(applicationCountProvider)
            .when(
              loading: () => const LinearProgressIndicator(),
              error: (e, _) => RetryMessage(
                '$e',
                () => ref.invalidate(applicationCountProvider),
              ),
              data: (count) => Text('Applications: $count'),
            ),
        const CardHeader(title: 'Top recommended jobs'),
        ref
            .watch(homeRecommendationsProvider)
            .when(
              loading: () => const LinearProgressIndicator(),
              error: (e, _) => RetryMessage(
                '$e',
                () => ref.invalidate(homeRecommendationsProvider),
              ),
              data: (rows) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (rows.isEmpty)
                    const Text(
                      'No recommendations yet. Review your resume profile or browse jobs.',
                    ),
                  for (final row in rows.take(3))
                    ListTile(
                      title: Text('${row['title']}'),
                      subtitle: Text('${row['location'] ?? ''}'),
                      trailing: TextButton(
                        onPressed: () => context.go('/seeker/jobs'),
                        child: const Text('Browse jobs'),
                      ),
                    ),
                ],
              ),
            ),
        const HelperDraftsCard(),
        if (session.isLoggedIn && !session.isPreview) const JobHelperSettings(),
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
          '/seeker/applications': 'My applications',
          '/seeker/jobs': 'Browse jobs',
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
