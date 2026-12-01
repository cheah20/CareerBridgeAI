import 'dart:math' as math;

import '../../app/theme/status_palette.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/glass_tokens.dart';
import '../../core/widgets/glass.dart';
import 'profile_editor.dart';
import 'skill_comparison.dart';
import 'testing_api.dart';

part 'assessment_overview.dart';
part 'assessment_skills.dart';
part 'assessment_jobs.dart';
part 'assessment_details.dart';
part 'assessment_pieces.dart';

/// Result page: score banner on top, then Overview, Skills, Jobs, Details and Edit details tabs.
class AssessmentView extends ConsumerStatefulWidget {
  const AssessmentView({
    super.key,
    required this.entry,
    this.adviceLoading = false,
    this.onRequestAdvice,
    this.onEntryChanged,
    this.onPlan,
    this.showSkillsFirst = false,
  });

  final Map<String, dynamic> entry;
  final bool adviceLoading;
  final VoidCallback? onPlan;
  final bool showSkillsFirst;
  final VoidCallback? onRequestAdvice;

  /// Called with the updated entry after the Job Seeker corrects their details.
  final ValueChanged<Map<String, dynamic>>? onEntryChanged;

  @override
  ConsumerState<AssessmentView> createState() => _AssessmentViewState();
}

const _levelNames = {
  'entry': 'Fresh graduate',
  'junior': 'Junior',
  'mid': 'Mid-level',
  'senior': 'Senior',
  'lead': 'Lead',
};

enum _Tab { overview, skills, jobs, details, edit }

class _AssessmentViewState extends ConsumerState<AssessmentView> {
  late String _level = widget.entry['level'] as String;
  final Set<String> _ticked = {};
  final Map<String, Map<String, dynamic>> _previews = {};
  final Set<int> _stepsDone = {};
  late _Tab _tab = widget.showSkillsFirst ? _Tab.skills : _Tab.overview;
  final _coachKey = GlobalKey();
  bool _previewBusy = false;
  String? _previewError;
  bool? _feedbackGiven;

  Map<String, dynamic> get _saved =>
      widget.entry['assessment'] as Map<String, dynamic>;
  String get _key => '$_level|${(_ticked.toList()..sort()).join(',')}';
  bool get _isSaved => _level == widget.entry['level'] && _ticked.isEmpty;

  /// The assessment on screen: the saved one, or a what-if preview.
  Map<String, dynamic> get _shown =>
      _isSaved ? _saved : (_previews[_key] ?? _saved);
  bool get _isPreview => !_isSaved && _previews.containsKey(_key);

  List<Map<String, dynamic>> get _skills =>
      ((_saved['skills_detail'] as List?) ?? const [])
          .cast<Map<String, dynamic>>();

  @override
  void didUpdateWidget(covariant AssessmentView old) {
    super.didUpdateWidget(old);
    if (old.entry['id'] != widget.entry['id']) {
      _level = widget.entry['level'] as String;
      _ticked.clear();
      _previews.clear();
      _stepsDone.clear();
      _feedbackGiven = null;
      _tab = widget.showSkillsFirst ? _Tab.skills : _Tab.overview;
    } else if (!identical(
      old.entry['assessment'],
      widget.entry['assessment'],
    )) {
      _previews.clear(); // details were corrected; old previews are out of date
    }
  }

  Future<String?> _saveProfile(Map<String, dynamic> profile) async {
    try {
      final entry = await ref
          .read(testingApiProvider)
          .saveProfile(widget.entry['id'] as String, profile);
      widget.onEntryChanged?.call(entry);
      ref.invalidate(logbookProvider);
      return null;
    } on TestingFailure catch (e) {
      return e.message;
    }
  }

  Future<void> _refreshPreview() async {
    if (_isSaved || _previews.containsKey(_key)) {
      setState(() {});
      return;
    }
    final key = _key;
    setState(() {
      _previewBusy = true;
      _previewError = null;
    });
    try {
      final result = await ref
          .read(testingApiProvider)
          .whatIf(
            widget.entry['id'] as String,
            level: _level,
            skills: _ticked.toList(),
          );
      if (mounted) setState(() => _previews[key] = result);
    } on TestingFailure catch (e) {
      if (mounted) setState(() => _previewError = e.message);
    } finally {
      if (mounted) setState(() => _previewBusy = false);
    }
  }

