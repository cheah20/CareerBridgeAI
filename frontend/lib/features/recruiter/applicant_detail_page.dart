import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/glass_tokens.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/list_parts.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/record_widgets.dart';
import 'recruiter_parts.dart';
import 'recruiter_sample.dart';

// One applicant: resume, skill evidence and status history.
class ApplicantDetailPage extends StatelessWidget {
  const ApplicantDetailPage({super.key, required this.applicantId, this.store});

  final int applicantId;
  final RecruiterSample? store;

  @override
  Widget build(BuildContext context) {
    final s = store ?? recruiterSample;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final a = s.applicant(applicantId);
        if (a == null) return const MissingApplicant();
        final job = s.job(a.jobId);
        final index = StageStepper.stages.indexOf(a.status.label);
        final next = index >= 0 && index < 5
            ? StageStepper.stages[index + 1]
            : null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BackLink(
              label: 'Back to applicants',
              path: '/recruiter/applicants?job=${a.jobId}',
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                InitialsAvatar(name: a.name, size: 64),
                const SizedBox(width: 16),
                Expanded(
                  child: PageHeader(
                    kicker:
                        '${job?.title ?? 'Closed job'} · applied ${shortDate(a.appliedAt)}',
                    title: a.name,
                    trailing: const StatusChip(label: 'Sample data'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              children: [
                OutlinedButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (context) => Dialog(
                      child: SizedBox(
                        width: 800,
                        height: 600,
                        child: SingleChildScrollView(
                          child: _ResumeCard(applicant: a),
                        ),
                      ),
                    ),
                  ),
                  child: const Text('View resume'),
                ),
                OutlinedButton(
                  onPressed: () =>
                      context.go('/recruiter/applicants/${a.id}/manage'),
                  child: const Text('Update status or set interview'),
                ),
              ],
            ),
            StageStepper(
              current: a.status.label,
              next: next,
              onMove: (stage) => s.setStatus(
                a,
                AppStatus.values.firstWhere((status) => status.label == stage),
              ),
            ),
            const SizedBox(height: 24),
            TwoPane(
              main: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _EvidenceCard(applicant: a, skills: job?.skills ?? []),
                  const SizedBox(height: Gaps.card),
                  const GlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CardHeader(title: 'Cover note'),
                        Text('No cover note provided.'),
                      ],
                    ),
                  ),
                  const SizedBox(height: Gaps.card),
                  _HistoryCard(applicant: a),
                ],
              ),
              side: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (next != null)
                    NextStepCard(
                      sentence: 'Review the evidence and choose the next step.',
                      action: 'Update status or set interview',
                      onPressed: () =>
                          context.go('/recruiter/applicants/${a.id}/manage'),
                    ),
                  const SizedBox(height: Gaps.card),
                  const GlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CardHeader(title: 'Help from the assistant'),
                        Text(
                          'Sign in to prepare a report or draft a question. Nothing is sent until you read the exact text and approve it.',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: Gaps.card),
                  GlassCard(
                    child: Row(
                      children: [
                        const Expanded(child: Text('Reference')),
                        OutlinedButton(
                          onPressed: () =>
                              Clipboard.setData(ClipboardData(text: '${a.id}')),
                          child: const Text('Copy'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ResumeCard extends StatelessWidget {
  const _ResumeCard({required this.applicant});

  final Applicant applicant;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Submitted resume',
                  style: Theme.of(context).textTheme.sectionHeading,
                ),
              ),
              StatusChip(label: 'Shared with you'),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: t.row,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: t.cardEdge),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  applicant.name.toUpperCase(),
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: t.text,
                  ),
                ),
                for (final section in applicant.resume) ...[
                  const SizedBox(height: 16),
                  Text(
                    section.heading,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: t.text,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final line in section.lines)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        line,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.5,
                          color: t.textSub,
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: () => showDone(
              context,
              'The original file opens from private storage once uploads are connected.',
            ),
            icon: const Icon(Icons.download_outlined, size: 18),
            label: const Text('Download original file'),
          ),
        ],
      ),
    );
  }
}

class _EvidenceCard extends StatelessWidget {
  const _EvidenceCard({required this.applicant, required this.skills});

  final Applicant applicant;
  final List<String> skills;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CardHeader(title: 'Skill evidence'),
          ReviewDataTable(
            headings: const [
              'Required skill',
              'Evidence',
              'Where it was found',
            ],
            total: skills.length,
            rows: [
              for (final skill in skills)
                [
                  Text(skill),
                  StatusChip(label: applicant.evidenceFor(skill).label),
                  SizedBox(
                    width: 200,
                    child: Text(
                      applicant.evidenceFor(skill) == SkillEvidence.notShown
                          ? 'Not in the resume or profile'
                          : 'Source not recorded',
                    ),
                  ),
                ],
            ],
          ),
          Text(
            'Check these evidence levels against the submitted resume and in the interview. You make the hiring decision.',
            style: TextStyle(fontSize: 15, height: 1.5, color: t.textSub),
          ),
        ],
      ),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.applicant});

  final Applicant applicant;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    const flex = [3, 3, 3];
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHeader(title: 'Status history'),
          const TableHead(labels: ['Date', 'Status', 'Changed by'], flex: flex),
          for (final h in applicant.history.reversed)
            TableLine(
              flex: flex,
              cells: [
                Text(
                  shortDate(h.date),
                  style: TextStyle(fontSize: 15, color: t.text),
                ),
                Text(
                  h.status,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: t.text,
                  ),
                ),
                Text(h.by, style: TextStyle(fontSize: 15, color: t.textSub)),
              ],
            ),
        ],
      ),
    );
  }
}

// Shown when the link points to an applicant that does not exist.
class MissingApplicant extends StatelessWidget {
  const MissingApplicant({super.key});

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BackLink(label: 'Back to applicants', path: '/recruiter/applicants'),
        SizedBox(height: 12),
        PageHeader(
          kicker: 'Recruiter',
          title: 'Applicant not found',
          subtitle: 'Go back to the applicant list and choose someone else.',
        ),
      ],
    );
  }
}
