import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../app/theme/glass_tokens.dart';

const _life = Duration(seconds: 5);
const _ease = Cubic(.2, .8, .2, 1);
const _spring = Cubic(.34, 1.56, .64, 1);

// one pending undo at a time; starting a new one commits the old one first
class UndoSlot {
  OverlayEntry? _entry;
  Future<void> Function()? _commit;

  void start(
    BuildContext context, {
    required String label,
    required String back,
    required Future<void> Function() commit,
    required VoidCallback undo,
  }) {
    flush();
    final from = FocusManager.instance.primaryFocus;
    final view = View.of(context);
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => UndoPill(
        label: label,
        autofocus: _keyboard(),
        onUndo: () {
          final keys = _keyboard();
          _commit = null;
          undo();
          unawaited(
            SemanticsService.sendAnnouncement(view, back, TextDirection.ltr),
          );
          if (!keys) return;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (from?.context?.mounted ?? false) from!.requestFocus();
          });
        },
        onTimeout: () {
          final run = _commit;
          _commit = null;
          if (run != null) unawaited(run());
        },
        onClosed: () {
          if (_entry == entry) _close();
        },
      ),
    );
    _entry = entry;
    _commit = commit;
    Overlay.of(context).insert(entry);
  }

  // leaving the page or starting another undo: send the call now
  void flush() {
    final run = _commit;
    _commit = null;
    _close();
    if (run != null) unawaited(run());
  }

  void _close() {
    _entry?.remove();
    _entry?.dispose();
    _entry = null;
  }
}

// look and motion from lucianlabs.dev/uxui-prompt/#470 (MIT, Seokwoooo)
class UndoPill extends StatefulWidget {
  const UndoPill({
    super.key,
    required this.label,
    required this.onUndo,
    required this.onTimeout,
    required this.onClosed,
    this.autofocus = false,
  });

  final String label;
  final VoidCallback onUndo, onTimeout, onClosed;
  final bool autofocus;

  @override
  State<UndoPill> createState() => _UndoPillState();
}

