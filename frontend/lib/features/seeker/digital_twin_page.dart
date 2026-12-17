import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/glass_tokens.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/page_parts.dart';
import '../testing/testing_api.dart';
import 'fathiyah_parts.dart';
import 'seeker_api.dart';

final _coverageProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>(
      (ref, role) async =>
          await ref
                  .watch(seekerApiProvider)
                  .request('/twin/${Uri.encodeComponent(role)}')
              as Map<String, dynamic>,
      retry: (_, _) => null,
    );

class DigitalTwinPage extends ConsumerStatefulWidget {
  const DigitalTwinPage({super.key});

  @override
  ConsumerState<DigitalTwinPage> createState() => _DigitalTwinPageState();
}

class _DigitalTwinPageState extends ConsumerState<DigitalTwinPage> {
  String? selected;

  Widget skills(String title, List<String> items, {required bool matched}) =>
      FathiyahCard(
        title: title,
        children: [
          FathiyahMuted(
            matched
                ? 'These skills currently match your target career.'
                : 'Focus on these skills to prepare for your target career.',
          ),
          if (items.isEmpty)
            FathiyahMuted(
              matched
                  ? 'No matching skills in your saved profile.'
                  : 'No missing skills listed.',
            ),
          Wrap(
            spacing: SeekerColors.smallGap,
            runSpacing: SeekerColors.smallGap,
            children: [
              for (final name in items)
                seekerTag(
                  name,
                  matched ? SeekerColors.green : SeekerColors.amber,
                  matched ? SeekerColors.greenFill : SeekerColors.amberFill,
                ),
            ],
          ),
        ],
      );

  List<Widget> coverage(String role, Map<String, dynamic> data) {
    final matched = (data['matched'] as List).cast<String>();
    final missing = (data['missing'] as List).cast<String>();
    final total = matched.length + missing.length;
    final progress = total == 0 ? 0.0 : matched.length / total;
    final suggestions = missing.take(4).toList();
    return [
      FathiyahCard(
        title: 'Your Skill Coverage',
        children: [
          Container(
            color: GlassTokens.of(context).selected,
            padding: const EdgeInsets.all(SeekerColors.padding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const FathiyahMuted('Current Skill Coverage'),
                CountUp(
                  '${(progress * 100).round()}%',
                  style: TextStyle(
                    color: GlassTokens.of(context).ink,
                    fontSize: 42,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                FathiyahMuted(
                  '${matched.length} out of $total required skills',
                ),
              ],
            ),
          ),
          RepaintBoundary(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: progress),
              duration: motionTime(context, 900),
              curve: Curves.easeOutCubic,
              builder: (_, v, _) => LinearProgressIndicator(
                value: v,
                color: GlassTokens.of(context).ink,
                backgroundColor: GlassTokens.of(context).cardEdge,
                minHeight: SeekerColors.smallGap,
                borderRadius: BorderRadius.circular(SeekerColors.radius),
              ),
            ),
          ),
          const FathiyahMuted(
            "Coverage compares your saved skills with the selected job's required skills.",
          ),
        ],
      ),
      LayoutBuilder(
        builder: (context, constraints) {
          final cards = [
            skills('Skills You Have', matched, matched: true),
            skills('Skills to Improve', missing, matched: false),
          ];
          return constraints.maxWidth < 560
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: SeekerColors.gap,
                  children: cards,
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: SeekerColors.gap,
                  children: [for (final card in cards) Expanded(child: card)],
                );
        },
      ),
      FathiyahCard(
        title: 'Recommended Learning Roadmap',
        children: [
          if (suggestions.isEmpty)
            const FathiyahMuted(
              'There are no additional learning steps to suggest for this job.',
            ),
          for (final name in suggestions)
            Container(
              padding: const EdgeInsets.only(left: SeekerColors.inset),
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(
                    color: GlassTokens.of(context).ink,
                    width: 3,
                  ),
                ),
              ),
              child: Text('Learn $name basics'),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              onPressed: () => context.go(
                Uri(
                  path: '/seeker/analyse',
                  queryParameters: {'role': role},
                ).toString(),
              ),
              child: const Text('Start a plan'),
            ),
          ),
        ],
      ),
      FathiyahCard(
        title: 'Career Recommendation',
        children: [
          Container(
            padding: const EdgeInsets.all(SeekerColors.inset),
            color: GlassTokens.of(context).row,
            child: Text(
              total == 0
                  ? 'This target job has no listed skill requirements yet.'
                  : 'Your saved profile covers ${matched.length} of $total required skills. '
                        '${missing.isEmpty ? 'Keep your profile current with examples of how you use these skills.' : 'Start by practising ${missing.take(2).join(' and ')}.'}',
            ),
          ),
          const FathiyahMuted('Prepared automatically'),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => FathiyahFrame(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeekerColors.gap,
      children: [
        const PageHeader(
          kicker: '',
          title: 'Career Digital Twin',
          subtitle: 'Explore your skills and discover what you need to learn for your target career.',
        ),
        ...ref
            .watch(catalogProvider)
            .when(
              loading: () => [const LinearProgressIndicator()],
              error: (_, _) => [
                TextButton(
                  onPressed: () => ref.invalidate(catalogProvider),
                  child: const Text('Target jobs are unavailable. Try again'),
                ),
              ],
              data: (catalog) {
                final roles = catalog.fields
                    .expand((field) => field.roles)
                    .toList();
                if (roles.isEmpty) {
                  return [
                    const FathiyahMuted('No target jobs are available yet.'),
                  ];
                }
                final plans = ref.watch(missionsProvider);
                final profile = ref.watch(profileProvider);
                final latest = plans.value?.whereType<Map>().firstOrNull;
                final target = latest?['target_role'] as String?;
                final targetTitle = target?.trim().toLowerCase();
                final plannedRole = roles
                    .where(
                      (item) =>
                          item.id == target ||
                          item.title.toLowerCase() == targetTitle,
                    )
                    .firstOrNull;
                final headline = (profile.value?['headline'] as String?)
                    ?.trim()
                    .toLowerCase();
                final profileRole = roles
                    .where((item) => item.title.toLowerCase() == headline)
                    .firstOrNull;
                final role = roles.any((item) => item.id == selected)
                    ? selected
                    : plannedRole?.id ??
                          (plans.isLoading ? null : profileRole?.id);
                return [
                  FathiyahCard(
                    title: 'Select Your Target Job',
                    children: [
                      const FathiyahMuted(
                        'Choose a career to see how your current skills match its requirements.',
                      ),
                      DropdownButtonFormField<String>(
                        key: ValueKey(role),
                        initialValue: role,
                        hint: const Text('Choose a target job'),
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Target Job',
                        ),
                        items: [
                          for (final item in roles)
                            DropdownMenuItem(
                              value: item.id,
                              child: Text(item.title),
                            ),
                        ],
                        onChanged: (value) => setState(() => selected = value),
                      ),
                    ],
                  ),
                  if (role != null)
                    ...ref
                        .watch(_coverageProvider(role))
                        .when(
                          loading: () => [const LinearProgressIndicator()],
                          error: (_, _) => [
                            TextButton(
                              onPressed: () =>
                                  ref.invalidate(_coverageProvider(role)),
                              child: const Text(
                                'Skill coverage is unavailable. Try again',
                              ),
                            ),
                          ],
                          data: (data) => coverage(role, data),
                        ),
                ];
              },
            ),
      ],
    ),
  );
}
