import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/glass_tokens.dart';
import '../../core/layout/breakpoints.dart';
import '../../core/widgets/list_parts.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/skeleton.dart';
import '../../core/widgets/no_results.dart';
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
      'Engineering': 'Engineering & Technical',
      'Hospitality & Food': 'Hospitality & Food',
      'Logistics': 'Logistics & Aviation',
      'Healthcare': 'Healthcare',
      'Marketing & Advertising': 'Marketing & Creative',
      'E-Commerce': 'E-Commerce & Retail',
      'Telecommunications': 'Telecommunications',
    },
  ),
  'source': (
    'Source',
    {'': 'All Sources', 'careerbridge': 'CareerBridge', 'jooble': 'Jooble'},
  ),
};
// Jooble rows lack type, level, industry and salary, so these filters hide them.
const _ourOnly = {'work_type', 'experience_level', 'industry', 'min_salary'};
const _outsidePage = 50;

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
  final keyword = TextEditingController();
  final search = FocusNode();
  List<dynamic> jobs = [];
  List<dynamic> outside = [];
  bool more = false;
  bool busy = true;
  bool filtersOpen = false;
  bool loadedOnce = false;
  String? error;
  String? outsideNote;

  @override
  void dispose() {
    keyword.dispose();
    search.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  // The full list is loaded, so the keyword is checked here.
  bool matches(Map job, String term) =>
      term.isEmpty ||
      [
        job['title'],
        job['company_name'],
        ...job['required_skills'] as List? ?? [],
      ].any((value) => '$value'.toLowerCase().contains(term));

  Future<void> loadOutside({bool next = false}) async {
    final source = filters['source'];
    final hidden = _ourOnly.any(filters.containsKey);
    if (widget.public || source == 'careerbridge' || hidden) {
      outside = [];
      more = false;
      if (!widget.public && source != 'careerbridge') {
        outsideNote = 'Jooble listings are hidden while Industry, Work Type, Experience Level or Min Salary is set, because Jooble does not give those details.';
      }
      return;
    }
    final term = keyword.text.replaceAll(RegExp(r'[^\w\s-]'), ' ').trim();
    try {
      final page =
          await ref
                  .read(jobsApiProvider)
                  .call(
                    Uri(
                      path: '/seeker/external-jobs',
                      queryParameters: {
                        'limit': '$_outsidePage',
                        'offset': '${next ? outside.length : 0}',
                        if (term.isNotEmpty)
                          'search': term.substring(
                            0,
                            term.length.clamp(0, 100),
                          ),
                        'location': ?filters['location'],
                      },
                    ).toString(),
                  )
              as List;
      outside = [if (next) ...outside, ...page];
      more = page.length == _outsidePage;
    } catch (_) {
      if (!next) outside = [];
      more = false;
      outsideNote = 'Jooble listings are unavailable right now.';
    }
  }

  Future<void> loadMore() async {
    setState(() => busy = true);
    await loadOutside(next: true);
    if (mounted) setState(() => busy = false);
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
      outsideNote = null;
    });
    try {
      final term = keyword.text.trim().toLowerCase();
      final rows = filters['source'] == 'jooble'
          ? <dynamic>[]
          : await ref
                .read(jobsApiProvider)
                .all(
                  Uri(
                    path: widget.public ? '/jobs' : '/seeker/jobs/recommended',
                    queryParameters: {
                      for (final entry in filters.entries)
                        if (entry.key != 'source') entry.key: entry.value,
                    },
                  ).toString(),
                );
      await loadOutside();
      if (!mounted) return;
      setState(() {
        jobs = [
          for (final row in rows)
            if (matches(row as Map, term)) row,
        ];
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
    if (mounted) {
      setState(() => busy = false);
      loadedOnce = true;
    }
  }

  Future<void> reset() {
    filters.clear();
    keyword.clear();
    return load();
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

  int get total => jobs.length + outside.length;

  List<(String, Future<void> Function())> get chips => [
    if (keyword.text.trim().isNotEmpty)
      (
        '“${keyword.text.trim()}”',
        () {
          keyword.clear();
          return load();
        },
      ),
    for (final entry in filters.entries)
      (
        _filters[entry.key]!.$2[entry.value] ?? entry.value,
        () {
          filters.remove(entry.key);
          return load();
        },
      ),
  ];

  bool get compact => ScreenSize.of(context).isCompact;
  GlassTokens get t => GlassTokens.of(context);

  Widget pageTitle() => Text(
    widget.public ? 'Open Jobs' : 'Recommended Open Jobs',
    style: fiqzText(Fiqz.heading, weight: FontWeight.w700),
  );

  Widget pageSubtitle() => Text(
    widget.public
        ? 'Showing open vacancies.'
        : 'Showing CareerBridge vacancies matched to your profile, sorted by skill coverage (highest first). Jooble listings follow, newest first, and are not scored.',
    style: fiqzText(Fiqz.body, color: t.textSub),
  );

  Widget sortedLabel() => Text.rich(
    TextSpan(
      text: 'Sorted by: ',
      children: [
        TextSpan(
          text: 'Skill Coverage (Highest First)',
          style: fiqzText(13, weight: FontWeight.w700),
        ),
      ],
    ),
    style: fiqzText(13, color: t.textSub),
  );

  Widget showingCount() => Text(
    'Showing $total open job${total == 1 ? '' : 's'}',
    style: fiqzText(13, color: t.textSub, weight: FontWeight.w600),
  );

  Widget pageHeader() => Padding(
    padding: const EdgeInsets.only(bottom: 44),
    child: compact
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              pageTitle(),
              if (!widget.public) ...[
                const SizedBox(height: 8),
                const FiqzPill(
                  'Skill Fit Active',
                  color: Fiqz.green,
                  fill: Fiqz.greenBadge,
                ),
              ],
              const SizedBox(height: 4),
              pageSubtitle(),
            ],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    pageTitle(),
                    const SizedBox(height: 4),
                    pageSubtitle(),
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
  );

  @override
  Widget build(BuildContext context) => JobDataView(
    loading: busy,
    skeleton: true,
    error: error,
    retry: load,
    header: pageHeader(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (compact) ...[
          FiqzButton(
            'Filters',
            onPressed: () => setState(() => filtersOpen = !filtersOpen),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          ),
          if (filtersOpen) const SizedBox(height: Fiqz.inputGap),
        ],
        if (!compact || filtersOpen)
          FiqzCard(
            color: t.row,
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
                        SizedBox(
                          width: width,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Keyword',
                                style: fiqzText(14, weight: FontWeight.w600),
                              ),
                              const SizedBox(height: 6),
                              TextField(
                                controller: keyword,
                                focusNode: search,
                                style: Fiqz.textStyle.copyWith(color: t.text),
                                decoration: fiqzInput(
                                  t,
                                  hint: 'Title, company or skill',
                                ),
                                onSubmitted: (_) => load(),
                              ),
                            ],
                          ),
                        ),
                        for (final key in _filters.keys)
                          if (!widget.public || key != 'source')
                            SizedBox(width: width, child: filter(key)),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 14),
                if (compact) ...[
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      FiqzButton(
                        'Apply Filters',
                        onPressed: load,
                        primary: true,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 13,
                        ),
                      ),
                      FiqzButton(
                        'Reset All',
                        onPressed: reset,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 13,
                        ),
                      ),
                    ],
                  ),
                  if (!busy && error == null) ...[
                    const SizedBox(height: 10),
                    showingCount(),
                  ],
                ] else
                  Row(
                    children: [
                      FiqzButton(
                        'Apply Filters',
                        onPressed: load,
                        primary: true,
                      ),
                      const SizedBox(width: 10),
                      FiqzButton('Reset All', onPressed: reset),
                      const Spacer(),
                      if (!busy && error == null) showingCount(),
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
              if (compact)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Open Vacancies',
                      style: fiqzText(Fiqz.section, weight: FontWeight.w700),
                    ),
                    if (!widget.public) ...[
                      const SizedBox(height: 4),
                      sortedLabel(),
                    ],
                  ],
                )
              else
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Open Vacancies',
                      style: fiqzText(Fiqz.section, weight: FontWeight.w700),
                    ),
                    if (!widget.public) sortedLabel(),
                  ],
                ),
              const SizedBox(height: 14),
              // Sits on top, so it is seen before the long list.
              if (outsideNote != null) ...[
                Text(outsideNote!, style: fiqzText(13, color: t.textSub)),
                const SizedBox(height: 14),
              ],
              // Stays up while a removed filter reloads, so focus has somewhere to go.
              if (error == null && total == 0 && (!busy || chips.isNotEmpty))
                NoResults(
                  title: 'No open jobs match these filters',
                  hint: chips.isEmpty
                      ? ''
                      : 'Remove a filter to see more jobs.',
                  chips: chips,
                  onReset: reset,
                  field: search,
                ),
              // Reloads show only the bar, not these skeleton boxes.
              if (busy && total == 0 && !loadedOnce) Skeleton(_JobBones(public: widget.public)),
              for (final (index, job) in jobs.indexed) ...[
                if (index > 0) const SizedBox(height: Gaps.card),
                FadeSlideIn(
                  index: index,
                  child: SpringHover(
                    child: _JobCard(job: job as Map, public: widget.public),
                  ),
                ),
              ],
              // CareerBridge jobs come first so outside listings never push them down.
              for (final (index, job) in outside.indexed) ...[
                if (jobs.isNotEmpty || index > 0)
                  const SizedBox(height: Gaps.card),
                FadeSlideIn(
                  index: jobs.length + index,
                  child: OutsideJobCard(job: job as Map),
                ),
              ],
              if (more) ...[
                const SizedBox(height: 14),
                Center(
                  child: FiqzButton(
                    'Show More From Jooble',
                    onPressed: busy ? null : loadMore,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

// Same boxes as _JobCard, so the page does not jump when jobs arrive.
class _JobBones extends StatelessWidget {
  const _JobBones({required this.public});
  final bool public;

  @override
  Widget build(BuildContext context) => Column(
    spacing: Gaps.card,
    children: [
      for (final title in [220.0, 170.0, 250.0])
        Container(
          decoration: fiqzBox(GlassTokens.of(context), radius: Fiqz.tileRadius),
          padding: EdgeInsets.symmetric(
            horizontal: ScreenSize.of(context).isCompact ? 12 : 20,
            vertical: ScreenSize.of(context).isCompact ? 14 : 18,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Bone(width: title, height: 17),
                    const SizedBox(height: 10),
                    const FractionallySizedBox(
                      widthFactor: .55,
                      child: Bone(height: 13),
                    ),
                    const SizedBox(height: 12),
                    const Wrap(
                      spacing: 14,
                      children: [
                        Bone(width: 96),
                        Bone(width: 64),
                        Bone(width: 52),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Wrap(
                      spacing: 6,
                      children: [
                        Bone(width: 58, height: 20, radius: 10),
                        Bone(width: 74, height: 20, radius: 10),
                        Bone(width: 46, height: 20, radius: 10),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Fiqz.gutter),
              public
                  ? const Bone(width: 96, height: 38, radius: Fiqz.controlRadius)
                  : const Bone(width: 115, height: 96, radius: Fiqz.controlRadius),
            ],
          ),
        ),
    ],
  );
}

class _JobCard extends StatelessWidget {
  const _JobCard({required this.job, required this.public});
  final Map job;
  final bool public;

  @override
  Widget build(BuildContext context) {
    final compact = ScreenSize.of(context).isCompact;
    void open() =>
        context.push('${public ? '/jobs' : '/seeker/jobs'}/${job['id']}');
    final fit = JobFit(job);
    final t = GlassTokens.of(context);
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
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 14 : 10,
        vertical: compact ? 13 : 10,
      ),
    );
    final info = Column(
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
            if (age != null)
              Text('• $age', style: fiqzText(12, color: t.textSub)),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          child: Text(
            '${job['company_name'] ?? 'Company unavailable'} • ${job['location'] ?? 'Location not stated'} (${jobValue(job['work_mode'])})',
            style: fiqzText(14, color: t.textSub, weight: FontWeight.w500),
          ),
        ),
        Wrap(
          spacing: 14,
          children: [
            JobFact(Icons.payments_outlined, jobSalary(job), bold: true),
            JobFact(Icons.work_outline, jobValue(job['work_type'])),
            JobFact(Icons.school_outlined, jobValue(job['experience_level'])),
            if (job['industry'] != null)
              JobFact(Icons.apartment_outlined, '${job['industry']}'),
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
                border: t.cardEdge,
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
    );
    final fitBox = Container(
      constraints: const BoxConstraints(minWidth: 115),
      decoration: fiqzBox(t, color: t.row),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            fit.percentage,
            textAlign: TextAlign.center,
            style: fiqzText(24, color: fit.tone(t), weight: FontWeight.w700),
          ),
          Text(
            fit.count,
            textAlign: TextAlign.center,
            style: fiqzText(11, color: t.textSub),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: Center(child: fit.badge(size: 11)),
          ),
          details,
        ],
      ),
    );
    return Container(
      decoration: fiqzBox(t, radius: Fiqz.tileRadius),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 12 : 20,
        vertical: compact ? 14 : 18,
      ),
      child: compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                info,
                const SizedBox(height: 12),
                if (public) details else fitBox,
              ],
            )
          : Row(
              children: [
                Expanded(child: info),
                const SizedBox(width: Fiqz.gutter),
                if (public) details else IntrinsicWidth(child: fitBox),
              ],
            ),
    );
  }
}
