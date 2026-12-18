import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../app/theme/glass_tokens.dart';

mixin Repeat<T extends StatefulWidget> on State<T>, TickerProvider {
  late final ctrl = AnimationController(vsync: this);
  bool _on = false;

  void syncRepeat(Duration period, bool active) {
    ctrl.duration = period;
    final run = active && !MediaQuery.disableAnimationsOf(context);
    if (run == _on) return;
    _on = run;
    run ? ctrl.repeat() : ctrl.stop();
  }

  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }
}

// look and motion from lucianlabs.dev/uxui-prompt/#453 (MIT, Seokwoooo)
class ThinkingText extends StatefulWidget {
  const ThinkingText(
    this.text, {
    super.key,
    this.style,
    this.duration = const Duration(milliseconds: 1900),
  });

  final String text;
  final TextStyle? style;
  final Duration duration;

  @override
  State<ThinkingText> createState() => _ThinkingTextState();
}

class _ThinkingTextState extends State<ThinkingText>
    with SingleTickerProviderStateMixin, Repeat {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    syncRepeat(widget.duration, true);
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final style = (widget.style ?? const TextStyle()).copyWith(
      fontSize: widget.style?.fontSize ?? 14,
      fontWeight: widget.style?.fontWeight ?? FontWeight.w500,
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      return Text(
        widget.text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style.copyWith(color: t.textFaint),
      );
    }
    final faint = t.textFaint;
    final ink = t.text;
    return AnimatedBuilder(
      animation: ctrl,
      builder: (context, _) {
        final v = const Cubic(.45, 0, .55, 1).transform(ctrl.value);
        final center = -.4 + 1.8 * v;
        final lo = (center - .392).clamp(0.0, 1.0);
        final mid = center.clamp(0.0, 1.0);
        final hi = (center + .392).clamp(0.0, 1.0);
        return ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) => ui.Gradient.linear(
            Offset(bounds.left, 0),
            Offset(bounds.right, 0),
            [faint, faint, ink, faint, faint],
            [0, lo, mid, hi, 1],
          ),
          child: Text(
            widget.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.copyWith(color: Colors.white),
          ),
        );
      },
    );
  }
}
