part of 'recruiter_workspace.dart';

const _bands = {
  'all': 'All scores',
  '80': '80% and above',
  '60': '60% to 79%',
  'below': 'Below 60%',
};
const _levels = {
  'all': 'All levels',
  'diploma': 'Diploma or below',
  'bachelor': "Bachelor's degree",
  'postgraduate': "Master's or PhD",
};
const _experiences = {
  'all': 'All experience',
  'fresh': 'Fresh graduate',
  'few': '1 to 2 years',
  'many': '3+ years',
};

extension _RecruiterApplicants on _RecruiterState {
  // Arrival order unless the recruiter sorts by match score.
  List shownApplicants() {
    final rows = arrivals
        .where((a) => status == null || a['status'] == status)
        .toList();
    if (widget.page != 'applicants') return rows;
    rows.retainWhere(_passes);
    // List.sort is not stable, so the index keeps ties in arrival order.
    final indexed = [for (var i = 0; i < rows.length; i++) (i, rows[i])];
    indexed.sort((x, y) {
      final byScore = ((y.$2['match'] as int?) ?? -1).compareTo(
        (x.$2['match'] as int?) ?? -1,
      );
      final order = sort == 'match' ? byScore : 0;
      return order != 0 ? order : x.$1.compareTo(y.$1);
    });
    return [for (final (_, row) in indexed) row];
  }

  bool _passes(dynamic a) {
    final score = a['match'] as int?;
    final years = (a['years_experience'] as num?)?.toDouble();
    final known = {
      for (final s in [
        ...(a['profile_skills'] as List? ?? []),
        for (final s in a['skills'] as List? ?? [])
          if (s['evidence_level'] != 'missing') s['skill'],
      ])
        '$s'.toLowerCase(),
    };
    return switch (band) {
          'all' => true,
          '80' => score != null && score >= 80,
          '60' => score != null && score >= 60 && score < 80,
          _ => score != null && score < 60,
        } &&
        (education == 'all' || a['education'] == education) &&
        // No dated work found counts as a fresh graduate.
        switch (experience) {
          'all' => true,
          'fresh' => (years ?? 0) < 1,
          'few' => years != null && years >= 1 && years < 3,
          _ => years != null && years >= 3,
        } &&
        [
          for (final w in skillWords.split(','))
            if (w.trim().isNotEmpty) w.trim().toLowerCase(),
        ].every((w) => known.any((s) => s.contains(w)));
  }

  bool get _compact => ScreenSize.of(context).isCompact;

