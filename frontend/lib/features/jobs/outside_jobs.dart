import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme/glass_tokens.dart';
import 'fiqz_parts.dart';
import 'job_widgets.dart';
import 'jobs_api.dart';

const notScored =
    'External listing: not scored because it comes from another site.';

final openLinkProvider = Provider<Future<void> Function(String)>(
  (ref) =>
      (url) => launchUrl(Uri.parse(url), webOnlyWindowName: '_blank'),
);

bool joobleUrl(Object? value) {
  final url = Uri.tryParse('${value ?? ''}');
  final host = url?.host.toLowerCase() ?? '';
  return url != null &&
      (url.scheme == 'http' || url.scheme == 'https') &&
      (host == 'jooble.org' || host.endsWith('.jooble.org'));
}

bool isOutside(Map job) => job['source'] == 'jooble';

class SourceBadge extends StatelessWidget {
  const SourceBadge(this.job, {super.key});
  final Map job;

  @override
  Widget build(BuildContext context) => isOutside(job)
      ? FiqzPill(
          'From Jooble',
          border: GlassTokens.of(context).cardEdge,
          size: 12,
        )
      : const FiqzPill(
          'CareerBridge company',
          color: Fiqz.green,
          fill: Fiqz.greenBadge,
          size: 12,
        );
}

// CareerBridge only passes the seeker on: no application row, no tracking
class ApplyOnJooble extends ConsumerWidget {
  const ApplyOnJooble(this.job, {super.key, this.size = 13});
  final Map job;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = '${job['url']}';
    final ok = joobleUrl(job['url']);
    return FiqzButton(
      ok ? 'Apply on Jooble' : 'Link unavailable',
      primary: true,
      size: size,
      onPressed: !ok
          ? null
          : () async {
              final open = ref.read(openLinkProvider);
              if (await confirmJobAction(
                context,
                'Apply on Jooble',
                'You will leave CareerBridge to apply on Jooble.',
              )) {
                await open(url);
              }
            },
    );
  }
}

// Jooble blocks some networks, so offer another way to find the same post
class SearchOnGoogle extends ConsumerWidget {
  const SearchOnGoogle(this.job, {super.key});
  final Map job;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final words = [
      job['title'],
      job['company'],
    ].where((value) => value != null && '$value'.isNotEmpty).join(' ');
    final url = Uri.https('www.google.com', '/search', {'q': '$words job'});
    return TextButton(
      onPressed: () => ref.read(openLinkProvider)(url.toString()),
      child: Text(
        'Jooble not opening? Search this job on Google',
        style: fiqzText(13, color: GlassTokens.of(context).textSub),
      ),
    );
  }
}

String postedAge(Object? value) {
  final date = DateTime.tryParse('${value ?? ''}');
  if (date == null) return '';
  final days = DateTime.now().difference(date).inDays;
  return days <= 0
      ? 'Today'
      : days == 1
      ? '1 day ago'
      : '$days days ago';
}

class OutsideJobCard extends StatelessWidget {
  const OutsideJobCard({super.key, required this.job});
  final Map job;

  @override
  Widget build(BuildContext context) {
    void open() => context.push(
      '/seeker/jobs/jooble/${Uri.encodeComponent('${job['id']}')}',
    );
    final age = postedAge(job['posted_at']);
    final t = GlassTokens.of(context);
    return Container(
      decoration: fiqzBox(t, radius: Fiqz.tileRadius),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    InkWell(
                      onTap: open,
                      child: Text(
                        '${job['title']}',
                        style: fiqzText(17, weight: FontWeight.w700),
                      ),
                    ),
                    SourceBadge(job),
                    if (age.isNotEmpty)
                      Text('• $age', style: fiqzText(12, color: t.textSub)),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 6),
                  child: Text(
                    '${job['company'] ?? 'Company not stated'} • ${job['location'] ?? 'Location not stated'}',
                    style: fiqzText(
                      14,
                      color: t.textSub,
                      weight: FontWeight.w500,
                    ),
                  ),
                ),
                if (job['salary'] != null)
                  JobFact(
                    Icons.payments_outlined,
                    '${job['salary']}',
                    bold: true,
                  ),
                if (job['snippet'] != null)
                  Text(
                    '${job['snippet']}',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: fiqzText(13, color: t.textSub),
                  ),
                const SizedBox(height: 8),
                Text(notScored, style: fiqzText(12, color: t.textSub)),
              ],
            ),
          ),
          const SizedBox(width: Fiqz.gutter),
          IntrinsicWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FiqzButton('View Detail', onPressed: open, size: 13),
                const SizedBox(height: 8),
                ApplyOnJooble(job),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class OutsideJobPage extends ConsumerStatefulWidget {
  const OutsideJobPage({super.key, required this.jobId});
  final String jobId;

  @override
  ConsumerState<OutsideJobPage> createState() => _OutsideJobPageState();
}

class _OutsideJobPageState extends ConsumerState<OutsideJobPage> {
  Map? job;
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final path = '/seeker/external-jobs/${Uri.encodeComponent(widget.jobId)}';
      final row = await ref.read(jobsApiProvider).call(path) as Map;
      if (mounted) setState(() => job = row);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Job details are unavailable. Please try again.',
        );
      }
    }
    if (mounted) setState(() => loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final row = job;
    final t = GlassTokens.of(context);
    final back = Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        onPressed: () => context.go('/seeker/jobs'),
        child: const Text('← Back to Job List'),
      ),
    );
    return JobDataView(
      loading: loading,
      error: error,
      retry: load,
      header: row == null ? back : null,
      child: row == null
          ? const SizedBox.shrink()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                back,
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${row['title']}',
                            style: fiqzText(
                              Fiqz.heading,
                              weight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '${row['company'] ?? 'Company not stated'} • ${row['location'] ?? 'Location not stated'}',
                                style: fiqzText(16, color: t.textSub),
                              ),
                              SourceBadge(row),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: Fiqz.gutter),
                    ApplyOnJooble(row, size: 15),
                  ],
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: SearchOnGoogle(row),
                ),
                const SizedBox(height: 24),
                FiqzCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Listing Summary From Jooble',
                        style: fiqzText(Fiqz.section, weight: FontWeight.w700),
                      ),
                      const SizedBox(height: 12),
                      for (final (label, value) in [
                        ('Salary', row['salary']),
                        ('Posted', postedAge(row['posted_at'])),
                        ('Summary', row['snippet']),
                      ])
                        if (value is String && value.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: '$label: ',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  TextSpan(text: value),
                                ],
                              ),
                              style: fiqzText(14),
                            ),
                          ),
                      const SizedBox(height: 6),
                      Text(notScored, style: fiqzText(13, color: t.textSub)),
                      const SizedBox(height: 4),
                      Text(
                        'CareerBridge does not check this listing. You apply on Jooble and the application is not tracked here.',
                        style: fiqzText(13, color: t.textSub),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
