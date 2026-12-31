import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/glass_tokens.dart';
import 'fiqz_parts.dart';
import 'jobs_api.dart';
import 'job_widgets.dart';
import 'job_report.dart';
import 'job_sections.dart';
import 'outside_jobs.dart';

class JobDetailPage extends ConsumerStatefulWidget {
  const JobDetailPage({super.key, required this.jobId, this.public = false});
  final String jobId;
  final bool public;

  @override
  ConsumerState<JobDetailPage> createState() => _JobDetailState();
}

class _JobDetailState extends ConsumerState<JobDetailPage> {
  Map? job;
  bool loading = true;
  bool applying = false;
  String? error;
  String? applyError;
  String? reportNote;

  String get listPath => widget.public ? '/jobs' : '/seeker/jobs';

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
      final row =
          await ref.read(jobsApiProvider).call('$listPath/${widget.jobId}')
              as Map;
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

  Future<void> apply() async {
    setState(() {
      applying = true;
      applyError = null;
    });
    final api = ref.read(jobsApiProvider);
    final row = job!;
    try {
      final resumes = (await api.call('/seeker/resumes') as List)
          .cast<Map>()
          .where(
            (resume) =>
                (resume['upload_state'] == null ||
                    resume['upload_state'] == 'completed') &&
                resume['file_removed'] != true,
          )
          .toList();
      if (!mounted) return;
      final body = await showDialog<Map<String, dynamic>>(
        context: context,
        barrierColor: Fiqz.backdrop,
        builder: (context) => BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 2, sigmaY: 2),
          child: _ApplyDialog(job: row, resumes: resumes),
        ),
      );
      if (!mounted || body == null) return;
      await api.call('/seeker/applications', method: 'POST', body: body);
      if (mounted) setState(() => row['applied'] = true);
    } catch (_) {
      if (mounted) {
        setState(
          () => applyError =
              'Your application could not be submitted. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => applying = false);
    }
  }

  Future<void> report() async {
    final body = await askJobReport(context, job!);
    if (!mounted || body == null) return;
    try {
      await ref
          .read(jobsApiProvider)
          .call(
            '/seeker/jobs/${widget.jobId}/report',
            method: 'POST',
            body: body,
          );
      if (mounted) {
        setState(() => reportNote = 'Thanks. An admin will check this job.');
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => reportNote = '$error'.contains('already reported')
              ? 'You already reported this job. An admin will check it.'
              : 'The report could not be sent. Please try again.',
        );
      }
    }
  }

  Widget reportLink() => Align(
    alignment: Alignment.centerLeft,
    child: reportNote != null
        ? Text(reportNote!, style: fiqzText(13, color: t.textSub))
        : TextButton.icon(
            key: const Key('report-job'),
            onPressed: report,
            icon: const Icon(Icons.flag_outlined, size: 16),
            label: const Text('Report this job'),
            style: TextButton.styleFrom(
              foregroundColor: t.textSub,
              textStyle: fiqzText(13, weight: FontWeight.w600),
            ),
          ),
  );

  GlassTokens get t => GlassTokens.of(context);

  bool get open {
    final deadline = DateTime.tryParse('${job?['application_deadline']}');
    final today = DateUtils.dateOnly(DateTime.now());
    return job?['status'] == 'published' &&
        (deadline == null || !deadline.isBefore(today));
  }

  FiqzButton applyButton({bool inPanel = false}) {
    final applied = job?['applied'] == true;
    return FiqzButton(
      widget.public
          ? 'Sign in to apply'
          : applied
          ? 'Applied'
          : !open
          ? 'Applications closed'
          : inPanel
          ? 'Apply with Authorized Resume'
          : 'Apply Now',
      primary: true,
      padding: inPanel
          ? const EdgeInsets.all(10)
          : const EdgeInsets.symmetric(horizontal: 22, vertical: 11),
      size: inPanel ? 13.3 : 15,
      onPressed: applied
          ? () => context.go('/seeker/applications')
          : applying || !open
          ? null
          : widget.public
          ? () => context.go(
              Uri(
                path: '/login',
                queryParameters: {'from': '/seeker/jobs/${widget.jobId}'},
              ).toString(),
            )
          : apply,
    );
  }

  Widget backLink() => Align(
    alignment: Alignment.centerLeft,
    child: TextButton(
      onPressed: () => context.go(listPath),
      style: TextButton.styleFrom(
        foregroundColor: t.textSub,
        textStyle: fiqzText(13, weight: FontWeight.w600),
        padding: EdgeInsets.zero,
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: const Text('← Back to Job List'),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final row = job;
    return JobDataView(
      loading: loading,
      error: error,
      retry: load,
      header: row == null ? backLink() : null,
      child: row == null
          ? const SizedBox.shrink()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          backLink(),
                          const SizedBox(height: 6),
                          Text(
                            '${row['title']}',
                            style: fiqzText(
                              Fiqz.heading,
                              weight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '${row['company_name'] ?? 'Company unavailable'}',
                                style: fiqzText(
                                  16,
                                  color: t.textSub,
                                  weight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '• ${row['location'] ?? 'Location not stated'} (${jobValue(row['work_mode'])}) •',
                                style: fiqzText(16, color: t.textSub),
                              ),
                              SourceBadge(row),
                              FiqzPill(
                                open ? 'Open' : 'Closed',
                                color: open ? Fiqz.green : Fiqz.amber,
                                fill: open ? Fiqz.greenBadge : Fiqz.amberBadge,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: Fiqz.gutter),
                    applyButton(),
                  ],
                ),
                if (applyError != null)
                  Text(applyError!, style: fiqzText(13, color: t.danger)),
                const SizedBox(height: 20),
                if (widget.public)
                  _Overview(job: row)
                else
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final overview = _Overview(job: row);
                      final skills = _Skills(
                        job: row,
                        apply: applyButton(inPanel: true),
                      );
                      if (constraints.maxWidth < 680) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            overview,
                            const SizedBox(height: Fiqz.gutter),
                            skills,
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 145, child: overview),
                          const SizedBox(width: Fiqz.gutter),
                          Expanded(flex: 100, child: skills),
                        ],
                      );
                    },
                  ),
                if (!widget.public && row['status'] == 'published') ...[
                  const SizedBox(height: 12),
                  reportLink(),
                ],
              ],
            ),
    );
  }
}

