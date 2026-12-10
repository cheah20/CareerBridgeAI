import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/widgets/list_parts.dart';
import 'fiqz_parts.dart';
import 'jobs_api.dart';

final openLinkProvider = Provider<Future<void> Function(String)>(
  (ref) =>
      (url) => launchUrl(Uri.parse(url), webOnlyWindowName: '_blank'),
);

// listings from other sites: recommend only, the seeker applies on the source page
class OutsideJobs extends ConsumerStatefulWidget {
  const OutsideJobs({super.key});

  @override
  ConsumerState<OutsideJobs> createState() => _OutsideJobsState();
}

class _OutsideJobsState extends ConsumerState<OutsideJobs> {
  List<dynamic>? jobs;
  bool busy = true;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final rows =
          await ref.read(jobsApiProvider).call('/seeker/external-jobs?limit=50')
              as List;
      if (mounted) setState(() => jobs = rows);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Outside jobs are unavailable. Please try again.',
        );
      }
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => FiqzCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'More Jobs From Other Sites',
          style: fiqzText(Fiqz.section, weight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          'These listings come from Jooble and are not checked by CareerBridge. '
          'Apply on the original page. The estimated match compares their skills with your latest resume analysis.',
          style: fiqzText(13, color: Fiqz.muted),
        ),
        const SizedBox(height: 14),
        if (busy) const LinearProgressIndicator(),
        if (error != null) ...[
          Text(error!),
          TextButton(
            onPressed: busy ? null : load,
            child: const Text('Try again'),
          ),
        ],
        if (jobs case final rows? when rows.isEmpty)
          Text(
            'No outside jobs right now. Check again tomorrow.',
            style: fiqzText(14, color: Fiqz.muted),
          ),
        for (final (index, job) in (jobs ?? []).indexed) ...[
          if (index > 0) const SizedBox(height: Gaps.card),
          _OutsideCard(job: job as Map),
        ],
      ],
    ),
  );
}

class _OutsideCard extends ConsumerWidget {
  const _OutsideCard({required this.job});
  final Map job;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final match = job['estimated_match'];
    return Container(
      decoration: fiqzBox(radius: Fiqz.tileRadius),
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
                    Text(
                      '${job['title']}',
                      style: fiqzText(17, weight: FontWeight.w700),
                    ),
                    const FiqzPill('From Jooble', border: Fiqz.line, size: 12),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 6),
                  child: Text(
                    '${job['company'] ?? 'Company not stated'} • ${job['location'] ?? 'Location not stated'}',
                    style: fiqzText(
                      14,
                      color: Fiqz.muted,
                      weight: FontWeight.w500,
                    ),
                  ),
                ),
                if (job['snippet'] != null)
                  Text(
                    '${job['snippet']}',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: fiqzText(13, color: Fiqz.muted),
                  ),
              ],
            ),
          ),
          const SizedBox(width: Fiqz.gutter),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                match == null
                    ? 'Estimated match unavailable'
                    : 'Estimated match $match%',
                style: fiqzText(13, weight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              FiqzButton(
                'Open on Jooble',
                onPressed: () => ref.read(openLinkProvider)('${job['url']}'),
                primary: true,
                size: 13,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
