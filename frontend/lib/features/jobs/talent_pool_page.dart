import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/glass_tokens.dart';
import '../../core/layout/breakpoints.dart';
import 'fiqz_parts.dart';
import 'jobs_api.dart';
import 'job_widgets.dart';

typedef _Requirement = ({String kind, String value});

String _label(_Requirement requirement) => switch (requirement.kind) {
  'skill' => 'Skill: ${requirement.value}',
  'experience' => 'Experience: ${jobValue(requirement.value)}',
  _ => 'Location: ${requirement.value}',
};

String _count(Map? count) => count?['hidden'] == true
    ? 'Fewer than 5'
    : '${count?['count'] ?? 'Not available'}';

// Big stat figure; the long hidden wording goes in the note.
String _figure(Map? count) => count?['hidden'] == true ? '< 5' : _count(count);

// Show the count with a minus sign, as in -245 profiles.
String _shutOut(Map? count) => switch (count?['count']) {
  0 => '0 profiles',
  final num value => '-$value profiles',
  _ => _count(count),
};

double? _fraction(Map? count, Map? pool) {
  final value = count?['count'];
  final total = pool?['count'];
  return value is num && total is num && total > 0
      ? (value / total).clamp(0.0, 1.0)
      : null;
}

class TalentPoolPage extends ConsumerStatefulWidget {
  const TalentPoolPage({super.key, this.initialJob});
  final String? initialJob;

  @override
  ConsumerState<TalentPoolPage> createState() => _TalentPoolState();
}

class _TalentPoolState extends ConsumerState<TalentPoolPage> {
  List<Map> companies = [];
  List<Map> jobs = [];
  String? company;
  String? job;
  List<_Requirement> requirements = [];
  Set<_Requirement> enabled = {};
  Map<_Requirement, Map> excluded = {};
  Map<_Requirement, Map> unlocked = {};
  Map? pool;
  Map? matching;
  bool loading = true;
  bool counting = false;
  String? error;
  String? countError;
  Timer? debounce;
  int revision = 0;

  JobsApi get api => ref.read(jobsApiProvider);
  GlassTokens get t => GlassTokens.of(context);

  @override
  void initState() {
    super.initState();
    discover();
  }

  @override
  void dispose() {
    debounce?.cancel();
    super.dispose();
  }

