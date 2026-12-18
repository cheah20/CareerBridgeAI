part of 'assessment_view.dart';

extension _AssessmentOverview on _AssessmentViewState {
  // Build overview panel

  Widget _overview(bool wide) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PairRow(wide: wide, left: _nextSteps(), right: _rolesCard(limit: 3)),
        const SizedBox(height: 20),
        _coachCard(),
      ],
    );
  }

  List<({String title, String detail})> _steps() {
    final advice = widget.entry['advice'] as Map<String, dynamic>?;
    final fromAi = (advice?['next_skills'] as List? ?? const []).cast<Map>();
    if (fromAi.isNotEmpty) {
      return [
        for (final s in fromAi.take(3))
          (title: 'Build ${s['skill']}', detail: '${s['how']}'),
      ];
    }
    final missing = _skills.where((s) => s['found'] == null).toList()
      ..sort(
        (a, b) =>
            ((b['gain'] as num?) ?? 0).compareTo((a['gain'] as num?) ?? 0),
      );
    final steps = [
      for (final s in missing.take(3))
        (
          title: 'Show ${s['name']} on your resume',
          detail:
              'If you already use it, name it in your skills and in one job line'
              '${s['gain'] != null && (s['gain'] as num) > 0 ? ' (+${s['gain']} points)' : ''}. If not, it is a good skill to learn next.',
        ),
    ];
    return steps.isEmpty
        ? [
            (
              title: 'Keep your resume up to date',
              detail: 'You already show every skill on this role\'s list.',
            ),
          ]
        : steps;
  }
}