  void _setLevel(String level) {
    _level = level;
    _refreshPreview();
  }

  void _toggleSkill(String name, bool on) {
    on ? _ticked.add(name) : _ticked.remove(name);
    _refreshPreview();
  }

  Future<void> _sendFeedback(bool helpful) async {
    setState(() => _feedbackGiven = helpful);
    try {
      await ref
          .read(testingApiProvider)
          .feedback(
            widget.entry['id'] as String,
            section: 'result',
            helpful: helpful,
          );
    } on TestingFailure {
      // Feedback is a nice-to-have; the thank-you stays even if saving failed.
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 900;
        final panel = switch (_tab) {
          _Tab.overview => _overview(wide),
          _Tab.skills => _skillsPanel(),
          _Tab.jobs => _jobsPanel(wide),
          _Tab.details => _detailsPanel(wide),
          _Tab.edit => ProfileEditor(
            profile: widget.entry['profile'] as Map<String, dynamic>?,
            editedAt: widget.entry['profile_edited_at'] as String?,
            onSave: _saveProfile,
          ),
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _banner(wide),
            const SizedBox(height: 20),
            _tabs(),
            const SizedBox(height: 20),
            panel,
          ],
        );
      },
    );
  }

  // Banner

  Widget _banner(bool wide) {
    final t = GlassTokens.of(context);
    final a = _shown;
    final role = widget.entry['role'] as Map<String, dynamic>;
    final file = widget.entry['file'] as Map<String, dynamic>;
    final parts =
        (a['parts'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    if (parts.isEmpty) {
      return GlassCard(
        child: Text('No score was recorded for ${role['title']}.'),
      );
    }
    final score = a['score'] as int;
    final band = _Band.of(score, t);
    final rescored = widget.entry['rescored_from'];

    final scoreText = Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$score',
            style: TextStyle(
              fontSize: wide ? 80 : 64,
              fontWeight: FontWeight.w700,
              height: 1,
              letterSpacing: -2,
              color: t.text,
            ),
          ),
          TextSpan(
            text: '%',
            style: TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w600,
              color: t.textSub,
            ),
          ),
        ],
      ),
      key: const Key('result-score'),
    );
    final headline = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${role['title']}, ${role['field']}, ${file['name']}',
          style: TextStyle(fontSize: 15, color: t.textSub),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 12,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              band.headline,
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w700,
                color: t.text,
                height: 1.25,
              ),
            ),
            _Pill(band.name, band.color),
            if (_isPreview)
              _Pill(
                'Preview ${_signed(score - (_saved['score'] as int))}',
                t.warning,
              ),
            if (_previewBusy)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          _verdict(a),
          style: TextStyle(fontSize: 17, height: 1.5, color: t.textSub),
        ),
        if (_previewError != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              _previewError!,
              style: TextStyle(fontSize: 14, color: t.danger),
            ),
          ),
      ],
    );
    final levels = _Segmented(
      options: _levelNames,
      selected: _level,
      onSelect: _setLevel,
      keyPrefix: 'level',
    );

    return GlassCard(
      padding: EdgeInsets.all(wide ? 32 : 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (wide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                scoreText,
                const SizedBox(width: 28),
                Expanded(child: headline),
                const SizedBox(width: 20),
                levels,
              ],
            )
          else ...[
            scoreText,
            const SizedBox(height: 12),
            headline,
            const SizedBox(height: 14),
            levels,
          ],
          if (rescored != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Re-scored with the current rules. The score saved at the time was $rescored%.',
                style: TextStyle(fontSize: 14, color: t.textSub),
              ),
            ),
          const SizedBox(height: 24),
          _StackBar(parts: parts),
          const SizedBox(height: 16),
          _Columns(
            wide: wide,
            gap: 24,
            children: [
              for (final name in const ['skills', 'experience', 'education'])
                _PartSummary(
                  name: name,
                  part: (parts[name] as Map).cast<String, dynamic>(),
                ),
            ],
          ),
          if ((a['notes'] as List? ?? const []).isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final n in a['notes'] as List)
              Text('• $n', style: TextStyle(fontSize: 14, color: t.textSub)),
          ],
          if (a['basic_mode'] == true)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Basic mode: the AI reader was unavailable, so this score uses simpler text rules.',
                style: TextStyle(fontSize: 14, color: t.warning),
              ),
            ),
          const SizedBox(height: 16),
          Divider(color: t.cardEdge),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 8,
            children: [
              _feedbackRow(),
              Text(
                'A guide for your next steps, not a hiring decision.',
                style: TextStyle(fontSize: 14, color: t.textSub),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _verdict(Map<String, dynamic> a) {
    if (_isPreview && _ticked.isNotEmpty) {
      return 'Preview with the skills you ticked. Add them to your resume to make it count.';
    }
    final years = a['relevant_years'] as num?;
    final suggested = a['suggested_level'] as String?;
    final parts = (a['parts'] as Map).cast<String, dynamic>();
    final skills = (parts['skills'] as Map)['score'] as num?;
    if (suggested != null && years != null) {
      final up =
          _levelNames.keys.toList().indexOf(suggested) >
          _levelNames.keys.toList().indexOf(_level);
      return up
          ? 'Your ${years.toStringAsFixed(0)} years of related work read closer to ${_levelNames[suggested]}.'
          : 'Your related experience reads closer to ${_levelNames[suggested]} for now.';
    }
    if (skills != null && skills < 0.5) {
      return 'Adding a few of this role\'s key skills will raise your fit the most.';
    }
    return 'Your experience fits the level you chose.';
  }

  Widget _feedbackRow() {
    final t = GlassTokens.of(context);
    if (_feedbackGiven != null) {
      return Text(
        _feedbackGiven!
            ? 'Thanks, glad it looks right.'
            : 'Thanks. Your note is saved in the test logbook.',
        style: TextStyle(
          fontSize: 14,
          color: t.success,
          fontWeight: FontWeight.w500,
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Is this result right?',
          style: TextStyle(fontSize: 14, color: t.textSub),
        ),
        const SizedBox(width: 8),
        IconButton.outlined(
          key: const Key('feedback-yes'),
          tooltip: 'Yes, this looks right',
          onPressed: () => _sendFeedback(true),
          icon: const Icon(Icons.thumb_up_outlined, size: 18),
        ),
        IconButton.outlined(
          key: const Key('feedback-no'),
          tooltip: 'No, something is wrong',
          onPressed: () => _sendFeedback(false),
          icon: const Icon(Icons.thumb_down_outlined, size: 18),
        ),
      ],
    );
  }

  // Tabs

  Widget _tabs() {
    final t = GlassTokens.of(context);
    final toAdd = _skills
        .where((s) => s['core'] == true && s['found'] == null)
        .length;
    final roles = (widget.entry['related_roles'] as List? ?? const []).length;
    final labels = <_Tab, (String, String?)>{
      _Tab.overview: ('Overview', null),
      _Tab.skills: ('Skills', toAdd > 0 ? '$toAdd to add' : null),
      _Tab.jobs: ('Jobs', roles > 0 ? '$roles roles' : null),
      _Tab.details: ('Details', null),
      if (widget.onEntryChanged != null)
        _Tab.edit: (
          'Edit details',
          widget.entry['profile_edited_at'] != null ? 'edited' : null,
        ),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.cardEdge)),
      ),
      child: Wrap(
        children: [
          for (final e in labels.entries)
            InkWell(
              key: Key('tab-${e.key.name}'),
              onTap: () => setState(() => _tab = e.key),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: _tab == e.key ? t.text : Colors.transparent,
                      width: 3,
                    ),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      e.value.$1,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: _tab == e.key ? t.text : t.textSub,
                      ),
                    ),
                    if (e.value.$2 != null) ...[
                      const SizedBox(width: 6),
                      _Pill(e.value.$2!, t.textSub, filled: true),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _nextSteps() {
    final t = GlassTokens.of(context);
    final steps = _steps();
    final done = _stepsDone.where((i) => i < steps.length).length;
    return GlassCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Head(
            title: 'Your next ${steps.length} steps',
            trailing: '$done of ${steps.length} done',
          ),
          const SizedBox(height: 14),
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  key: Key('step-$i'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setState(
                    () => _stepsDone.contains(i)
                        ? _stepsDone.remove(i)
                        : _stepsDone.add(i),
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: t.cardEdge),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          _stepsDone.contains(i)
                              ? Icons.check_box
                              : Icons.check_box_outline_blank,
                          color: _stepsDone.contains(i) ? t.success : t.textSub,
                          size: 22,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                steps[i].title,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: _stepsDone.contains(i)
                                      ? t.textSub
                                      : t.text,
                                  decoration: _stepsDone.contains(i)
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                steps[i].detail,
                                style: TextStyle(
                                  fontSize: 15,
                                  height: 1.5,
                                  color: t.textSub,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: steps.isEmpty ? 0 : done / steps.length,
              minHeight: 6,
              backgroundColor: t.row,
              color: t.success,
            ),
          ),
        ],
      ),
    );
  }

  Widget _rolesCard({required int limit}) {
    final t = GlassTokens.of(context);
    final roles = (widget.entry['related_roles'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    return GlassCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Head(
            title: 'Other roles that fit you',
            trailing: _levelNames[widget.entry['level']],
          ),
          const SizedBox(height: 14),
          if (roles.isEmpty)
            Text(
              'No related roles to compare yet.',
              style: TextStyle(fontSize: 15, color: t.textSub),
            ),
          for (final r in roles.take(limit))
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: t.cardEdge),
              ),
              child: Row(
                children: [
                  Expanded(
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
                        if ((r['to_add'] as List).isNotEmpty)
                          Text(
                            'To grow: ${(r['to_add'] as List).join(', ')}',
                            style: TextStyle(fontSize: 14, color: t.textSub),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${r['score']}%',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: t.text,
                        ),
                      ),
                      Text(
                        '${r['label']}',
                        style: TextStyle(fontSize: 13, color: t.textSub),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          if (roles.length > limit)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => _tab = _Tab.jobs),
                child: Text('See all roles', style: TextStyle(color: t.accent)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _coachCard() {
    final t = GlassTokens.of(context);
    final advice = widget.entry['advice'] as Map<String, dynamic>?;
    final error = widget.entry['advice_error'] as String?;
    Widget body;
    if (widget.adviceLoading) {
      body = Row(
        children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 12),
          Text(
            'Your coach is writing tips… (about 10 seconds)',
            style: TextStyle(fontSize: 15, color: t.textSub),
          ),
        ],
      );
    } else if (advice != null) {
      final strengths = (advice['strengths'] as List? ?? const [])
          .map((e) => '$e')
          .toList();
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${advice['summary'] ?? ''}',
            style: TextStyle(fontSize: 16, height: 1.55, color: t.text),
          ),
          if (strengths.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final s in strengths)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Icon(Icons.check, size: 18, color: t.success),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.5,
                          color: t.textSub,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          if (widget.entry['advice_stale'] == true) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'You changed your details after these tips were written.',
                  style: TextStyle(fontSize: 14, color: t.warning),
                ),
                if (widget.onRequestAdvice != null)
                  OutlinedButton(
                    key: const Key('refresh-tips'),
                    onPressed: widget.onRequestAdvice,
                    child: const Text('Get new tips'),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _tab = _Tab.details),
              child: Text(
                'See resume tips, interview practice and roadmap',
                style: TextStyle(color: t.accent),
              ),
            ),
          ),
        ],
      );
    } else if (error != null) {
      body = Text(
        'Tips are not available right now: $error Your score and skills above are complete.',
        style: TextStyle(fontSize: 15, color: t.warning),
      );
    } else {
      body = Wrap(
        spacing: 16,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Get short, friendly tips on what to do next.',
            style: TextStyle(fontSize: 15, color: t.textSub),
          ),
          if (widget.onRequestAdvice != null)
            OutlinedButton(
              key: const Key('get-tips'),
              onPressed: widget.onRequestAdvice,
              child: const Text('Get AI tips'),
            ),
        ],
      );
    }
    return GlassCard(
      key: _coachKey,
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Head(title: 'AI coach'),
          const SizedBox(height: 12),
          body,
        ],
      ),
    );
  }

  void _scrollToCoach() {
    if (widget.onPlan case final callback?) {
      callback();
      return;
    }
    setState(() => _tab = _Tab.overview);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _coachKey.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          duration: const Duration(milliseconds: 300),
        );
      }
    });
  }

  static String _signed(int v) => v >= 0 ? '+$v' : '$v';
}
