import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/widgets/list_parts.dart';
import 'fiqz_parts.dart';
import 'jobs_api.dart';
import 'job_widgets.dart';
import 'outside_jobs.dart';

const _filters = {
  'location': (
    'Location',
    {
      '': 'All Locations',
      'Kuala Lumpur': 'Kuala Lumpur',
      'Selangor': 'Selangor',
      'Johor Bahru': 'Johor Bahru',
      'Penang': 'Penang',
    },
  ),
  'min_salary': (
    'Min Salary (MYR)',
    {
      '': 'Any Salary',
      '2500': 'RM 2,500+',
      '3500': 'RM 3,500+',
      '4500': 'RM 4,500+',
      '6000': 'RM 6,000+',
    },
  ),
  'work_type': (
    'Work Type',
    {
      '': 'All Work Types',
      'full_time': 'Full-time',
      'contract': 'Contract',
      'internship': 'Internship',
      'part_time': 'Part-time',
      'temporary': 'Temporary',
    },
  ),
  'experience_level': (
    'Experience Level',
    {
      '': 'All Levels',
      'entry': 'Fresh Graduate',
      'junior': 'Junior (1–2 yrs)',
      'mid': 'Mid-Level (3–5 yrs)',
      'senior': 'Senior',
      'lead': 'Lead',
    },
  ),
  'industry': (
    'Industry',
    {
      '': 'All Industries',
      'Information Technology': 'Information Technology',
      'FinTech': 'FinTech & Banking',
      'E-Commerce': 'E-Commerce & Retail',
      'Telecommunications': 'Telecommunications',
    },
  ),
};

class JobBrowsePage extends ConsumerStatefulWidget {
  const JobBrowsePage({super.key, this.public = false});
  final bool public;

  @override
  ConsumerState<JobBrowsePage> createState() => _JobBrowseState();
}

class _JobBrowseState extends ConsumerState<JobBrowsePage> {
  final filters = <String, String>{};
  final locations = <String>{};
  final industries = <String>{};
  List<dynamic> jobs = [];
  bool busy = true;
  bool outside = false;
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
      final rows = await ref
          .read(jobsApiProvider)
          .all(
            Uri(
              path: widget.public ? '/jobs' : '/seeker/jobs/recommended',
              queryParameters: filters,
            ).toString(),
          );
      if (!mounted) return;
      setState(() {
        jobs = rows;
        for (final row in rows) {
          if (row['location'] case final String value when value.isNotEmpty) {
            locations.add(value);
          }
          if (row['industry'] case final String value when value.isNotEmpty) {
            industries.add(value);
          }
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Jobs are unavailable. Please try again.');
      }
    }
    if (mounted) setState(() => busy = false);
  }

  void reset() {
    filters.clear();
    load();
  }

  Widget filter(String key) {
    final (label, options) = _filters[key]!;
    return FiqzSelect(
      label: label,
      value: filters[key],
      options: {
        ...options,
        if (key == 'location')
          for (final location in locations)
            if (!options.containsKey(location)) location: location,
        if (key == 'industry')
          for (final industry in industries)
            if (!options.containsKey(industry)) industry: industry,
      },
      onChanged: (value) => setState(() {
        if (value == null || value.isEmpty) {
          filters.remove(key);
        } else {
          filters[key] = value;
        }
      }),
    );
  }