  Future<void> discover() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final rows = (await api.call('/recruiter/companies') as List).cast<Map>();
      if (!mounted) return;
      final current = ref.read(companySelectionProvider);
      setState(() => companies = rows);
      final selected = rows.any((row) => row['id'] == current)
          ? current
          : rows.length == 1
          ? '${rows.first['id']}'
          : null;
      if (selected != null) {
        await loadJobs(selected);
      }
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Companies are unavailable. Please try again.');
      }
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> loadJobs(String id) async {
    final initialJob = widget.initialJob;
    debounce?.cancel();
    revision++;
    setState(() {
      loading = true;
      counting = false;
      error = null;
      countError = null;
      company = id;
      jobs = [];
      job = null;
      requirements = [];
      enabled = {};
      excluded = {};
      pool = null;
      matching = null;
    });
    try {
      final rows = (await api.all('/recruiter/jobs', company: id))
          .cast<Map>()
          .where(
            (row) => row['status'] == 'draft' || row['status'] == 'published',
          )
          .toList();
      if (!mounted) return;
      ref.read(companySelectionProvider.notifier).select(id);
      setState(() => jobs = rows);
      if (rows.isNotEmpty) {
        selectJob(
          rows.any((row) => row['id'] == initialJob)
              ? initialJob!
              : '${rows.first['id']}',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Jobs are unavailable. Please try again.');
      }
    }
    if (mounted) setState(() => loading = false);
  }

  void selectJob(String id) {
    final row = jobs.firstWhere((job) => job['id'] == id);
    setState(() {
      job = id;
      requirements = <_Requirement>{
        for (final skill
            in (row['required_skills'] as List? ?? []).cast<String>())
          if (skill.trim().isNotEmpty) (kind: 'skill', value: skill.trim()),
        if (row['experience_level'] case final String experience)
          (kind: 'experience', value: experience),
        if (row['location'] case final String location
            when location.trim().isNotEmpty)
          (kind: 'location', value: location.trim()),
      }.toList();
      excluded = {};
      pool = null;
    });
    change(requirements.toSet(), delay: Duration.zero);
  }

  void change(
    Set<_Requirement> next, {
    Duration delay = const Duration(milliseconds: 250),
  }) {
    debounce?.cancel();
    final request = ++revision;
    final skills = next
        .where((term) => term.kind == 'skill')
        .map((term) => term.value)
        .toList();
    setState(() {
      enabled = next;
      matching = null;
      unlocked = {};
      counting = skills.length <= 30;
      countError = counting
          ? null
          : 'Select up to 30 skills to count matching seekers.';
    });
    if (!counting) return;
    debounce = Timer(delay, () => recount(request, skills, next));
  }

  Future<void> recount(
    int request,
    List<String> skills,
    Set<_Requirement> active,
  ) async {
    try {
      final result = await api.call(
        '/recruiter/talent-pool',
        company: company,
        method: 'POST',
        body: {
          'skills': skills,
          for (final item in active)
            if (item.kind == 'experience')
              'experience_level': item.value
            else if (item.kind == 'location')
              'location': item.value,
        },
      ) as Map;
      if (!mounted || request != revision) return;
      setState(() {
        pool = result['pool'] as Map;
        matching = result['matching'] as Map;
        excluded.addEntries(
          (result['per_requirement'] as List).cast<Map>().map(
            (row) => MapEntry((
              kind: row['kind'] as String,
              value: row['value'] as String,
            ), row),
          ),
        );
        unlocked = {
          for (final row in (result['breakdown'] as List? ?? []).cast<Map>())
            (kind: row['kind'] as String, value: row['value'] as String):
                row['unlocked'] as Map,
        };
      });
    } catch (_) {
      if (mounted && request == revision) {
        setState(
          () => countError =
              'Talent pool counts are unavailable. Please try again.',
        );
      }
    }
    if (mounted && request == revision) setState(() => counting = false);
  }

  Widget stat(
    String title,
    String value, {
    String? note,
    Color? color,
    double size = 34,
  }) => FiqzCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: fiqzText(13, color: t.textSub)),
        const SizedBox(height: 6),
        Text(
          value,
          style: fiqzText(
            size,
            color: color,
            weight: FontWeight.w700,
            height: 1.1,
          ),
        ),
        if (note != null) ...[
          const SizedBox(height: 4),
          Text(note, style: fiqzText(12, color: t.textSub)),
        ],
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final compact = ScreenSize.of(context).isCompact;
    final ranked = requirements.indexed.toList()
      ..sort((a, b) {
        int order(_Requirement term) =>
            (excluded[term]?['count'] as int?) ??
            (excluded[term]?['hidden'] == true ? 1 : -1);
        final difference = order(b.$2).compareTo(order(a.$2));
        return difference == 0 ? a.$1.compareTo(b.$1) : difference;
      });
    final active = ranked.map((row) => row.$2).where(enabled.contains);
    final disclosedTop = active
        .where((term) => (excluded[term]?['count'] as int? ?? 0) > 0)
        .firstOrNull;
    final hidden = active.where((term) => excluded[term]?['hidden'] == true);
    final top = disclosedTop ?? (hidden.length == 1 ? hidden.first : null);
    final fit = _fraction(matching, pool);
    final stats = [
      stat(
        'Talent Pool',
        _figure(pool),
        note: pool?['hidden'] == true
            ? 'Fewer than 5 seekers'
            : 'Job seekers with a profile',
      ),
      stat(
        'Matching Seekers',
        _figure(matching),
        color: t.success,
        note: matching?['hidden'] == true
            ? 'Fewer than 5, hidden for privacy'
            : fit == null
            ? null
            : '${(fit * 100).toStringAsFixed(1)}% of ${pool!['count']} seekers',
      ),
      stat(
        'Biggest Bottleneck',
        top == null ? 'None' : _label(top),
        color: t.danger,
        size: 16,
        note: top == null
            ? null
            : 'Excludes ${_count(excluded[top])} of ${_count(pool)} seekers',
      ),
      stat(
        'Active Requirements',
        '${enabled.length}',
        note: compact ? 'Toggle rules below' : 'Toggle rules on the left',
      ),
    ];
    return JobDataView(
      loading: loading,
      error: error,
      retry: company == null ? discover : () => loadJobs(company!),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Talent Pool Simulator',
            style: fiqzText(Fiqz.heading, weight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'Preview how many candidates fit your job post while drafting, and see which requirement shuts out the most talent.',
            style: fiqzText(16, color: t.textSub),
          ),
          const SizedBox(height: 24),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (companies.length > 1)
            FiqzSelect(
              label: 'Company',
              value: company,
              options: {
                '': 'Choose a company',
                for (final row in companies) '${row['id']}': '${row['name']}',
              },
              onChanged: (value) {
                if (value != null && value.isNotEmpty) loadJobs(value);
              },
            ),
          if (!loading && companies.isEmpty)
            const Text('Your account is not linked to a company yet.'),
          if (company != null && !loading && jobs.isEmpty && error == null)
            const Text(
              'Add a draft or publish a job to preview its requirements.',
            ),
          if (jobs.isNotEmpty)
            FiqzSelect(
              label: 'Job',
              value: job,
              options: {
                for (final row in jobs) '${row['id']}': '${row['title']}',
              },
              onChanged: (value) {
                if (value != null) selectJob(value);
              },
            ),
          if (job != null) ...[
            const SizedBox(height: Fiqz.gutter),
            if (counting) LinearProgressIndicator(color: t.link),
            if (countError != null) ...[
              Text(countError!, style: fiqzText(13, color: t.danger)),
              if (enabled.where((term) => term.kind == 'skill').length <= 30)
                FiqzButton(
                  'Try again',
                  onPressed: () => change(enabled, delay: Duration.zero),
                ),
            ],
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < 650) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final stat in stats)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: stat,
                        ),
                    ],
                  );
                }
                return IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (index, stat) in stats.indexed) ...[
                        if (index > 0) const SizedBox(width: Fiqz.gutter),
                        Expanded(child: stat),
                      ],
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: Fiqz.gutter),
            LayoutBuilder(
              builder: (context, constraints) {
                final left = requirementCard();
                final right = breakdown(ranked.map((row) => row.$2), top);
                if (constraints.maxWidth < 650) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      left,
                      const SizedBox(height: Fiqz.gutter),
                      right,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 115, child: left),
                    const SizedBox(width: Fiqz.gutter),
                    Expanded(flex: 100, child: right),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget draftHeading() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Job Draft Requirements',
        style: fiqzText(18, weight: FontWeight.w700),
      ),
      Text.rich(
        TextSpan(
          text: 'Draft Role: ',
          children: [
            TextSpan(
              text: '${jobs.firstWhere((row) => row['id'] == job)['title']}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
        style: fiqzText(13, color: t.textSub),
      ),
    ],
  );

  Widget resetDefaults() => FiqzButton(
    'Reset Defaults',
    onPressed: () => change(requirements.toSet(), delay: Duration.zero),
    padding: EdgeInsets.symmetric(
      horizontal: 16,
      vertical: ScreenSize.of(context).isCompact ? 13 : 9,
    ),
  );

  Widget requirementCard() => FiqzCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ScreenSize.of(context).isCompact) ...[
          draftHeading(),
          const SizedBox(height: 10),
          resetDefaults(),
        ] else
          Row(
            children: [
              Expanded(child: draftHeading()),
              const SizedBox(width: Fiqz.inputGap),
              resetDefaults(),
            ],
          ),
        const SizedBox(height: 14),
        for (final (index, term) in requirements.indexed) ...[
          if (index > 0) const SizedBox(height: 10),
          Container(
            decoration: fiqzBox(t),
            child: InkWell(
              onTap: () => toggle(term, !enabled.contains(term)),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: Checkbox(
                        value: enabled.contains(term),
                        onChanged: (checked) => toggle(term, checked == true),
                        activeColor: t.link,
                        checkColor: t.inkText,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _label(term),
                        style: fiqzText(14, weight: FontWeight.w500),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      _shutOut(excluded[term]),
                      style: fiqzText(
                        12,
                        color: t.textSub,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: t.row,
            borderRadius: BorderRadius.circular(Fiqz.controlRadius),
          ),
          child: Text(
            'Counts come from job seekers on CareerBridge. Small groups are hidden.\nEducation is recorded as free text and is excluded from these counts.',
            style: fiqzText(13, color: t.textSub),
          ),
        ),
      ],
    ),
  );

  void toggle(_Requirement term, bool checked) {
    final next = {...enabled};
    if (checked) {
      next.add(term);
    } else {
      next.remove(term);
    }
    change(next);
  }

  Widget breakdown(Iterable<_Requirement> ordered, _Requirement? top) =>
      FiqzCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Seekers Shut Out per Requirement',
              style: fiqzText(18, weight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              'Shows how many seekers are excluded if that requirement is enforced alone.',
              style: fiqzText(Fiqz.small, color: t.textSub),
            ),
            const SizedBox(height: 16),
            for (final (index, term) in ordered.indexed) ...[
              if (index > 0) const SizedBox(height: 14),
              requirementBar(term, highlighted: term == top),
            ],
            for (final term in ordered)
              if (unlocked[term]?['count'] case final num count)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Text(
                    '$count more people fit without ${term.kind == 'skill' ? term.value : _label(term)}',
                    style: fiqzText(Fiqz.small, color: t.textSub),
                  ),
                ),
          ],
        ),
      );

  Widget requirementBar(_Requirement term, {required bool highlighted}) {
    final count = excluded[term];
    final share = _fraction(count, pool);
    return Opacity(
      opacity: enabled.contains(term) ? 1 : .45,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  _label(term),
                  style: fiqzText(Fiqz.small, weight: FontWeight.w700),
                ),
              ),
              Text.rich(
                TextSpan(
                  text: _count(count),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                  children: [
                    if (share != null)
                      TextSpan(
                        text:
                            ' / ${_count(pool)} shut out (${(share * 100).round()}%)',
                        style: const TextStyle(fontWeight: FontWeight.w400),
                      ),
                  ],
                ),
                style: fiqzText(Fiqz.small),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Container(
            height: Fiqz.inputGap,
            clipBehavior: Clip.antiAlias,
            decoration: fiqzBox(t, color: t.row, radius: Fiqz.pillRadius),
            child: TweenAnimationBuilder<double>(
              key: ValueKey((term, share != null)),
              duration: const Duration(milliseconds: 250),
              curve: Curves.ease,
              tween: Tween(begin: 0, end: share ?? 0),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: highlighted ? Fiqz.dangerBar : t.accent,
                  borderRadius: BorderRadius.circular(Fiqz.pillRadius),
                ),
              ),
              builder: (context, width, child) => FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: width,
                child: child,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
