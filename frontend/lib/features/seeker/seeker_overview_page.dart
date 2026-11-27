import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/app_theme.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/list_parts.dart';
import '../admin/job_helper_settings.dart';
import '../auth/session.dart';
import 'helper_drafts_card.dart';
import 'today_card.dart';
import 'seeker_api.dart';
import 'seeker_pages.dart';

class SeekerOverviewPage extends ConsumerStatefulWidget {
  const SeekerOverviewPage({super.key});

  @override
  ConsumerState<SeekerOverviewPage> createState() => _SeekerOverviewState();
}

class _SeekerOverviewState extends ConsumerState<SeekerOverviewPage> {
  final _drafts = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final resumes = ref.watch(resumesProvider);
    final missions = ref.watch(missionsProvider);
    final session = ref.watch(sessionProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Welcome back',
          subtitle:
              'Discover opportunities and keep track of your career progress.',
          trailing: FilledButton.icon(
            onPressed: () => context.go('/seeker/analyse'),
            icon: const Icon(Icons.upload_file),
            label: const Text('Upload a resume'),
          ),
        ),
        OwnerPageTheme(
          child: TodayCard(
            onViewDrafts: () {
              final target = _drafts.currentContext;
              if (target != null) Scrollable.ensureVisible(target);
            },
          ),
        ),
        const SizedBox(height: Gaps.card),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ref
                  .watch(latestAnalysesProvider)
                  .when(
                    loading: () => const LinearProgressIndicator(),
                    error: (e, _) => RetryMessage(
                      '$e',
                      () => ref.invalidate(latestAnalysesProvider),
                    ),
                    data: (rows) {
                      final analysis = rows.whereType<Map>().where((row) {
                        final score = row['score'];
                        return score is num &&
                            (score > 0 || row['score_recorded'] == true);
                      }).firstOrNull;
                      return StatStrip(
                        items: [
                          StatItem(
                            'Latest analysis',
                            analysis == null
                                ? 'Not analysed yet'
                                : '${analysis['score']}',
                            'Your most recent resume analysis',
                          ),
                        ],
                      );
                    },
                  ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: ref
                  .watch(applicationCountProvider)
                  .when(
                    loading: () => const LinearProgressIndicator(),
                    error: (e, _) => RetryMessage(
                      '$e',
                      () => ref.invalidate(applicationCountProvider),
                    ),
                    data: (count) => StatStrip(
                      items: [
                        StatItem('Applications', '$count', 'Submitted by you'),
                      ],
                    ),
                  ),
            ),
          ],
        ),
        const SizedBox(height: Gaps.card),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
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
                        for (final (index, row) in rows.take(3).indexed) ...[
                          if (index > 0) const Divider(height: Gaps.card),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text('${row['title']}'),
                            subtitle: Text(
                              [row['company_name'], row['location']]
                                  .where(
                                    (value) => value != null && value != '',
                                  )
                                  .join(' · '),
                            ),
                            trailing: OutlinedButton(
                              onPressed: () => context.go(
                                '/seeker/jobs/${Uri.encodeComponent('${row['id']}')}',
                              ),
                              child: const Text('View job'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
            ],
          ),
        ),
        const SizedBox(height: Gaps.card),
        HelperDraftsCard(key: _drafts),
        if (session.isLoggedIn && !session.isPreview) ...[
          const SizedBox(height: Gaps.card),
          const JobHelperSettings(),
        ],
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
