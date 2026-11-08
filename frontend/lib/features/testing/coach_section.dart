import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/glass_tokens.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/page_parts.dart';
import 'testing_api.dart';

class CoachSection extends ConsumerStatefulWidget {
  const CoachSection({super.key, required this.entry});

  final Map<String, dynamic> entry;

  @override
  ConsumerState<CoachSection> createState() => _CoachSectionState();
}

class _CoachSectionState extends ConsumerState<CoachSection> {
  late final _goal = TextEditingController(
    text:
        '${widget.entry['level_label']} ${widget.entry['role']['title']} within 3 months',
  );
  final _answer = TextEditingController();
  final _changes = TextEditingController();
  Map<String, dynamic>? _run;
  Map<String, dynamic>? _mission;
  String? _error;
  bool _busy = false;
  bool _revising = false;

  @override
  void dispose() {
    _goal.dispose();
    _answer.dispose();
    _changes.dispose();
    super.dispose();
  }

  Future<void> _request(String action) async {
    if (_busy) return;
    final text =
        (action == 'start'
                ? _goal.text
                : action == 'reply'
                ? _answer.text
                : _changes.text)
            .trim();
    if (action != 'confirm' && text.length < (action == 'start' ? 3 : 1)) {
      setState(
        () => _error = action == 'start'
            ? 'Please write a goal first.'
            : 'Please write a message first.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = ref.read(testingApiProvider);
      final id = _run?['id'] as String? ?? '';
      final result = await switch (action) {
        'start' => api.startCoach(widget.entry['id'] as String, text),
        'reply' => api.replyCoach(id, text),
        'revise' => api.reviseCoach(id, text),
        _ => api.confirmCoach(id),
      };
      if (!mounted) return;
      setState(() {
        if (action == 'confirm') {
          _run = result['run'] as Map<String, dynamic>;
          _mission = result['mission'] as Map<String, dynamic>;
        } else {
          _run = result;
        }
        _answer.clear();
        _changes.clear();
        _revising = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error = e is TestingFailure
            ? e.message
            : 'The coach could not finish. Please try again.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final waiting = _run?['waiting_for'];
    final draft = _run?['draft'] as Map<String, dynamic>?;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHeader(title: 'Talk to your coach'),
          if (_run == null) ...[
            TextField(
              key: const Key('coach-goal'),
              controller: _goal,
              enabled: !_busy,
              maxLength: 300,
              decoration: const InputDecoration(labelText: 'Your goal'),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                onPressed: _busy ? null : () => _request('start'),
                child: const Text('Start'),
              ),
            ),
          ],
          if (_busy)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Your coach is working on this…',
                style: TextStyle(color: t.textSub),
              ),
            ),
          if (_run != null) _Receipt(run: _run!, saved: _mission != null),
          for (final step in _run?['steps'] as List? ?? [])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${step['tool']}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      GlassChip(
                        label: '${step['status']}',
                        color: step['status'] == 'failed'
                            ? t.danger
                            : t.textSub,
                      ),
                    ],
                  ),
                  Text('${step['result_summary'] ?? ''}'),
                  Text(
                    'Why: ${step['why_next'] ?? ''}',
                    style: TextStyle(color: t.textSub),
                  ),
                ],
              ),
            ),
          if (_run?['reply'] != null) Text(_run!['reply'] as String),
          if (waiting == 'user' || waiting == 'reply') ...[
            TextField(
              key: const Key('coach-answer'),
              controller: _answer,
              enabled: !_busy,
              maxLength: 500,
              decoration: const InputDecoration(labelText: 'Your answer'),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                onPressed: _busy ? null : () => _request('reply'),
                child: const Text('Send'),
              ),
            ),
          ],
          if (waiting == 'plan' && draft != null) ...[
            for (final step in draft['steps'] as List? ?? [])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text('${step['task']} (${step['weeks']} weeks)'),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: _busy ? null : () => _request('confirm'),
                  child: const Text('Save this plan'),
                ),
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => setState(() => _revising = true),
                  child: const Text('Ask for changes'),
                ),
              ],
            ),
            if (_revising) ...[
              TextField(
                key: const Key('coach-changes'),
                controller: _changes,
                enabled: !_busy,
                maxLength: 500,
                decoration: const InputDecoration(
                  labelText: 'What would you like to change?',
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton(
                  onPressed: _busy ? null : () => _request('revise'),
                  child: const Text('Send changes'),
                ),
              ),
            ],
          ],
          if (_mission != null) ...[
            const Text('Your plan is saved.'),
            Text('Mission deadline: ${_mission!['deadline']}'),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_error!, style: TextStyle(color: t.danger)),
            ),
        ],
      ),
    );
  }
}

// who did this, why, and what waits for the person
class _Receipt extends StatefulWidget {
  const _Receipt({required this.run, required this.saved});

  final Map<String, dynamic> run;
  final bool saved;

  @override
  State<_Receipt> createState() => _ReceiptState();
}

class _ReceiptState extends State<_Receipt> {
  bool _open = false;

  Map<String, dynamic> get run => widget.run;

  String get _next => switch (run['waiting_for']) {
    'plan' => 'Waiting for you to confirm the plan',
    'user' || 'reply' => 'Waiting for your answer',
    _ => run['status'] == 'failed' ? 'Stopped, see the steps' : 'Done',
  };

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    // only a model answer that came back counts, not a failed attempt
    final turns = run['turns'] as List?;
    final usedAi = turns == null
        ? (run['model_calls'] as num? ?? 0) > 0
        : turns.any((turn) => turn is Map && turn['ok'] == true);
    final steps = (run['steps'] as List? ?? []).length;
    final updated = run['updated_at'] as String?;
    final time = updated == null
        ? ''
        : ' · ${updated.substring(0, updated.length.clamp(0, 16)).replaceFirst('T', ' ')}';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: t.textSub),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            usedAi
                ? 'AI-assisted preparation · Career Coach'
                : 'Prepared automatically · Career Coach',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          Text(
            'Started by your goal$time · $_next',
            style: TextStyle(color: t.textSub),
          ),
          TextButton(
            key: const Key('coach-receipt'),
            onPressed: () => setState(() => _open = !_open),
            child: Text(_open ? 'Hide details' : 'Why this appeared'),
          ),
          if (_open) ...[
            Text('Your goal: ${run['goal'] ?? ''}'),
            Text(
              '$steps recorded step${steps == 1 ? '' : 's'} · '
              '${usedAi ? 'the AI chose each next step' : 'no AI was used'}'
              ' · ${widget.saved ? 'Your plan is saved' : 'The plan is saved only after you confirm'}',
              style: TextStyle(color: t.textSub),
            ),
          ],
        ],
      ),
    );
  }
}
