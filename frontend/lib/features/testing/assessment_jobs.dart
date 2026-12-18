part of 'assessment_view.dart';

extension _AssessmentJobs on _AssessmentViewState {
  // Build jobs panel

  Widget _jobsPanel(bool wide) {
    final t = GlassTokens.of(context);
    final roles = (widget.entry['related_roles'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    // Only worth pointing at when there is more than one to pick from.
    final best = roles.length < 2
        ? null
        : roles.reduce(
            (a, b) => (b['score'] as int) > (a['score'] as int) ? b : a,
          );
    final openings = GlassCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Head(title: 'Jobs that match you'),
          const SizedBox(height: 14),
          Icon(Icons.work_outline, size: 32, color: t.textSub),
          const SizedBox(height: 10),
          Text(
            'Open jobs will appear here, ranked by your fit, once recruiters post roles on CareerBridge.',
            style: TextStyle(fontSize: 16, height: 1.5, color: t.text),
          ),
          const SizedBox(height: 6),
          Text(
            'Until then, the roles below show where your resume already fits.',
            style: TextStyle(fontSize: 15, color: t.textSub),
          ),
        ],
      ),
    );
    final visibility = GlassCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Head(title: 'Let recruiters find you'),
          const SizedBox(height: 8),
          Text(
            'Recruiters can invite you to apply when your skills fit their roles.',
            style: TextStyle(fontSize: 15, color: t.textSub),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: t.row,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Available after you sign in',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: t.text,
                    ),
                  ),
                ),
                const Switch(value: false, onChanged: null),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const _Label('Recruiters would see'),
          _bullet('Your skills, experience and education summary'),
          _bullet('Your fit score for their role'),
          const SizedBox(height: 10),
          const _Label('They would not see'),
          _bullet('Your name, phone, email or address, until you accept'),
          _bullet('Your resume file'),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PairRow(
          wide: wide,
          left: openings,
          right: visibility,
          leftFlex: 3,
          rightFlex: 2,
        ),
        const SizedBox(height: 20),
        GlassCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Head(
                title: 'Other roles to consider',
                trailing: 'Your fit at ${_levelNames[widget.entry['level']]}',
              ),
              const SizedBox(height: 14),
              if (roles.isEmpty)
                Text(
                  'No related roles to compare yet.',
                  style: TextStyle(fontSize: 15, color: t.textSub),
                ),
              _Columns(
                wide: wide,
                gap: 12,
                children: [
                  for (final r in roles)
                    _glowIf(
                      r == best,
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: t.cardEdge),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${r['title']}',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: t.text,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                CountUp(
                                  '${r['score']}%',
                                  style: TextStyle(
                                    fontSize: 26,
                                    fontWeight: FontWeight.w700,
                                    color: t.text,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                _Pill(
                                  '${r['label']}',
                                  _Band.of(r['score'] as int, t).color,
                                ),
                              ],
                            ),
                            if ((r['to_add'] as List).isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                'To grow: ${(r['to_add'] as List).join(', ')}',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: t.textSub,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _glowIf(bool on, Widget child) =>
      on ? GlowBorder(radius: 12, child: child) : child;
}