class _Overview extends StatelessWidget {
  const _Overview({required this.job});
  final Map job;

  @override
  Widget build(BuildContext context) {
    final vacancies = job['vacancy_count'] ?? 1;
    final closes = job['application_deadline'] == null
        ? 'Closing date not stated'
        : displayDate(job['application_deadline']);
    final facts = {
      'Monthly Salary': jobSalary(job),
      'Work Type & Mode':
          '${jobValue(job['work_type'])} • ${jobValue(job['work_mode'])}',
      'Experience Level': jobValue(job['experience_level']),
      'Closing Date':
          '$closes ($vacancies ${vacancies == 1 ? 'Vacancy' : 'Vacancies'})',
    };
    final sections = jobSections(
      job['description'] as String?,
      job['education_requirement'] as String?,
    );
    final present = [
      for (final (key, label) in const [
        ('about', 'Role Description'),
        ('duties', 'Key Responsibilities'),
        ('needs', 'Minimum Qualifications'),
      ])
        if (sections[key] case final items?) (label, items),
    ];
    final t = GlassTokens.of(context);
    return FiqzCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Job Overview & Details',
            style: fiqzText(Fiqz.section, weight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: t.row,
              borderRadius: BorderRadius.circular(Fiqz.controlRadius),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) => Wrap(
                spacing: Fiqz.inputGap,
                runSpacing: Fiqz.inputGap,
                children: [
                  for (final entry in facts.entries)
                    SizedBox(
                      width: (constraints.maxWidth - Fiqz.inputGap) / 2,
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '${entry.key}:\n',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            TextSpan(text: entry.value),
                          ],
                        ),
                        style: fiqzText(14),
                      ),
                    ),
                ],
              ),
            ),
          ),
          for (final (index, (label, items)) in present.indexed) ...[
            SizedBox(height: index == 0 ? 18 : 16),
            Text(label, style: fiqzText(16, weight: FontWeight.w700)),
            const SizedBox(height: 8),
            for (final item in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('•', style: fiqzText(14, color: t.textSub)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SelectableText(
                        item,
                        style: fiqzText(14, color: t.textSub, height: 1.7),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _Skills extends StatelessWidget {
  const _Skills({required this.job, required this.apply});
  final Map job;
  final Widget apply;

  @override
  Widget build(BuildContext context) {
    final fit = JobFit(job);
    final t = GlassTokens.of(context);
    return FiqzCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Skill Fit Breakdown',
                  style: fiqzText(18, weight: FontWeight.w700),
                ),
              ),
              fit.badge(),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            decoration: fiqzBox(
              t,
              color: t.successSoft,
              border: Fiqz.matchingLine,
            ),
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Text(
                  fit.percentage,
                  textAlign: TextAlign.center,
                  style: fiqzText(
                    38,
                    color: fit.tone(t),
                    weight: FontWeight.w700,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${fit.count} (decision support only)',
                  textAlign: TextAlign.center,
                  style: fiqzText(13, color: t.textSub),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _SkillTags(skills: fit.matched, matching: true),
          Padding(
            padding: const EdgeInsets.only(top: 18, bottom: 16),
            child: Divider(height: 1, color: t.cardEdge),
          ),
          _SkillTags(skills: fit.missing, matching: false),
          if (fit.missing.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 18),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: t.row,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.lightbulb_outline, size: 16, color: t.warning),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(
                            text: 'Tip: ',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          TextSpan(
                            text:
                                'Add proof of ${fit.missing.first} to your profile, such as a project or certificate.',
                          ),
                        ],
                      ),
                      style: fiqzText(13, color: t.textSub),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 18),
          apply,
        ],
      ),
    );
  }
}

