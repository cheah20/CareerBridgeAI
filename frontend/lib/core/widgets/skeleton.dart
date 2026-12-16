import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme/glass_tokens.dart';

/// Grey placeholder shaped like the content that is loading.
// look and motion from lucianlabs.dev/uxui-prompt/#439 (MIT, Seokwoooo)
class Bone extends StatelessWidget {
  const Bone({super.key, this.width, this.height = 12, this.radius = 7});

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: GlassTokens.of(context).row,
      borderRadius: BorderRadius.circular(radius),
    ),
  );
}

/// Three plain rows, for lists without their own bone layout.
class ListBones extends StatelessWidget {
  const ListBones({super.key});

  @override
  Widget build(BuildContext context) => Column(
    spacing: 10,
    children: [for (var i = 0; i < 3; i++) const Bone(height: 64, radius: 14)],
  );
}

/// Waits 1s before showing [bones], then swaps to a timed bar after 10s.
// look and motion from lucianlabs.dev/uxui-prompt/#439 (MIT, Seokwoooo)
class Skeleton extends StatefulWidget {
  const Skeleton(this.bones, {super.key});

  final Widget bones;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton>
    with SingleTickerProviderStateMixin {
  late final _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  );
  final _timers = <Timer>[];
  var _stage = 0;
  var _seconds = 10;

  @override
  void initState() {
    super.initState();
    // quick loads never flash a skeleton
    _timers.add(Timer(const Duration(seconds: 1), () => _go(1)));
    _timers.add(Timer(const Duration(seconds: 10), () => _go(2)));
    _timers.add(
      Timer.periodic(const Duration(seconds: 1), (tick) {
        if (_stage == 2 && mounted) setState(() => _seconds = tick.tick);
      }),
    );
  }

  void _go(int stage) {
    if (!mounted) return;
    setState(() => _stage = stage);
    _shine();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shine();
  }

  // the sweep runs only while bones show and motion is allowed
  void _shine() {
    final on = _stage == 1 && !MediaQuery.disableAnimationsOf(context);
    if (on && !_sweep.isAnimating) _sweep.repeat();
    if (!on && _sweep.isAnimating) _sweep.stop();
  }

  @override
  void dispose() {
    for (final timer in _timers) {
      timer.cancel();
    }
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    if (_stage == 0) return const SizedBox.shrink();
    if (_stage == 2) {
      return Semantics(
        liveRegion: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            const LinearProgressIndicator(),
            Text(
              'Still loading ($_seconds s). This is taking longer than usual.',
              style: TextStyle(color: t.textSub),
            ),
          ],
        ),
      );
    }
    final light = t.brightness == Brightness.light ? .75 : .07;
    return Semantics(
      label: 'Loading',
      liveRegion: true,
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _sweep,
          child: widget.bones,
          builder: (context, bones) => !_sweep.isAnimating
              ? bones!
              : ShaderMask(
                  blendMode: BlendMode.srcATop,
                  shaderCallback: (rect) {
                    // one streak of light, left to right
                    final x = Curves.easeInOut.transform(_sweep.value);
                    final at = -.5 + 2 * x;
                    return LinearGradient(
                      colors: [
                        Colors.white.withValues(alpha: 0),
                        Colors.white.withValues(alpha: light),
                        Colors.white.withValues(alpha: 0),
                      ],
                      stops: [
                        (at - .44).clamp(0, 1),
                        at.clamp(0, 1),
                        (at + .44).clamp(0, 1),
                      ],
                    ).createShader(rect);
                  },
                  child: bones,
                ),
        ),
      ),
    ).fadeIn(MediaQuery.disableAnimationsOf(context));
  }
}

extension on Widget {
  // bones ease in over .5s instead of popping
  Widget fadeIn(bool still) => still
      ? this
      : TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 500),
          curve: Curves.ease,
          builder: (context, v, child) => Opacity(opacity: v, child: child),
          child: this,
        );
}