  Widget filterChoice(
    String label,
    String value,
    Map<String, String> options,
    void Function(String) onPick,
  ) => SizedBox(
    width: _compact ? double.infinity : 190,
    child: DropdownButtonFormField<String>(
      key: ValueKey('$label-$value'),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final e in options.entries)
          DropdownMenuItem(value: e.key, child: Text(e.value)),
      ],
      onChanged: (v) {
        if (v != null) onPick(v);
      },
    ),
  );

  Widget applicantFilters() => GlassCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const CardHeader(title: 'Filter applicants'),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            filterChoice(
              'AI match',
              band,
              _bands,
              (v) => _refilter(() => band = v),
            ),
            filterChoice(
              'Education',
              education,
              _levels,
              (v) => _refilter(() => education = v),
            ),
            filterChoice(
              'Experience',
              experience,
              _experiences,
              (v) => _refilter(() => experience = v),
            ),
            SizedBox(
              width: _compact ? double.infinity : 220,
              child: TextField(
                controller: skillField,
                decoration: const InputDecoration(
                  labelText: 'Key skill keyword',
                  hintText: 'e.g. SQL, Dart',
                ),
                onChanged: (v) => _refilter(() => skillWords = v),
              ),
            ),
            OutlinedButton(
              onPressed: () {
                skillField.clear();
                _refilter(() {
                  band = education = experience = 'all';
                  skillWords = '';
                });
              },
              child: const Text('Reset filters'),
            ),
          ],
        ),
      ],
    ),
  );

  Widget applicantList() {
    final filtered = shownApplicants().length;
    final selected = selectedApplicant;
    final ranked = widget.page == 'applicants';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        Align(
          alignment: Alignment.centerRight,
          child: SizedBox(
            width: _compact ? double.infinity : 320,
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
                      ? GlassTokens.of(context).focusCard
                      : GlassTokens.of(context).card,
                  foregroundColor: status == stage
                      ? GlassTokens.of(context).focusText
                      : GlassTokens.of(context).text,
                ),
                onPressed: busy
                    ? null
                    : () => _refilter(() {
                        status = stage;
                        offset = 0;
                      }),
                child: Text(
                  '${stage == null ? 'All' : fieldLabel(stage)} ${stage == null ? arrivals.length : arrivals.where((a) => a['status'] == stage).length}',
                ),
              ),
          ],
        ),
        if (ranked) ...[
          const SizedBox(height: 16),
          applicantFilters(),
        ],
        const SizedBox(height: 20),
        if (ranked)
          Wrap(
            spacing: 16,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                sort == 'match'
                    ? 'Sorted by AI match. The score helps; you decide.'
                    : 'Arrival order. Nothing is ranked unless you sort by AI match.',
              ),
              PillTabs<String>(
                tabs: const {
                  'arrival': 'Arrival order',
                  'match': 'Sort by AI match',
                },
                value: sort,
                onChanged: (v) => _refilter(() {
                  sort = v;
                  offset = 0;
                }),
              ),
              PillTabs<bool>(
                key: const Key('applicants-view'),
                tabs: const {false: 'List', true: 'Board'},
                value: boardView,
                onChanged: setBoardView,
              ),
              button('Export CSV', exportApplicants),
            ],
          )
        else
          const Text(
            'Open an application to review or schedule an interview. Saving a schedule does not send an invitation.',
          ),
        const SizedBox(height: 16),
        if (boardView && ranked)
          ApplicantBoard(
            rows: [for (final a in shownApplicants()) a as Map],
            onOpen: (a) => context.go('/recruiter/applicants/${a['id']}'),
            onMove: (a, next) => moveApplication('${a['id']}', next),
          )
        // An empty table next to an empty preview reads as broken.
        else if (!busy && applicants.isEmpty && error == null)
          const JobEmptyState(
            title: 'No applicants for this selection.',
            message:
                'Choose another job, status or filter, or return when someone applies.',
          )
        else
          TwoPane(
            mainFlex: ranked ? 8 : 7,
            sideFlex: 3,
            main: ReviewDataTable(
              columnSpacing: 8,
              headings: [
                'Applicant',
                'Applied',
                'Stage',
                if (!ranked) 'Interview date' else ...['AI match', 'Skill evidence'],
              ],
              total: filtered,
              start: offset,
              onPrevious: !busy && offset > 0
                  ? () => _refilter(() => offset -= 6)
                  : null,
              onNext: !busy && offset + applicants.length < filtered
                  ? () => _refilter(() => offset += 6)
                  : null,
              rows: [
                for (final a in applicants)
                  [
                    SizedBox(
                      // A phone shows the name on its own line, so no cap there.
                      width: _compact ? null : (ranked ? 104 : 144),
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
                    if (!ranked)
                      SizedBox(
                        width: 144,
                        child: Text(
                          a['interview_at'] == null
                              ? 'Not scheduled'
                              : displayDate(a['interview_at']),
                        ),
                      )
                    else ...[
                      SizedBox(
                        width: _compact ? null : 64,
                        child: Text(matchLabel(a as Map)),
                      ),
                      SizedBox(
                        width: _compact ? null : 112,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${evidenceShown(a)} of ${(a['skills'] as List? ?? []).length} skills shown',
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
                        if (ranked) ...[
                          const SizedBox(height: 8),
                          Text(matchLabel(selected)),
                        ],
                        const SizedBox(height: 12),
                        for (final skill in selected['skills'] as List? ?? [])
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  '• ${skill['skill']}: ${fieldLabel('${skill['evidence_level']}')}',
                                ),
                                if (skill['related'] is Map)
                                  CloseMatchNote(
                                    related: skill['related'],
                                    short: true,
                                  ),
                              ],
                            ),
                          ),
                        Text('Applied ${displayDate(selected['applied_at'])}'),
                        if (!ranked && selected['interview_at'] != null) ...[
                          const SizedBox(height: 12),
                          recordText(selected, [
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
        if (boardView && ranked && !busy && applicants.isEmpty && error == null)
          const JobEmptyState(
            title: 'No applicants for this selection.',
            message:
                'Choose another job, status or filter, or return when someone applies.',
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

  String matchLabel(Map a) =>
      a['match'] == null ? 'AI Match not available' : 'AI Match ${a['match']}%';
}
