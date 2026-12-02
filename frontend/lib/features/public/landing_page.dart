import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/widgets/redesign_parts.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/glass_tokens.dart';
import '../auth/session.dart';
import '../testing/skill_comparison.dart';
import 'public_frame.dart';

class LandingPage extends ConsumerWidget {
  const LandingPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final t = GlassTokens.of(context);

    final hero = GlassPanel(
      padding: const EdgeInsets.all(36),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'See which skills stand between your resume and the job.',
            style: theme.textTheme.displaySmall?.copyWith(
              color: t.text,
              fontSize: 42,
              height: 1.08,
              letterSpacing: -1,
            ),
          ),
          const SizedBox(height: 14),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Text(
              'Upload your resume, pick the job you want, and get the gap skill by skill, measured against real Malaysian job ads.',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: t.textSub,
                fontSize: 17,
              ),
            ),
          ),
          const SizedBox(height: 24),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton(
                onPressed: () => context.go('/login'),
                child: const Text('Check my resume'),
              ),
              OutlinedButton(
                onPressed: () => context.go('/jobs'),
                child: const Text('Browse jobs'),
              ),
              if (kDebugMode)
                OutlinedButton.icon(
                  key: const Key('testing-mode'),
                  icon: const Icon(Icons.science_outlined, size: 18),
                  onPressed: () {
                    // Testing mode: the Job Seeker area without login; results go to the local logbook.
                    ref
                        .read(sessionProvider.notifier)
                        .previewAs(UserRole.jobSeeker);
                    context.go('/seeker/analyse');
                  },
                  label: const Text('Testing mode'),
                ),
            ],
          ),
        ],
      ),
    );

    return PublicFrame(
      panel: false,
      centerContent: true,
      maxWidth: 1240,
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 980) {
            return Column(
              children: [
                hero,
                const SizedBox(height: 20),
                const _SampleResult(),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(flex: 5, child: hero),
              const SizedBox(width: 24),
              const Expanded(flex: 7, child: _SampleResult()),
            ],
          );
        },
      ),
    );
  }
}

class _SampleResult extends StatelessWidget {
  const _SampleResult();

  static const _rows = [
    ('JavaScript', 71, 'work', 'Used at work'),
    ('HTML', 64, 'work', 'Used at work'),
    ('SQL', 58, null, 'Not shown'),
    ('React', 44, 'listed', 'Listed only'),
    ('Git', 39, null, 'Not shown'),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final tokens = GlassTokens.of(context);
    return GlassPanel(
      padding: SkillGapTokens.cellPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: SkillGapTokens.sectionGap,
        children: [
          Wrap(
            spacing: SkillGapTokens.gap,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Junior Web Developer',
                style: theme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              const StatusChip(label: 'Example'),
              const Text('57 of 100, partial match'),
            ],
          ),
          Table(
            columnWidths: const {0: FlexColumnWidth(3), 1: FlexColumnWidth(2)},
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            border: TableBorder(
              horizontalInside: BorderSide(color: tokens.cardEdge),
            ),
            children: [
              TableRow(
                children: [
                  for (final title in ['The job asks for', 'Your resume shows'])
                    Padding(
                      padding: SkillGapTokens.compactPadding,
                      child: Text(title, style: theme.titleSmall),
                    ),
                ],
              ),
              for (final (name, share, found, status) in _rows)
                TableRow(
                  children: [
                    Padding(
                      padding: SkillGapTokens.compactPadding,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: SkillGapTokens.gap,
                        children: [
                          Wrap(
                            spacing: SkillGapTokens.gap,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(name),
                              Text(
                                '$share% of ads',
                                style: TextStyle(color: tokens.textSub),
                              ),
                            ],
                          ),
                          SkillDemandBar(share: share),
                        ],
                      ),
                    ),
                    Padding(
                      padding: SkillGapTokens.compactPadding,
                      child: SkillProofSlot(
                        found: found,
                        compact: true,
                        child: Text(status),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SkillProofSlot(
            found: 'work',
            child: Row(
              spacing: SkillGapTokens.gap,
              children: [
                Expanded(
                  child: Text('Learn next: SQL, asked in 58% of these ads.'),
                ),
                Text(
                  '+6 points',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
