part of 'assessment_view.dart';

extension _AssessmentSkills on _AssessmentViewState {
  // Build skills panel

  Widget _skillsPanel() {
    if (_saved['skills_detail'] == null) {
      return const GlassCard(
        child: Text('This job title has no skill list yet.'),
      );
    }
    final missing = _skills.where((skill) => skill['found'] == null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SkillComparison(
          key: ValueKey(widget.entry['id']),
          skills: _skills,
          onPlan: _scrollToCoach,
        ),
        if (missing.isNotEmpty)
          ExpansionTile(
            title: const Text('Preview skills you already know'),
            children: [
              for (final skill in missing)
                CheckboxListTile(
                  key: Key("have-${skill['name']}"),
                  title: Text("${skill['name']}"),
                  subtitle: const Text('I have this'),
                  value: _ticked.contains(skill['name']),
                  onChanged: (value) =>
                      _toggleSkill(skill['name'] as String, value ?? false),
                ),
            ],
          ),
      ],
    );
  }
}
