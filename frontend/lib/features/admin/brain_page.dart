import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/page_parts.dart';
import '../auth/session.dart';
import '../jobs/jobs_api.dart';
import 'brain_access.dart';
import 'brain_graph.dart';
import 'brain_sample.dart';

/// Live map of what the system did: roles, runs and their steps.
class BrainPage extends ConsumerStatefulWidget {
  const BrainPage({super.key, this.every = const Duration(seconds: 5)});
  final Duration every;

  @override
  ConsumerState<BrainPage> createState() => BrainPageState();
}

class BrainPageState extends ConsumerState<BrainPage>
    with WidgetsBindingObserver {
  static const tabs = ['All', 'Coach', 'Recruitment', 'Events'];

  final _runs = <String, Map>{};
  final _events = <String, Map>{};
  final _fresh = <String, DateTime>{};
  final _expanded = <String>{};
  List<Map> _roles = [];
  List<Map> _review = [];
  Map _stats = {};
  String? _since;
  String? _error;
  String _tab = 'All';
  double _zoom = 1;
  BrainHit? _selected;
  Timer? _timer;
  bool _visible = true;
  bool _loading = false;
  BrainLayout? _layout;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(poll);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // a hidden tab stops polling and catches up when shown again
    _visible = state == AppLifecycleState.resumed;
    _timer?.cancel();
    if (_visible) poll();
  }

  Future<void> poll() async {
    _timer?.cancel();
    final session = ref.read(sessionProvider);
    if (!mounted || !canViewBrain(session) || _loading) return;
    _loading = true;
    try {
      final data = session.isPreview
          ? brainSample()
          : await ref
                    .read(jobsApiProvider)
                    .call(
                      Uri(
                        path: '/admin/brain',
                        queryParameters: {'since': ?_since},
                      ).toString(),
                    )
                as Map;
      if (!mounted) return;
      _merge(data);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      _loading = false;
    }
    if (mounted && _visible && !session.isPreview) {
      _timer = Timer(widget.every, poll);
    }
  }

  void _merge(Map data) {
    final first = _since == null;
    final now = DateTime.now();
    setState(() {
      _error = null;
      _since = data['now'] as String?;
      _roles = (data['roles'] as List? ?? []).cast<Map>();
      _review = (data['needs_review'] as List? ?? []).cast<Map>();
      _stats = data['stats'] as Map? ?? {};
      for (final (target, rows) in [
        (_runs, data['runs']),
        (_events, data['events']),
      ]) {
        for (final row in (rows as List? ?? []).cast<Map>()) {
          target[row['id'] as String] = row;
          if (!first) _fresh[row['id'] as String] = now;
        }
      }
      _fresh.removeWhere((_, at) => now.difference(at).inSeconds > 6);
      _trim(_runs, 300);
      _trim(_events, 200);
      _layout = null;
    });
  }

  void _trim(Map<String, Map> rows, int keep) {
    if (rows.length <= keep) return;
    final newest = rows.values.toList()
      ..sort(
        (a, b) => '${b['updated_at'] ?? b['at']}'.compareTo(
          '${a['updated_at'] ?? a['at']}',
        ),
      );
    rows
      ..clear()
      ..addEntries(
        newest.take(keep).map((row) => MapEntry(row['id'] as String, row)),
      );
  }

  List<Map> get _shown => switch (_tab) {
    'Events' => _events.values.toList(),
    'Coach' => _runs.values.where((r) => r['lane'] == 'coach').toList(),
    'Recruitment' =>
      _runs.values.where((r) => r['lane'] == 'recruitment').toList(),
    _ => _runs.values.toList(),
  };

  /// Current layout, for tests that need to find a dot.
  BrainLayout get layout =>
      _layout ??= BrainLayout.build(_roles, _shown, _expanded);

  void _tap(Offset local) {
    final hit = layout.hitAt(local / _zoom);
    if (hit == null) return;
    setState(() {
      _selected = hit;
      if (hit.kind == 'run') {
        final id = hit.item!['id'] as String;
        if (!_expanded.remove(id)) _expanded.add(id);
        _layout = null;
      }
    });
    if (hit.kind == 'run' && hit.item!['kind'] == 'run') _detail(hit.item!);
  }

  Future<void> _detail(Map run) async {
    if (ref.read(sessionProvider).isPreview) return;
    try {
      final full =
          await ref.read(jobsApiProvider).call('/admin/brain/runs/${run['id']}')
              as Map;
      if (!mounted) return;
      setState(() {
        _runs[run['id'] as String] = {...run, ...full};
        _layout = null;
        if (_selected?.item?['id'] == run['id'] && _selected?.step == null) {
          _selected = BrainHit(_selected!.rect, 'run', item: _runs[run['id']]);
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  void _openReview(Map row) {
    final run = _runs[row['id']];
    setState(() {
      _selected = run == null
          ? BrainHit(Rect.zero, 'review', item: row)
          : BrainHit(Rect.zero, 'run', item: run);
      if (run != null) {
        _expanded.add(row['id'] as String);
        _layout = null;
      }
    });
    if (run != null && run['kind'] == 'run') _detail(run);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (!canViewBrain(session)) {
      return const Text('You do not have access to this page.');
    }
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    final canvas = _canvas();
    final side = _side();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          kicker: 'Admin',
          title: 'System brain',
          subtitle: 'What the system did, live. Click a run to unfold it, or any dot for its step.',
          refreshNote: session.isPreview
              ? 'Sample data'
              : 'Updates every ${widget.every.inSeconds} seconds',
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final tab in tabs)
              ChoiceChip(
                label: Text(tab),
                selected: _tab == tab,
                onSelected: (_) => setState(() {
                  _tab = tab;
                  _layout = null;
                }),
              ),
            IconButton(
              tooltip: 'Zoom out',
              onPressed: _zoom <= 0.4
                  ? null
                  : () => setState(() => _zoom -= 0.2),
              icon: const Icon(Icons.zoom_out),
            ),
            IconButton(
              tooltip: 'Zoom in',
              onPressed: _zoom >= 2 ? null : () => setState(() => _zoom += 0.2),
              icon: const Icon(Icons.zoom_in),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (wide)
          SizedBox(
            height: 680,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: canvas),
                const SizedBox(width: 12),
                SizedBox(width: 340, child: side),
              ],
            ),
          )
        else ...[
          SizedBox(height: 520, child: canvas),
          const SizedBox(height: 12),
          SizedBox(height: 560, child: side),
        ],
      ],
    );
  }

  Widget _canvas() {
    final layout = this.layout;
    final size = layout.size * _zoom;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: ColoredBox(
        color: brainCanvas,
        child: Scrollbar(
          child: SingleChildScrollView(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Semantics(
                label:
                    'System brain graph with ${_shown.length} items. Details appear in the side panel.',
                child: GestureDetector(
                  key: const ValueKey('brain-canvas'),
                  onTapUp: (details) => _tap(details.localPosition),
                  child: CustomPaint(
                    size: size,
                    painter: BrainPainter(
                      layout,
                      _zoom,
                      _fresh.keys.toSet(),
                      '${_stats['runs_today'] ?? 0} runs today',
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _side() {
    const ink = TextStyle(color: brainInk);
    const muted = TextStyle(color: brainMuted, fontSize: 13);
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: ColoredBox(
        color: const Color(0xFF0E1629),
        child: DefaultTextStyle(
          style: ink,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                _error == null ? '● Online' : '● Offline',
                style: TextStyle(
                  color: statusColor(_error == null ? 'ok' : 'failed'),
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (label, value) in [
                    ('Runs today', _stats['runs_today']),
                    ('Waiting', _stats['waiting']),
                    ('Failed today', _stats['failed_today']),
                    ('Needs review', _review.length),
                  ])
                    Container(
                      width: 146,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF121C33),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${value ?? 0}',
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              color: brainInk,
                            ),
                          ),
                          Text(label, style: muted),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              _panel('Details', _details(muted)),
              const SizedBox(height: 12),
              _panel('Needs your review', [
                if (_review.isEmpty) Text('Nothing waiting.', style: muted),
                for (final row in _review.take(30))
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: brainInk,
                      alignment: Alignment.centerLeft,
                    ),
                    onPressed: () => _openReview(row),
                    child: Text(
                      '${words(row['agent'])} ${row['short']} · ${words(row['reason'])}',
                    ),
                  ),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _panel(String title, List<Widget> children) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFF121C33),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w700, color: brainInk),
        ),
        ...children,
      ],
    ),
  );

  List<Widget> _details(TextStyle muted) {
    final hit = _selected;
    if (hit == null) return [Text('Select a node or dot.', style: muted)];
    final item = hit.item ?? {};
    final step = hit.step;
    final facts = switch (hit.kind) {
      'brain' => {
        'Runs today': _stats['runs_today'],
        'Model calls today': _stats['model_calls_today'],
        'Analyses today': _stats['analyses_today'],
        'Applications today': _stats['applications_today'],
        'Last tick': _when(_stats['last_tick']),
        'Last patrol': _when(_stats['last_patrol']),
      },
      'role' => {
        'Role': hit.role?['title'],
        'Shown': _shown.where((r) => r['role'] == hit.role?['id']).length,
      },
      'step' => {
        'Step': '${step!['n']}. ${words(step['tool'])}',
        'Run': '${words(item['agent'])} ${item['short']}',
        'Status': step['status'],
        'Tool': step['tool'],
        'Started': _when(step['at']),
        'Duration': _ms(step['ms']),
        'Tries': step['tries'],
        'Summary': step['summary'],
        'Error': step['status'] == 'failed'
            ? item['error'] ?? 'step_failed'
            : 'none',
      },
      'event' => {
        'Event': words(item['type'] ?? item['kind']),
        'Reference': item['short'],
        'Status': words(item['status']),
        'At': _when(item['at']),
      },
      'review' => {
        'Item': '${words(item['agent'])} ${item['short']}',
        'Reason': words(item['reason']),
        'At': _when(item['at']),
      },
      _ => {
        'Run': '${words(item['agent'])} ${item['short']}',
        'Kind': item['kind'],
        'Status': words(item['status']),
        'Waiting for': item['waiting_for'] ?? 'nothing',
        'Started': _when(item['started_at']),
        'Updated': _when(item['updated_at']),
        'Duration': _ms(item['ms']),
        'Steps': (item['steps'] as List? ?? []).length,
        'Model calls': item['model_calls'],
        'Tokens': item['tokens'],
        'Error': item['error'] ?? 'none',
        if (item['approvals'] case final List approvals
            when approvals.isNotEmpty)
          'Approvals': approvals
              .map((a) => '${words(a['action'])} ${a['status']}')
              .join(', '),
      },
    };
    return [
      for (final MapEntry(:key, :value) in facts.entries)
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: '$key  ', style: muted),
              TextSpan(text: '${value ?? '—'}'),
            ],
          ),
        ),
    ];
  }

  String _when(Object? value) {
    final at = DateTime.tryParse('${value ?? ''}');
    if (at == null) return '—';
    final local = at.toLocal();
    String two(int n) => '$n'.padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  }

  String _ms(Object? value) => switch (value) {
    final int ms when ms >= 1000 => '${(ms / 1000).toStringAsFixed(1)} s',
    final int ms => '$ms ms',
    _ => '—',
  };
}
