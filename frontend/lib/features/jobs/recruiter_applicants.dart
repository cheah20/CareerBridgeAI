part of 'recruiter_workspace.dart';

extension _RecruiterApplicants on _RecruiterState {
  Widget applicantList() {
    final filtered = arrivals
        .where((a) => status == null || a['status'] == status)
        .length;
    final selected = selectedApplicant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        Align(
          alignment: Alignment.centerRight,
          child: SizedBox(
            width: 320,
            child: DropdownButtonFormField<String>(
              key: ValueKey(selectedJob),
              initialValue: selectedJob,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Job'),
              items: [
                for (final j in jobs)
                  DropdownMenuItem(
                    value: '${j['id']}',
                    child: Text(
                      '${j['title']}${j['id'] == selectedJob ? ' · ${arrivals.length} applicants' : ''}',
                    ),
                  ),
              ],
              onChanged: busy
                  ? null
                  : (v) {
                      selectedJob = v;
                      offset = 0;
                      load();
                    },
            ),
          ),
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final stage in [
              null,
              'applied',
              'under_review',
              'shortlisted',
              'interview',
              'offer',
              'hired',
              'rejected',
              'withdrawn',
            ])
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  backgroundColor: status == stage
                      ? StatusPalette.strongText
                      : Colors.white,
                  foregroundColor: status == stage
                      ? Colors.white
                      : StatusPalette.strongText,
                ),
                onPressed: busy
                    ? null
                    : () {
                        status = stage;
                        offset = 0;
                        load();
                      },
                child: Text(
                  '${stage == null ? 'All' : fieldLabel(stage)} ${stage == null ? arrivals.length : arrivals.where((a) => a['status'] == stage).length}',
                ),
              ),
          ],
        ),
        const SizedBox(height: 20),
        const Text(
          'Applicants in arrival order. Nothing is ranked or hidden by a score.',
        ),
        if (widget.page == 'interviews')
          const Text(
            'Open an application to review or schedule an interview. Saving a schedule does not send an invitation.',
          ),
        const SizedBox(height: 16),
        TwoPane(
          mainFlex: 7,
          sideFlex: 3,
          main: ReviewDataTable(
            columnSpacing: 8,
            headings: [
              'Applicant',
              'Applied',
              'Stage',
              if (widget.page == 'interviews')
                'Interview date'
              else
                'Skill evidence',
            ],
            total: filtered,
            start: offset,
            onPrevious: !busy && offset > 0
                ? () {
                    offset -= 6;
                    load();
                  }
                : null,
            onNext: !busy && offset + applicants.length < filtered
                ? () {
                    offset += 6;
                    load();
                  }
                : null,
            rows: [
              for (final a in applicants)
                [
                  SizedBox(
                    width: 144,
                    child: InkWell(
                      onTap: () => _selectApplicant(a as Map),
                      child: NameCell(
                        name:
                            '${a['applicant_name'] ?? 'Applicant unavailable'}',
                        subtitle: '${a['location'] ?? ''}',
                      ),
                    ),
                  ),
                  Text(displayDate(a['applied_at']).split(',').first),
                  statusChip(a['status']),
                  if (widget.page == 'interviews')
                    SizedBox(
                      width: 144,
                      child: Text(
                        (a['interview'] as Map?)?['interview_at'] == null
                            ? 'Not scheduled'
                            : displayDate(a['interview']['interview_at']),
                      ),
                    )
                  else
                    SizedBox(
                      width: 144,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${evidenceShown(a as Map)} of ${(a['skills'] as List? ?? []).length} skills shown',
                          ),
                          const SizedBox(height: 8),
                          LinearProgressIndicator(
                            minHeight: 3,
                            value: (a['skills'] as List? ?? []).isEmpty
                                ? 0
                                : evidenceShown(a) /
                                      (a['skills'] as List).length,
                          ),
                        ],
                      ),
                    ),
                ],
            ],
          ),
          side: selected == null
              ? const Text('Choose an applicant to preview.')
              : GlassCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      InitialsAvatar(
                        name:
                            '${selected['applicant_name'] ?? 'Applicant unavailable'}',
                        size: 64,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '${selected['applicant_name'] ?? 'Applicant unavailable'}',
                        style: Theme.of(context).textTheme.sectionHeading,
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: statusChip(selected['status']),
                      ),
                      const SizedBox(height: 12),
                      for (final skill in selected['skills'] as List? ?? [])
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text(
                            '• ${skill['skill']}: ${fieldLabel('${skill['evidence_level']}')}',
                          ),
                        ),
                      Text('Applied ${displayDate(selected['applied_at'])}'),
                      if (widget.page == 'interviews' &&
                          selected['interview'] is Map) ...[
                        const SizedBox(height: 12),
                        recordText(selected['interview'] as Map, [
                          'interview_at',
                          'interview_mode',
                          'interview_place',
                          'interview_link',
                        ]),
                      ],
                      const SizedBox(height: 16),
                      button(
                        'Open application',
                        () => context.go(
                          '/recruiter/applicants/${selected['id']}',
                        ),
                        primary: true,
                      ),
                    ],
                  ),
                ),
        ),
        if (!busy && applicants.isEmpty && error == null)
          const JobEmptyState(
            title: 'No applicants for this selection.',
            message:
                'Choose another job or status, or return when someone applies.',
          ),
        Wrap(
          spacing: 8,
          children: [
            button('Previous jobs', () {
              jobOffset -= 20;
              selectedJob = null;
              load();
            }, enabled: jobOffset > 0),
            button('Next jobs', () {
              jobOffset += 20;
              selectedJob = null;
              load();
            }, enabled: jobs.length == 20),
          ],
        ),
      ],
    );
  }
}
