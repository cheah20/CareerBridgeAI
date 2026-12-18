part of 'assessment_view.dart';

extension _AssessmentDetails on _AssessmentViewState {
  // Build details panel

  Widget _detailsPanel(bool wide) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PairRow(wide: wide, left: _experienceCard(), right: _educationCard()),
        const SizedBox(height: 20),
        _PairRow(
          wide: wide,
          left: _progressCard(),
          right: _moreCard(),
          stretch: false,
        ),
      ],
    );
  }

  Widget _experienceCard() {
    final t = GlassTokens.of(context);
    final p = widget.entry['profile'] as Map<String, dynamic>?;
    final years = _saved['relevant_years'] as num?;
    final jobs = (p?['experience'] as List? ?? const []).cast<Map>();
    return GlassCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Head(
            title: 'Experience',
            big: years == null
                ? null
                : '${years.toStringAsFixed(years % 1 == 0 ? 0 : 1)} yrs related',
          ),
          const SizedBox(height: 14),
          if (jobs.isEmpty)
            Text(
              'No work history was found.',
              style: TextStyle(fontSize: 15, color: t.textSub),
            ),
          for (final j in jobs)
            _TimelineItem(
              title: '${j['title']}',
              detail: [
                if (j['organisation'] != null) '${j['organisation']}',
                '${j['start'] ?? '?'} – ${j['end'] ?? '?'}',
                '${j['type']}',
              ].join(', '),
              faded: j['type'] == 'internship' || j['type'] == 'part-time',
            ),
          for (final r
              in (_saved['parts']?['experience']?['reasons'] as List? ??
                  const []))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '$r',
                style: TextStyle(fontSize: 14, color: t.textSub),
              ),
            ),
        ],
      ),
    );
  }

  Widget _educationCard() {
    final t = GlassTokens.of(context);
    final p = widget.entry['profile'] as Map<String, dynamic>?;
    final edu = (p?['education'] as List? ?? const []).cast<Map>();
    final certs = (p?['certifications'] as List? ?? const [])
        .map((e) => '$e')
        .toList();
    final langs = (p?['languages'] as List? ?? const [])
        .map((e) => '$e')
        .toList();
    return GlassCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Head(
            title: 'Education',
            big: edu.isEmpty ? null : '${edu.first['level']}',
          ),
          const SizedBox(height: 14),
          if (edu.isEmpty)
            Text(
              'No education was found.',
              style: TextStyle(fontSize: 15, color: t.textSub),
            ),
          for (final e in edu)
            _TimelineItem(
              title: [
                e['level'],
                if (e['field'] != null) e['field'],
              ].join(', '),
              detail:
                  '${e['institution'] ?? 'Institution not stated'}${e['end_year'] != null ? ', ${e['end_year']}' : ''}',
            ),
          if (certs.isNotEmpty)
            Text(
              'Certifications: ${certs.join(', ')}',
              style: TextStyle(fontSize: 15, color: t.textSub),
            ),
          if (langs.isNotEmpty)
            Text(
              'Languages: ${langs.join(', ')}',
              style: TextStyle(fontSize: 15, color: t.textSub),
            ),
          for (final r
              in (_saved['parts']?['education']?['reasons'] as List? ??
                  const []))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '$r',
                style: TextStyle(fontSize: 14, color: t.textSub),
              ),
            ),
        ],
      ),
    );
  }

  Widget _progressCard() {
    final t = GlassTokens.of(context);
    final role = (widget.entry['role'] as Map)['title'];
    final name = (widget.entry['file'] as Map)['name'];
    final history = ref
        .watch(logbookProvider)
        .maybeWhen(
          data: (rows) =>
              rows
                  .where((r) => r['file_name'] == name && r['role'] == role)
                  .map(
                    (r) =>
                        (when: '${r['created_at']}', score: r['score'] as int),
                  )
                  .toList()
                ..sort((a, b) => a.when.compareTo(b.when)),
          orElse: () => <({String when, int score})>[],
        );
    final points = history.length > 6
        ? history.sublist(history.length - 6)
        : history;
    return GlassCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Head(title: 'Your progress'),
          const SizedBox(height: 6),
          Text(
            'Your score each time you analyse this resume for $role.',
            style: TextStyle(fontSize: 15, color: t.textSub),
          ),
          const SizedBox(height: 12),
          if (points.length < 2)
            Text(
              'Analyse an updated version of this resume later to see your progress here.',
              style: TextStyle(fontSize: 15, color: t.textSub),
            )
          else
            SizedBox(
              height: 180,
              child: CustomPaint(
                painter: _HistoryPainter(
                  scores: [for (final p in points) p.score],
                  labels: [
                    for (final p in points)
                      p.when.length >= 10 ? p.when.substring(5, 10) : p.when,
                  ],
                  preview: _isPreview ? _shown['score'] as int : null,
                  tokens: t,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _moreCard() {
    final t = GlassTokens.of(context);
    final advice = widget.entry['advice'] as Map<String, dynamic>?;
    final directions = (widget.entry['directions'] as Map)['items'] as List;
    final file = widget.entry['file'] as Map<String, dynamic>;
    final uncertain =
        ((widget.entry['profile'] as Map?)?['uncertain'] as List? ?? const [])
            .map((e) => '$e')
            .toList();
    final timings = widget.entry['timings'] as Map?;
    final total = (timings ?? const {}).values.fold<num>(
      0,
      (a, b) => a + (b as num),
    );
    List<String> list(String key, String Function(dynamic) fmt) => [
      for (final x in (advice?[key] as List? ?? const [])) fmt(x),
    ];
    final questions = list(
      'interview_questions',
      (q) => '${q['question']} Tip: ${q['tip']}',
    );
    final tips = list('resume_tips', (x) => '$x');
    final roadmap = list(
      'roadmap',
      (s) => '${s['step']}. ${s['focus']} (${s['weeks']} weeks)',
    );

    Widget section(String title, List<String> lines, {Key? key}) => Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        key: key,
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 10),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        title: Text(
          title,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: t.text,
          ),
        ),
        children: [for (final l in lines) _bullet(l)],
      ),
    );

    return GlassCard(
      padding: const EdgeInsets.all(24),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Head(title: 'More detail'),
            const SizedBox(height: 10),
            if (directions.isNotEmpty)
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: 'Your resume as a whole reads most like ',
                      style: TextStyle(fontSize: 15, color: t.textSub),
                    ),
                    TextSpan(
                      text: '${directions.first['name']}',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: t.text,
                      ),
                    ),
                    TextSpan(
                      text:
                          ' (${((directions.first['probability'] as num) * 100).round()}%). This looks at the whole resume, so it can differ from this role\'s score.',
                      style: TextStyle(fontSize: 15, color: t.textSub),
                    ),
                  ],
                ),
              ),
            if (questions.isNotEmpty)
              section('Practice interview questions', questions),
            if (tips.isNotEmpty) section('Optional resume tips', tips),
            if (roadmap.isNotEmpty) section('Your roadmap', roadmap),
            if (uncertain.isNotEmpty)
              section('Things we were not sure about', uncertain),
            section('How we read your file', [
              '${file['name']}, ${file['method']}, ${file['pages']} page(s), ${file['words']} words'
                  '${timings == null ? '' : ', ${(total / 1000).toStringAsFixed(1)} s'}',
            ]),
            Theme(
              data: Theme.of(context)
                  .copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(
                  'Text the AI read (personal details removed)',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: t.text,
                  ),
                ),
                children: [
                  Container(
                    constraints: const BoxConstraints(maxHeight: 360),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: t.row,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        '${widget.entry['clean_markdown'] ?? ''}',
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.5,
                          color: t.textSub,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
