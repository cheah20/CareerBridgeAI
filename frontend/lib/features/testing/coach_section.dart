import 'dart:async';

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
  bool _restoring = true;
  bool _revising = false;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    setState(() {
      _restoring = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(testingApiProvider)
          .restoreCoach(widget.entry['id'] as String);
      if (!mounted) return;
      setState(() {
        _run = result['run'] as Map<String, dynamic>?;
        _mission = result['mission'] as Map<String, dynamic>?;
        _restoring = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Your saved conversation could not load. Please try again.';
      });
    }
  }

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
          const _AwayDigest(),
          const CardHeader(title: 'Talk to your coach'),
          if (_restoring) ...[
            Text(_error ?? 'Loading your saved conversation...'),
            if (_error != null)
              TextButton(onPressed: _restore, child: const Text('Try again')),
          ],
          if (!_restoring && _run == null) ...[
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
            _PracticePack(id: _mission!['id'] as String),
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

class _PracticePack extends ConsumerStatefulWidget {
  const _PracticePack({required this.id});
  final String id;

  @override
  ConsumerState<_PracticePack> createState() => _PracticePackState();
}

class _PracticePackState extends ConsumerState<_PracticePack> {
  Timer? _timer;
  Map<String, dynamic>? _pack;
  String? _error;
  bool _open = false;
  bool _busy = false;
  int _failures = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    _timer?.cancel();
    try {
      final pack = await ref.read(testingApiProvider).practicePack(widget.id);
      if (!mounted) return;
      setState(() {
        _pack = pack;
        _failures = 0;
        _error = null;
      });
      if (pack['state'] != 'preparing') return;
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failures++;
        _error = _failures >= 3
            ? 'Your practice pack could not be loaded. Please try again.'
            : 'Your practice pack is taking a little longer.';
      });
      if (_failures >= 3) return;
    }
    if (mounted) _timer = Timer(const Duration(seconds: 3), _load);
  }

  Future<void> _done(String skill) async {
    setState(() => _busy = true);
    try {
      final pack = await ref
          .read(testingApiProvider)
          .practiseSkill(widget.id, skill);
      if (mounted) setState(() => _pack = pack);
    } catch (_) {
      if (mounted) setState(() => _error = 'Please try marking this again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final receipt = _pack?['receipt'] as Map?;
    final finished = receipt?['finished_at'] as String? ?? '';
    final time = finished
        .substring(0, finished.length.clamp(0, 16))
        .replaceFirst('T', ' ');
    return Card(
      key: const Key('practice-pack'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(switch (_pack?['state']) {
              'ready' => 'Your practice pack',
              'could not prepare' => 'Your practice pack could not be prepared. Please check again later.',
              _ => 'Your practice pack is being prepared',
            }),
            if (receipt != null) ...[
              Text(
                receipt['model_used'] == true
                    ? 'AI-assisted preparation · Career Coach'
                    : 'Prepared automatically · Career Coach',
              ),
              TextButton(
                key: const Key('practice-receipt'),
                onPressed: () => setState(() => _open = !_open),
                child: Text(_open ? 'Hide details' : 'Why this appeared'),
              ),
              if (_open) ...[
                const Text('Started when you saved your plan'),
                Text('Prepared: $time'),
                Text(
                  '${receipt['checked']?['skills'] ?? 0} skills from your saved plan',
                ),
                Text('${receipt['next_decision']}'),
              ],
            ],
            for (final row in _pack?['skills'] as List? ?? []) ...[
              Text(
                '${row['skill']}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              for (final question in row['questions'] as List)
                Text('$question'),
              TextButton(
                onPressed: _busy || row['practised_at'] != null
                    ? null
                    : () => _done(row['skill'] as String),
                child: Text(
                  row['practised_at'] != null
                      ? 'Practised'
                      : 'Mark as practised',
                ),
              ),
            ],
            if (_pack?['state'] == 'ready' &&
                (_pack?['skills'] as List).isEmpty)
              const Text('No named skills to practise in this plan yet.'),
            if (_error != null) Text(_error!),
            if (_failures >= 3)
              TextButton(
                onPressed: () {
                  setState(() {
                    _failures = 0;
                    _error = null;
                  });
                  _load();
                },
                child: const Text('Try again'),
              ),
          ],
        ),
      ),
    );
  }
}

class _AwayDigest extends ConsumerStatefulWidget {
  const _AwayDigest();

  @override
  ConsumerState<_AwayDigest> createState() => _AwayDigestState();
}

class _AwayDigestState extends ConsumerState<_AwayDigest> {
  Map<String, dynamic>? _digest;
  bool _open = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final result = await ref.read(testingApiProvider).digest();
      if (mounted) setState(() => _digest = result);
    } catch (_) {
      // a quiet card can be loaded on the next visit
    }
  }

  Future<void> _read() async {
    setState(() => _busy = true);
    try {
      await ref.read(testingApiProvider).markDigestRead();
      if (mounted) setState(() => _digest = null);
      await _load();
    } catch (_) {
      if (mounted) setState(() => _error = 'Please try marking this again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _digest?['items'] as List? ?? [];
    if (items.isEmpty) return const SizedBox.shrink();
    return Card(
      key: const Key('away-digest'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('While you were away'),
            const Text('Prepared automatically'),
            Text('${_digest!['window']}, from ${_short(_digest!['from'])}'),
            Text('${_digest!['notice']}'),
            for (final item in items)
              Text(
                '${item['sentence']} (${item['count']}) · ${_short(item['at'])}',
              ),
            TextButton(
              onPressed: () => setState(() => _open = !_open),
              child: const Text('Why this appeared'),
            ),
            if (_open)
              const Text(
                'This gathers recorded activity since you last marked it as read. No AI was used.',
              ),
            TextButton(
              onPressed: _busy ? null : _read,
              child: const Text('Mark as read'),
            ),
            if (_error != null) Text(_error!),
          ],
        ),
      ),
    );
  }
}

// date and minutes, like the receipt
String _short(Object? value) {
  final text = '${value ?? ''}';
  return text.substring(0, text.length.clamp(0, 16)).replaceFirst('T', ' ');
}