  @override
  Widget build(BuildContext context) => JobDataView(
    loading: busy,
    error: error,
    retry: load,
    header: Padding(
      padding: const EdgeInsets.only(bottom: 44),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.public ? 'Open Jobs' : 'Recommended Open Jobs',
                  style: fiqzText(Fiqz.heading, weight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  widget.public ? 'Showing open vacancies.' : 'Showing open vacancies matched to your profile, sorted by skill coverage (highest first).',
                  style: fiqzText(Fiqz.body, color: Fiqz.muted),
                ),
              ],
            ),
          ),
          if (!widget.public) ...[
            const SizedBox(width: Fiqz.gutter),
            const FiqzPill(
              'Skill Fit Active',
              color: Fiqz.green,
              fill: Fiqz.greenBadge,
            ),
          ],
        ],
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FiqzCard(
          color: Fiqz.soft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Filter Open Jobs',
                style: fiqzText(16, weight: FontWeight.w700),
              ),
              const SizedBox(height: Fiqz.inputGap),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = ((constraints.maxWidth + 12) ~/ 187).clamp(
                    1,
                    5,
                  );
                  final width =
                      (constraints.maxWidth - (columns - 1) * Fiqz.inputGap) /
                      columns;
                  return Wrap(
                    spacing: Fiqz.inputGap,
                    runSpacing: Fiqz.inputGap,
                    children: [
                      for (final key in _filters.keys)
                        SizedBox(width: width, child: filter(key)),
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  FiqzButton('Apply Filters', onPressed: load, primary: true),
                  const SizedBox(width: 10),
                  FiqzButton('Reset All', onPressed: reset),
                  if (!widget.public && !outside) ...[
                    const SizedBox(width: 10),
                    // loaded on request so the verified list stays the default view
                    FiqzButton(
                      'Show Jobs From Other Sites',
                      onPressed: () => setState(() => outside = true),
                    ),
                  ],
                  const Spacer(),
                  if (!busy && error == null)
                    Text(
                      'Showing ${jobs.length} open job${jobs.length == 1 ? '' : 's'}',
                      style: fiqzText(
                        13,
                        color: Fiqz.muted,
                        weight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: Fiqz.gutter),
        FiqzCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Open Vacancies',
                    style: fiqzText(Fiqz.section, weight: FontWeight.w700),
                  ),
                  if (!widget.public)
                    Text.rich(
                      TextSpan(
                        text: 'Sorted by: ',
                        children: [
                          TextSpan(
                            text: 'Skill Coverage (Highest First)',
                            style: fiqzText(13, weight: FontWeight.w700),
                          ),
                        ],
                      ),
                      style: fiqzText(13, color: Fiqz.muted),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              if (!busy && error == null && jobs.isEmpty)
                Container(
                  padding: const EdgeInsets.all(28),
                  decoration: fiqzBox(),
                  child: Column(
                    children: [
                      Text(
                        'No open jobs match these filters',
                        style: fiqzText(16, weight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      FiqzButton('Reset All', onPressed: reset),
                    ],
                  ),
                ),
              for (final (index, job) in jobs.indexed) ...[
                if (index > 0) const SizedBox(height: Gaps.card),
                _JobCard(job: job as Map, public: widget.public),
              ],
            ],
          ),
        ),
        if (outside) ...[
          const SizedBox(height: Fiqz.gutter),
          const OutsideJobs(),
        ],
      ],
    ),
  );
}

class _JobCard extends StatelessWidget {
  const _JobCard({required this.job, required this.public});
  final Map job;
  final bool public;

  @override
  Widget build(BuildContext context) {
    void open() =>
        context.push('${public ? '/jobs' : '/seeker/jobs'}/${job['id']}');
    final fit = JobFit(job);
    final date = DateTime.tryParse('${job['published_at']}');
    final days = date == null ? null : DateTime.now().difference(date).inDays;
    final age = days == null
        ? null
        : days <= 0
        ? 'Today'
        : days == 1
        ? '1 day ago'
        : '$days days ago';
    final details = FiqzButton(
      'View Detail',
      onPressed: open,
      primary: true,
      size: 13,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
    );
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
                    InkWell(
                      onTap: open,
                      child: Text(
                        '${job['title']}',
                        style: fiqzText(17, weight: FontWeight.w700),
                      ),
                    ),
                    if (age != null)
                      Text('• $age', style: fiqzText(12, color: Fiqz.muted)),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 8),
                  child: Text(
                    '${job['company_name'] ?? 'Company unavailable'} • ${job['location'] ?? 'Location not stated'} (${jobValue(job['work_mode'])})',
                    style: fiqzText(
                      14,
                      color: Fiqz.muted,
                      weight: FontWeight.w500,
                    ),
                  ),
                ),
                Wrap(
                  spacing: 14,
                  children: [
                    Text(
                      '💰 ${jobSalary(job)}',
                      style: fiqzText(
                        13,
                        color: Fiqz.muted,
                        weight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '💼 ${jobValue(job['work_type'])}',
                      style: fiqzText(13, color: Fiqz.muted),
                    ),
                    Text(
                      '🎓 ${jobValue(job['experience_level'])}',
                      style: fiqzText(13, color: Fiqz.muted),
                    ),
                    if (job['industry'] != null)
                      Text(
                        '🏢 ${job['industry']}',
                        style: fiqzText(13, color: Fiqz.muted),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final skill in job['required_skills'] as List? ?? [])
                      FiqzPill(
                        '$skill',
                        border: Fiqz.line,
                        size: 12,
                        weight: FontWeight.w500,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: Fiqz.gutter),
          if (public)
            details
          else
            IntrinsicWidth(
              child: Container(
                constraints: const BoxConstraints(minWidth: 115),
                decoration: fiqzBox(color: Fiqz.fitCard),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      fit.percentage,
                      textAlign: TextAlign.center,
                      style: fiqzText(
                        24,
                        color: fit.color,
                        weight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      fit.count,
                      textAlign: TextAlign.center,
                      style: fiqzText(11, color: Fiqz.muted),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4, bottom: 8),
                      child: Center(child: fit.badge(size: 11)),
                    ),
                    details,
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
