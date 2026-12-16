import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/glass_tokens.dart';
import '../jobs/job_widgets.dart';

/// Open critical alerts, shown inline on the dashboard instead of a popup.
// look and motion from lucianlabs.dev/uxui-prompt/#072 (MIT, Seokwoooo)
class CriticalAlerts extends StatefulWidget {
  const CriticalAlerts(this.rows, {super.key});

  final List<Map> rows;

  @override
  State<CriticalAlerts> createState() => _CriticalAlertsState();
}

class _CriticalAlertsState extends State<CriticalAlerts> {
  final _hidden = <Object?>{};
  final _closers = <Object?, FocusNode>{};
  final _again = FocusNode();

  @override
  void dispose() {
    for (final n in _closers.values) {
      n.dispose();
    }
    _again.dispose();
    super.dispose();
  }

  // focus moves to the next close button, or to "Show alerts again"
  void _hide(List<Map> open, Object? id) {
    setState(() => _hidden.add(id));
    final at = open.indexWhere((row) => row['id'] == id);
    final after = open.skip(at + 1).where((r) => !_hidden.contains(r['id']));
    final before = open.take(at).where((r) => !_hidden.contains(r['id']));
    final next = after.isNotEmpty
        ? _closers[after.first['id']]
        : before.isNotEmpty
        ? _closers[before.last['id']]
        : _again;
    WidgetsBinding.instance.addPostFrameCallback((_) => next?.requestFocus());
  }

  List<Map> get _open => [
    for (final row in widget.rows)
      if (row['severity'] == 'critical' && row['status'] != 'resolved') row,
  ];

  @override
  Widget build(BuildContext context) {
    final open = _open;
    if (open.isEmpty) return const SizedBox.shrink();
    final t = GlassTokens.of(context);
    final cleared = open.every((row) => _hidden.contains(row['id']));
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, row) in open.indexed)
            _AlertRow(
              key: ValueKey(row['id']),
              row: row,
              color: t.danger,
              order: i,
              closer: _closers.putIfAbsent(row['id'], FocusNode.new),
              gone: _hidden.contains(row['id']),
              onDismiss: () => _hide(open, row['id']),
            ),
          if (cleared)
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonal(
                focusNode: _again,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  backgroundColor: t.row,
                  foregroundColor: t.text,
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onPressed: () => setState(_hidden.clear),
                child: Text('Show alerts again (${open.length})'),
              ),
            ),
        ],
      ),
    );
  }
}

class _AlertRow extends StatefulWidget {
  const _AlertRow({
    super.key,
    required this.row,
    required this.color,
    required this.order,
    required this.closer,
    required this.gone,
    required this.onDismiss,
  });

  final Map row;
  final Color color;
  final int order;
  final FocusNode closer;
  final bool gone;
  final VoidCallback onDismiss;

  @override
  State<_AlertRow> createState() => _AlertRowState();
}

class _AlertRowState extends State<_AlertRow> {
  bool _details = false;
  bool _folded = false;
  bool _back = false;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _AlertRow old) {
    super.didUpdateWidget(old);
    if (widget.gone == old.gone) return;
    _timer?.cancel();
    if (widget.gone) {
      // the slide starts first, then the height folds
      _timer = Timer(const Duration(milliseconds: 120), () {
        if (mounted) setState(() => _folded = true);
      });
    } else {
      // rows come back one after another, 90ms apart
      _folded = false;
      _back = true;
      _timer = Timer(Duration(milliseconds: 90 * widget.order), () {
        if (mounted) setState(() => _back = false);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final c = widget.color;
    final still = MediaQuery.disableAnimationsOf(context);
    const ease = Cubic(.2, .8, .2, 1);
    Duration ms(int value) => Duration(milliseconds: still ? 0 : value);
    final out = widget.gone || _back;
    // a fixed 40px slide, whatever the row width
    final card = TweenAnimationBuilder<double>(
      tween: Tween(end: out ? 40 : 0),
      duration: ms(400),
      curve: ease,
      builder: (context, x, child) =>
          Transform.translate(offset: Offset(x, 0), child: child),
      child: AnimatedOpacity(
        opacity: out ? 0 : 1,
        duration: ms(300),
        child: Semantics(
          liveRegion: true,
          container: true,
          child: Container(
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: Color.alphaBlend(c.withValues(alpha: .10), t.card),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: c.withValues(alpha: .22)),
            ),
            child: Stack(
              children: [
                Positioned(
                  left: 0,
                  top: 14,
                  bottom: 14,
                  child: Container(
                    width: 3,
                    decoration: BoxDecoration(
                      color: c,
                      borderRadius: const BorderRadius.horizontal(
                        right: Radius.circular(3),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 12,
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: c,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        // dark ink on the pale night red, white on the day red
                        child: Icon(
                          Icons.priority_high,
                          size: 16,
                          color: t.brightness == Brightness.light
                              ? Colors.white
                              : t.card,
                        ),
                      ),
                      Expanded(child: _body(t, c, ms, ease)),
                      SizedBox.square(
                        dimension: 28,
                        child: IconButton(
                          focusNode: widget.closer,
                          tooltip: 'Hide this alert',
                          padding: EdgeInsets.zero,
                          iconSize: 13,
                          color: t.textFaint,
                          onPressed: widget.gone ? null : widget.onDismiss,
                          icon: const Icon(Icons.close),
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
    );
    return AnimatedSize(
      duration: ms(450),
      curve: ease,
      alignment: Alignment.topCenter,
      child: _folded ? const SizedBox(width: double.infinity) : card,
    );
  }

  Widget _body(GlassTokens t, Color c, Duration Function(int) ms, Curve ease) {
    final row = widget.row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Critical alert: ${row['summary'] ?? 'Unnamed alert'}',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            letterSpacing: -.3,
            color: t.text,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'Still ${fieldLabel(row['status'])}. Review it in Alerts & API usage.',
          style: TextStyle(fontSize: 12.5, height: 1.5, color: t.textSub),
        ),
        const SizedBox(height: 2),
        Wrap(
          spacing: 16,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Semantics(
              button: true,
              expanded: _details,
              child: InkWell(
                onTap: () => setState(() => _details = !_details),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    Text(
                      _details ? 'Hide' : 'Details',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: c,
                      ),
                    ),
                    AnimatedRotation(
                      turns: _details ? .5 : 0,
                      duration: ms(350),
                      curve: const Cubic(.34, 1.45, .64, 1),
                      child: Icon(Icons.expand_more, size: 14, color: c),
                    ),
                  ],
                ),
              ),
            ),
            Semantics(
              link: true,
              child: InkWell(
                onTap: () => context.go('/admin/monitoring'),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 32),
                  child: Align(
                    widthFactor: 1,
                    child: Text(
                      'Open alerts',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: c,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        AnimatedSize(
          duration: ms(400),
          curve: ease,
          alignment: Alignment.topLeft,
          child: !_details
              ? const SizedBox(width: double.infinity)
              : Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: t.card,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: SelectableText(
                    'Service: ${row['service'] ?? 'Unknown'}\n'
                    'Severity: ${fieldLabel(row['severity'])}\n'
                    'Recorded: ${displayDate(row['observed_at'])}',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                      height: 1.6,
                      fontWeight: FontWeight.w600,
                      color: t.textSub,
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
