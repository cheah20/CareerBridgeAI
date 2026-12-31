part of 'recruiter_workspace.dart';

extension _RecruiterJobs on _RecruiterState {
  Widget newJobForm(String company) =>
      JobFormPage(key: ValueKey(company), jobsApi: api, companyId: company);

  Future<void> editJob([Map? job]) async {
    final fields = <String, dynamic>{
      'title': '',
      'description': '',
      'location': null,
      'work_type': 'full_time',
      'work_mode': 'on_site',
      'experience_level': 'entry',
      'required_skills': <String>[],
      'education_requirement': null,
      'industry': null,
      'salary_min': null,
      'salary_max': null,
      'vacancy_count': 1,
      'application_deadline': null,
    };
    if (job != null) {
      for (final key in fields.keys) {
        fields[key] = job[key];
      }
    }
    final body = await editRecord(
      context,
      job == null ? 'Post a job' : 'Edit job',
      fields,
      labels: {
        ...jobLabels,
        'salary_min': 'Monthly salary from (MYR)',
        'salary_max': 'Monthly salary to (MYR)',
      },
      preview: job?['status'] == 'draft'
          ? () => context.push('/recruiter/talent-pool?job=${job!['id']}')
          : null,
      requiredFields: {'title'},
      numbers: {'vacancy_count'},
      lists: {'required_skills'},
      choices: {
        'work_type': [
          'full_time',
          'part_time',
          'contract',
          'internship',
          'temporary',
        ],
        'work_mode': ['on_site', 'remote', 'hybrid'],
        'experience_level': ['entry', 'junior', 'mid', 'senior', 'lead'],
      },
    );
    if (body == null || !mounted) return;
    await act(() async {
      final saved = await call(
        job == null ? '/jobs' : '/jobs/${job['id']}',
        method: job == null ? 'POST' : 'PUT',
        body: {...body, 'currency': 'MYR'},
      ) as Map;
      // Every saved draft is checked at once; the findings show only here.
      final findings = await call('/jobs/${saved['id']}/check', method: 'POST');
      check = {'id': saved['id'], 'job': saved['title'], ...findings as Map};
      await refresh();
    });
  }

  Future<void> jobAction(Map job, String action) async {
    if (!await confirmJobAction(
      context,
      '${words(action)} job?',
      '${job['title']}',
      delete: action == 'delete',
    )) {
      return;
    }
    if (!mounted) return;
    await act(() async {
      await call(
        '/jobs/${job['id']}${action == 'delete' ? '' : '/$action'}',
        method: action == 'delete' ? 'DELETE' : 'POST',
      );
      await refresh();
    }, showDetail: true);
  }

  Widget jobList() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (jobs.isEmpty && !busy && error == null)
        FirstRun(
          title: 'No jobs yet.',
          message:
              'Post a job when your company is ready to receive applications.',
          label: 'Post a job',
          onPressed: () => context.go('/recruiter/jobs/new'),
        ),
      for (final (index, row) in jobs.indexed) ...[
        if (index > 0) const SizedBox(height: Gaps.card),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CardHeader(
                  title: '${row['title']}',
                  status: statusChip(
                    row['taken_down_at'] != null ? 'taken_down' : row['status'],
                  ),
                ),
                if (row['taken_down_at'] != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'An admin took this job down: ${row['take_down_note'] ?? 'no reason given'}. '
                    'Edit it and submit it for review again.',
                    key: Key('taken-down-${row['id']}'),
                  ),
                ],
                const SizedBox(height: 12),
                KeyFactsGrid(
                  facts: {
                    'Location': row['location'],
                    'Work mode': fieldLabel(row['work_mode']),
                    'Closing date': row['application_deadline'] == null
                        ? null
                        : displayDate(row['application_deadline']),
                  },
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    button(
                      'Applicants',
                      primary: ![
                        'draft',
                        'rejected',
                        'closed',
                      ].contains(row['status']),
                      () =>
                          context.go('/recruiter/applicants?job=${row['id']}'),
                    ),
                    if (['draft', 'rejected'].contains(row['status']))
                      button(
                        'Edit job',
                        () => editJob(row as Map),
                        enabled: ['draft', 'rejected'].contains(row['status']),
                      ),
                    if (row['status'] == 'published')
                      button(
                        'Close job',
                        () => jobAction(row as Map, 'close'),
                        enabled: row['status'] == 'published',
                      ),
                    if (row['status'] == 'draft')
                      button(
                        'Delete draft',
                        () => jobAction(row as Map, 'delete'),
                        enabled: row['status'] == 'draft',
                      ),
                    if (['draft', 'published'].contains(row['status']))
                      button(
                        'Preview talent pool',
                        () => context.go(
                          '/recruiter/talent-pool?job=${row['id']}',
                        ),
                      ),
                    if (['draft', 'rejected'].contains(row['status']))
                      button(
                        'Check draft',
                        () => act(() async {
                          final data = await call(
                            '/jobs/${row['id']}/check',
                            method: 'POST',
                          );
                          if (mounted) {
                            check = {
                              'id': row['id'],
                              'job': row['title'],
                              ...data as Map,
                            };
                          }
                        }),
                      ),
                    if (['draft', 'rejected'].contains(row['status']))
                      button(
                        'Submit for review',
                        primary: true,
                        () => jobAction(row as Map, 'submit'),
                        enabled: ['draft', 'rejected'].contains(row['status']),
                      ),
                    if (row['status'] == 'closed')
                      button(
                        'Reopen job',
                        primary: true,
                        () => jobAction(row as Map, 'reopen'),
                        enabled: row['status'] == 'closed',
                      ),
                  ],
                ),
                // Show the result under the checked job, not at the list end.
                if (check != null && check!['id'] == row['id'])
                  draftCheck(check!),
              ],
            ),
          ),
        ),
      ],
      const SizedBox(height: Gaps.card),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          button('Previous jobs', () {
            jobOffset -= 20;
            load();
          }, enabled: jobOffset > 0),
          button('Next jobs', () {
            jobOffset += 20;
            load();
          }, enabled: jobs.length == 20),
        ],
      ),
    ],
  );

  Widget draftCheck(Map result) {
    final findings = result['findings'] as List? ?? [];
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: findings.isEmpty
            ? StatusPalette.successBackground
            : StatusPalette.warningBackground,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        key: const Key('draft-check'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  findings.isEmpty
                      ? 'Draft check: no issues found'
                      : 'Draft check: ${findings.length} to look at',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: StatusPalette.strongText,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Hide check',
                icon: const Icon(Icons.close, size: 18),
                onPressed: hideCheck,
              ),
            ],
          ),
          for (final f in findings)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    f['level'] == 'fix'
                        ? Icons.error_outline
                        : Icons.info_outline,
                    size: 18,
                    color: f['level'] == 'fix'
                        ? StatusPalette.dangerText
                        : StatusPalette.warningText,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${f['text']} ${f['why']}',
                      style: const TextStyle(color: StatusPalette.strongText),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          const Text(
            'Only your company sees this. It does not publish or hide the job.',
            style: TextStyle(fontSize: 12, color: StatusPalette.strongText),
          ),
        ],
      ),
    );
  }

  int evidenceShown(Map a) => (a['skills'] as List? ?? [])
      .where(
        (skill) => [
          'verified',
          'documented',
          'self_reported',
        ].contains(skill['evidence_level']),
      )
      .length;
}