class _SkillTags extends StatelessWidget {
  const _SkillTags({required this.skills, required this.matching});
  final List<String> skills;
  final bool matching;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    // The heading sits on the card; the pills keep their fixed colour pair.
    final color = matching ? t.success : t.danger;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              matching ? Icons.check_circle_outline : Icons.cancel_outlined,
              size: 18,
              color: color,
            ),
            const SizedBox(width: 6),
            Text(
              '${matching ? 'Matching Skills' : 'Missing Skills'} (${skills.length})',
              style: fiqzText(15, color: color, weight: FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          skills.isEmpty
              ? matching
                    ? 'None of the required skills are in your profile yet.'
                    : 'Your profile covers every required skill.'
              : matching
              ? 'Found in your profile and job requirements:'
              : 'Required for the job and missing from your profile:',
          style: fiqzText(12, color: t.textSub),
        ),
        if (skills.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 8,
            children: [
              for (final skill in skills)
                FiqzPill(
                  skill,
                  color: matching ? Fiqz.matchingText : Fiqz.missingText,
                  fill: matching ? Fiqz.matchingFill : Fiqz.missingFill,
                  border: matching ? Fiqz.matchingLine : Fiqz.missingLine,
                  weight: FontWeight.w500,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 5,
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _ApplyDialog extends StatefulWidget {
  const _ApplyDialog({required this.job, required this.resumes});
  final Map job;
  final List<Map> resumes;

  @override
  State<_ApplyDialog> createState() => _ApplyDialogState();
}

class _ApplyDialogState extends State<_ApplyDialog> {
  String? resume;
  String note = '';

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return Dialog(
      backgroundColor: Color.alphaBlend(t.card, t.sceneBase),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Fiqz.tileRadius),
      ),
      child: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
          child: DefaultTextStyle(
            style: Fiqz.textStyle.copyWith(color: t.text),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Apply for ${widget.job['title']}',
                  style: fiqzText(18, weight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(
                  'Submitting to ${widget.job['company_name'] ?? 'the recruiter'}.',
                  style: fiqzText(13, color: t.textSub),
                ),
                const SizedBox(height: 14),
                if (widget.resumes.isEmpty)
                  const Text('Upload a completed resume before applying.')
                else ...[
                  FiqzSelect(
                    label: 'Select Authorized Resume *',
                    value: resume,
                    options: {
                      '': 'Choose a resume',
                      for (final row in widget.resumes)
                        '${row['id']}': '${row['file_name'] ?? 'Saved resume'}',
                    },
                    onChanged: (id) => setState(
                      () => resume = id?.isEmpty == true ? null : id,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Short Note to Recruiter (Optional)',
                    style: fiqzText(14, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    style: Fiqz.textStyle.copyWith(color: t.text),
                    minLines: 3,
                    maxLines: 3,
                    maxLength: 5000,
                    decoration: fiqzInput(
                      t,
                      hint: 'Briefly explain why you are a great fit...',
                    ).copyWith(counterText: ''),
                    onChanged: (value) => note = value,
                  ),
                ],
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: FiqzButton(
                        'Confirm & Submit Application',
                        primary: true,
                        onPressed: resume == null
                            ? null
                            : () => Navigator.pop(context, {
                                'job_id': widget.job['id'],
                                'resume_id': resume,
                                if (note.trim().isNotEmpty) 'note': note.trim(),
                              }),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FiqzButton(
                      'Cancel',
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
