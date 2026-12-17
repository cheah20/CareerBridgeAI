import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/glass_tokens.dart';
import '../jobs/job_widgets.dart' show displayDate;
import '../../core/widgets/page_parts.dart';
import 'fathiyah_parts.dart';
import 'seeker_api.dart';

class MissionPage extends ConsumerStatefulWidget {
  const MissionPage({super.key, this.interview = false});
  final bool interview;

  @override
  ConsumerState<MissionPage> createState() => _MissionPageState();
}

class _MissionPageState extends ConsumerState<MissionPage> {
  final practiceSection = GlobalKey();
  final roadmap = GlobalKey();
  bool positioned = false;
  bool busy = false;
  String? message;

  Future<void> done(String path, Map<String, dynamic> body) async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await ref
          .read(seekerApiProvider)
          .request(path, method: 'POST', body: body);
    } catch (error) {
      if (mounted) setState(() => message = '$error');
    }
    if (!mounted) return;
    ref.invalidate(missionsProvider);
    setState(() => busy = false);
  }

  List<Widget> practice(Map mission) {
    final pack = mission['practice'] as Map?;
    if (pack?['state'] != 'ready') {
      return [
        const FathiyahMuted('Your practice questions are being prepared.'),
      ];
    }
    final skills = pack!['skills'] as List;
    if (skills.isEmpty) {
      return [const FathiyahMuted('No practice questions for this plan yet.')];
    }
    return [
      FathiyahMuted(
        pack['receipt']?['model_used'] == true
            ? 'AI-assisted preparation'
            : 'Prepared automatically',
      ),
      for (final skill in skills) ...[
        for (final question in skill['questions'] as List)
          _PracticeQuestion(
            question: '$question',
            tip: (skill['tip'] ?? skill['exercise']) as String?,
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed:
                busy ||
                    skill['practised_at'] != null ||
                    mission['status'] != 'active'
                ? null
                : () => done(
                    '/agents/missions/${mission['id']}/practice/${Uri.encodeComponent(skill['skill'] as String)}/done',
                    {},
                  ),
            child: Text(
              skill['practised_at'] != null ? 'Practised' : 'Mark practised',
            ),
          ),
        ),
      ],
    ];
  }

  DateTime? week(Map step) {
    final date = DateTime.tryParse('${step['due']}');
    if (date == null) return null;
    return DateTime.utc(date.year, date.month, date.day - date.weekday + 1);
  }

  List<Widget> planSteps(Map mission) {
    final steps = (mission['steps'] as List).cast<Map>();
    final completed = steps.where((step) => step['status'] == 'done').length;
    final weeks = steps.map(week).nonNulls.toSet().toList()..sort();
    return [
      Text(
        '${mission['goal']}',
        style: Theme.of(context).textTheme.sectionHeading,
      ),
      if (weeks.length < 2)
        for (final step in steps) stepTile(mission, step)
      else ...[
        for (final start in weeks) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: seekerTag(
              'Week ${start.difference(weeks.first).inDays ~/ 7 + 1}',
              SeekerColors.accent,
              SeekerColors.blueFill,
            ),
          ),
          for (final step in steps.where((step) => week(step) == start))
            stepTile(mission, step),
        ],
        if (steps.any((step) => week(step) == null)) ...[
          const FathiyahMuted('Steps without a due date'),
          for (final step in steps.where((step) => week(step) == null))
            stepTile(mission, step),
        ],
      ],
      FathiyahMuted('$completed of ${steps.length} steps completed'),
      LinearProgressIndicator(
        value: steps.isEmpty ? 0 : completed / steps.length,
        backgroundColor: GlassTokens.of(context).cardEdge,
      ),
    ];
  }

  Widget stepTile(Map mission, Map step) {
    final complete = step['status'] == 'done';
    return Material(
      color: Colors.transparent,
      child: CheckboxListTile(
        controlAffinity: ListTileControlAffinity.leading,
        contentPadding: EdgeInsets.zero,
        value: complete,
        title: Text('${step['task']}'),
        subtitle: Text(
          step['due'] == null ? 'No date' : 'Due: ${displayDate(step['due'])}',
        ),
        onChanged: busy || complete || mission['status'] != 'active'
            ? null
            : (_) => done(
                '/missions/${mission['id']}/steps/${step['n']}/done',
                {'version': mission['steps_version']},
              ),
      ),
    );
  }

  Widget plans(List<dynamic> rows) {
    if (rows.isEmpty) {
      return FathiyahCard(
        title: 'Confirm a plan with your coach to get started.',
        children: [
          const FathiyahMuted('Your confirmed plans appear here.'),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              onPressed: () => context.go('/seeker/analyse'),
              child: const Text('Resume analysis'),
            ),
          ),
        ],
      );
    }
    if (!positioned) {
      positioned = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final section =
            (widget.interview ? practiceSection : roadmap).currentContext;
        if (section != null) Scrollable.ensureVisible(section, alignment: 0.15);
      });
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeekerColors.gap,
      children: [
        FathiyahCard(
          title: 'Interview Practice Questions',
          children: [
            FathiyahMuted(
              'Practise these questions and use the tips to prepare your answers.',
              key: practiceSection,
            ),
            for (final mission in rows.cast<Map>()) ...[
              Text(
                '${mission['goal']}',
                style: Theme.of(context).textTheme.sectionHeading,
              ),
              ...practice(mission),
            ],
          ],
        ),
        FathiyahCard(
          title: 'Your Learning Roadmap',
          children: [
            FathiyahMuted(
              'Follow the steps you chose in your confirmed plans.',
              key: roadmap,
            ),
            for (final mission in rows.cast<Map>()) ...planSteps(mission),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => FathiyahFrame(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeekerColors.gap,
      children: [
        PageHeader(
          kicker: '',
          title: 'Interview Practice & Roadmap',
          subtitle: 'Prepare for your next interview and improve your skills with a step-by-step learning roadmap.',
          trailing: OutlinedButton(
            onPressed: busy ? null : () => ref.invalidate(missionsProvider),
            child: const Text('Refresh'),
          ),
        ),
        if (message != null) Text(message!),
        ref
            .watch(missionsProvider)
            .when(
              loading: () => const LinearProgressIndicator(),
              error: (error, _) => Column(
                children: [
                  Text('$error'),
                  TextButton(
                    onPressed: () => ref.invalidate(missionsProvider),
                    child: const Text('Try again'),
                  ),
                ],
              ),
              data: plans,
            ),
      ],
    ),
  );
}

class _PracticeQuestion extends StatefulWidget {
  const _PracticeQuestion({required this.question, required this.tip});
  final String question;
  final String? tip;

  @override
  State<_PracticeQuestion> createState() => _PracticeQuestionState();
}

class _PracticeQuestionState extends State<_PracticeQuestion> {
  bool show = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Divider(),
      Text(widget.question),
      if (widget.tip != null) ...[
        TextButton(
          onPressed: () => setState(() => show = !show),
          child: Text(show ? 'Hide Interview Tip' : 'Show Interview Tip'),
        ),
        if (show) FathiyahMuted(widget.tip!),
      ],
    ],
  );
}