class _UndoPillState extends State<UndoPill> with TickerProviderStateMixin {
  late final show = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 550),
    reverseDuration: const Duration(milliseconds: 450),
  );
  // the 5 s window is the feature, so OS reduced motion must not shorten it
  late final ring =
      AnimationController(
        vsync: this,
        duration: _life,
        animationBehavior: AnimationBehavior.preserve,
      )..addStatusListener((s) {
        if (s == AnimationStatus.completed) end(widget.onTimeout);
      });
  late final pos = CurvedAnimation(
    parent: show,
    curve: _spring,
    reverseCurve: _ease.flipped,
  );
  late final fade = CurvedAnimation(
    parent: show,
    curve: const Interval(0, 200 / 550, curve: _ease),
    reverseCurve: Interval(1 - 250 / 450, 1, curve: _ease.flipped),
  );
  final node = FocusNode();
  bool started = false, closing = false, hover = false, focus = false;
  bool down = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      show.duration = show.reverseDuration = Duration.zero;
    }
    if (started) return;
    started = true;
    show.forward();
    ring.forward();
    // the trigger still holds focus this frame, so autofocus would not move it
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !closing) node.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    pos.dispose();
    fade.dispose();
    show.dispose();
    ring.dispose();
    node.dispose();
    super.dispose();
  }

  void end(VoidCallback done) {
    if (closing) return;
    closing = true;
    ring.stop();
    done();
    show.reverse().then((_) => widget.onClosed());
  }

  // hovering or focusing the pill pauses the timer
  void pause() {
    if (closing) return;
    hover || focus ? ring.stop() : ring.forward();
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    // night card is see-through, so text on the light pill needs a solid colour
    final fg = t.brightness == Brightness.dark ? t.inkText : t.card;
    return Positioned.fill(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 26),
          child: AnimatedBuilder(
            animation: show,
            builder: (context, child) => Opacity(
              opacity: fade.value.clamp(0.0, 1.0),
              child: Transform.translate(
                offset: Offset(0, 22 * (1 - pos.value)),
                child: Transform.scale(
                  scale: .86 + .14 * pos.value,
                  child: child,
                ),
              ),
            ),
            child: AnimatedScale(
              scale: down
                  ? .94
                  : hover
                  ? 1.04
                  : 1,
              duration: Duration(milliseconds: down ? 120 : 550),
              curve: _spring,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Semantics(
                    liveRegion: true,
                    label: '${widget.label}. You can undo for 5 seconds',
                    child: const SizedBox.shrink(),
                  ),
                  Material(
                    color: t.text,
                    elevation: 8,
                    shadowColor: Colors.black,
                    shape: const StadiumBorder(),
                    child: InkWell(
                      focusNode: node,
                      customBorder: const StadiumBorder(),
                      onTap: () => end(widget.onUndo),
                      onHover: (v) {
                        setState(() => hover = v);
                        pause();
                      },
                      onHighlightChanged: (v) => setState(() => down = v),
                      onFocusChange: (v) {
                        setState(() => focus = v);
                        pause();
                      },
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(10, 0, 18, 0),
                        child: SizedBox(
                          height: 42,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 9,
                            children: [
                              _CountRing(ring, color: fg),
                              Text(
                                'Undo',
                                style: TextStyle(
                                  color: fg,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              _Arrow(hover: hover, color: fg),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (focus)
                    Positioned.fill(
                      left: -5,
                      top: -5,
                      right: -5,
                      bottom: -5,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            shape: StadiumBorder(
                              side: BorderSide(color: t.accent, width: 2),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CountRing extends StatelessWidget {
  const _CountRing(this.ring, {required this.color});
  final Animation<double> ring;
  final Color color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: 24,
      child: AnimatedBuilder(
        animation: ring,
        builder: (context, _) => CustomPaint(
          painter: _RingPainter(1 - ring.value, color),
          child: Center(
            child: Text(
              '${math.max(1, ((1 - ring.value) * 5).ceil())}',
              style: TextStyle(
                color: color,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.left, this.color);
  final double left;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: 10);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(
      rect.center,
      10,
      line..color = color.withValues(alpha: .2),
    );
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * left,
      false,
      line..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.left != left || old.color != color;
}

class _Arrow extends StatelessWidget {
  const _Arrow({required this.hover, required this.color});
  final bool hover;
  final Color color;

  @override
  Widget build(BuildContext context) => AnimatedRotation(
    turns: hover ? -40 / 360 : 0,
    duration: const Duration(milliseconds: 500),
    curve: const Cubic(.34, 1.45, .64, 1),
    child: Icon(Icons.undo_rounded, size: 15, color: color),
  );
}

// look and motion from lucianlabs.dev/uxui-prompt/#470 (MIT, Seokwoooo)
class UndoRow extends StatefulWidget {
  const UndoRow({super.key, required this.gone, required this.child});
  final bool gone;
  final Widget child;

  @override
  State<UndoRow> createState() => _UndoRowState();
}

class _UndoRowState extends State<UndoRow> with SingleTickerProviderStateMixin {
  late final c = AnimationController(
    vsync: this,
    value: widget.gone ? 1 : 0,
    duration: const Duration(milliseconds: 540),
    reverseDuration: const Duration(milliseconds: 700),
  );
  late final fold = CurvedAnimation(
    parent: c,
    curve: const Interval(.222, 1, curve: Cubic(.65, 0, .35, 1)),
    reverseCurve: const Interval(0, .571, curve: _ease).flipped,
  );
  late final slide = CurvedAnimation(
    parent: c,
    curve: const Interval(0, .593, curve: _ease),
    reverseCurve: const Interval(.114, 1, curve: _spring).flipped,
  );
  late final fade = CurvedAnimation(
    parent: c,
    curve: const Interval(0, .407, curve: _ease),
    reverseCurve: const Interval(.114, .543, curve: _ease).flipped,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      c.duration = c.reverseDuration = Duration.zero;
    }
  }

  @override
  void didUpdateWidget(UndoRow old) {
    super.didUpdateWidget(old);
    if (old.gone == widget.gone) return;
    widget.gone ? c.forward() : c.reverse();
  }

  @override
  void dispose() {
    fold.dispose();
    slide.dispose();
    fade.dispose();
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: c,
    // stays mounted when folded so focus can go back to the trigger on undo
    builder: (context, child) => Visibility(
      visible: !c.isCompleted,
      maintainState: true,
      child: ExcludeFocus(
        excluding: widget.gone,
        child: IgnorePointer(
          ignoring: widget.gone,
          child: ClipRect(
            child: Align(
              alignment: Alignment.topCenter,
              heightFactor: (1 - fold.value).clamp(0.0, 1.0),
              child: Opacity(
                opacity: (1 - fade.value).clamp(0.0, 1.0),
                child: Transform.translate(
                  offset: Offset(-46 * slide.value, 0),
                  child: Transform.scale(
                    scale: 1 - .04 * slide.value,
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
    child: widget.child,
  );
}

// stands in for the source's detail == 0: flutter buttons take no focus on click,
// so a focused button with keyboard highlights was pressed from the keyboard
bool _keyboard() {
  final node = FocusManager.instance.primaryFocus;
  return node != null &&
      node is! FocusScopeNode &&
      FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
}
