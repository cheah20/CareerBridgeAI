import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/status_palette.dart';

import '../../app/theme/glass_tokens.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/list_parts.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/record_widgets.dart';
import 'recruiter_sample.dart';

class ApplicantsPage extends StatefulWidget {
  const ApplicantsPage({super.key, this.jobId, this.store});
  final int? jobId;
  final RecruiterSample? store;

  @override
  State<ApplicantsPage> createState() => _ApplicantsPageState();
}

class _ApplicantsPageState extends State<ApplicantsPage> {
  RecruiterSample get _s => widget.store ?? recruiterSample;
  late int? _jobId =
      widget.jobId ??
      _s.jobs
          .where((job) => _s.applicantsFor(job.id).isNotEmpty)
          .firstOrNull
          ?.id;
  AppStatus? _status;
  int _offset = 0;
  int? _selected;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _s,
    builder: (context, _) {
      final arrivals = _s.applicantsFor(_jobId ?? -1);
      final filtered = arrivals
          .where((a) => _status == null || a.status == _status)
          .toList();
      final shown = filtered.skip(_offset).take(6).toList();
      final selected =
          shown.where((a) => a.id == _selected).firstOrNull ??
          shown.firstOrNull;
      final skills = _s.job(_jobId ?? -1)?.skills ?? <String>[];
      int count(Applicant a) => skills
          .where((skill) => a.evidenceFor(skill) != SkillEvidence.notShown)
          .length;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageHeader(
            kicker: '${_s.company.name} · Sample data',
            title: 'Applicants',
            subtitle: 'In the order people applied. Nothing is ranked or hidden by AI.',
            trailing: SizedBox(
              width: 320,
              child: DropdownButtonFormField<int>(
                initialValue: _jobId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Job'),
                items: [
                  for (final job in _s.jobs)
                    DropdownMenuItem(
                      value: job.id,
                      child: Text(
                        '${job.title} · ${_s.applicantsFor(job.id).length} applicants',
                      ),
                    ),
                ],
                onChanged: (value) => setState(() {
                  _jobId = value;
                  _offset = 0;
                  _selected = null;
                }),
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final stage in [null, ...AppStatus.values])
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: _status == stage
                        ? StatusPalette.strongText
                        : StatusPalette.surface,
                    foregroundColor: _status == stage
                        ? Colors.white
                        : StatusPalette.strongText,
                  ),
                  onPressed: () => setState(() {
                    _status = stage;
                    _offset = 0;
                    _selected = null;
                  }),
                  child: Text(
                    '${stage?.label ?? 'All'} ${stage == null ? arrivals.length : arrivals.where((a) => a.status == stage).length}',
                  ),
                ),
            ],
          ),
          const SizedBox(height: 24),
          Text('${filtered.length} applicants'),
          TwoPane(
            mainFlex: 7,
            sideFlex: 3,
            main: ReviewDataTable(
              headings: const [
                'Applicant',
                'Applied date',
                'Stage',
                'Skill evidence',
              ],
              total: filtered.length,
              start: _offset,
              onPrevious: _offset > 0
                  ? () => setState(() => _offset -= 6)
                  : null,
              onNext: _offset + shown.length < filtered.length
                  ? () => setState(() => _offset += 6)
                  : null,
              rows: [
                for (final a in shown)
                  [
                    SizedBox(
                      width: 180,
                      child: InkWell(
                        onTap: () => setState(() => _selected = a.id),
                        child: NameCell(name: a.name),
                      ),
                    ),
                    Text(shortDate(a.appliedAt)),
                    StatusChip(label: a.status.label),
                    SizedBox(
                      width: 150,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${count(a)} of ${skills.length} skills shown',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 8),
                          LinearProgressIndicator(
                            value: skills.isEmpty
                                ? 0
                                : count(a) / skills.length,
                            minHeight: 3,
                          ),
                        ],
                      ),
                    ),
                  ],
              ],
            ),
            side: selected == null
                ? const GlassCard(
                    child: Text(
                      'No applicants match these filters. Choose another stage or job.',
                    ),
                  )
                : GlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        InitialsAvatar(name: selected.name, size: 64),
                        const SizedBox(height: 16),
                        Text(
                          selected.name,
                          style: Theme.of(context).textTheme.sectionHeading,
                        ),
                        Text('Applied ${shortDate(selected.appliedAt)}'),
                        StatusChip(label: selected.status.label),
                        const SizedBox(height: 16),
                        for (final skill in skills)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              '$skill: ${selected.evidenceFor(skill).label}',
                            ),
                          ),
                        FilledButton(
                          onPressed: () => context.go(
                            '/recruiter/applicants/${selected.id}',
                          ),
                          child: const Text('Open application'),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      );
    },
  );
}
