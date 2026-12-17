import 'dart:math' as math;
import 'dart:ui' as ui;

import '../../app/theme/status_palette.dart';

import 'package:flutter/material.dart';

import '../../app/theme/glass_tokens.dart';
import '../layout/breakpoints.dart';

/// Page background. Plain paper in light mode; slow-moving soft light in dark mode.
/// Guest pages pass [aurora] for the slow amber bands.
class SceneBackground extends StatefulWidget {
  const SceneBackground({super.key, this.aurora = false, this.photo = false});

  /// Draw the aurora bands instead of the default blobs.
  final bool aurora;

  /// Show the city photo, kept subtle under the bands.
  final bool photo;

  @override
  State<SceneBackground> createState() => _SceneBackgroundState();
}

class _SceneBackgroundState extends State<SceneBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _drift = AnimationController(
    vsync: this,
    // the aurora has to visibly move; the app background stays slow
    duration: Duration(seconds: widget.aurora ? 8 : 20),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final t = GlassTokens.of(context);
    final active = widget.aurora
        ? t.sceneBands.isNotEmpty
        : t.sceneBlobs.isNotEmpty;
    if (!active || MediaQuery.disableAnimationsOf(context)) {
      _drift.stop();
    } else if (!_drift.isAnimating) {
      _drift.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    if (widget.aurora) {
      if (t.sceneBands.isEmpty) return ColoredBox(color: t.sceneBase);
      final compact = ScreenSize.of(context).isCompact;
      return Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: t.sceneBase),
          if (widget.photo)
            Opacity(
              opacity: t.brightness == Brightness.light ? 0.22 : 0.45,
              child: const PhotoBackground(),
            ),
          RepaintBoundary(
            child: CustomPaint(
              painter: _BandPainter(t.sceneBands, compact, _drift),
            ),
          ),
          ColoredBox(color: t.sceneVeil),
        ],
      );
    }
    if (t.sceneBlobs.isEmpty) return ColoredBox(color: t.sceneBase);
    final scene = RepaintBoundary(
      child: CustomPaint(painter: _BlobPainter(t.sceneBase, t.sceneBlobs)),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: t.sceneBase),
        AnimatedBuilder(
          animation: _drift,
          child: scene,
          builder: (context, child) {
            final v = Curves.easeInOut.transform(_drift.value);
            return FractionalTranslation(
              translation: Offset(-0.02 + 0.04 * v, 0.015 - 0.03 * v),
              child: Transform.scale(scale: 1.08, child: child),
            );
          },
        ),
        ColoredBox(color: t.sceneVeil),
      ],
    );
  }
}

class _BlobPainter extends CustomPainter {
  _BlobPainter(this.base, this.blobs);

  final Color base;
  final List<SceneBlob> blobs;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = base);
    for (final blob in blobs) {
      final rect = Rect.fromLTWH(
        blob.bounds.left * size.width,
        blob.bounds.top * size.height,
        blob.bounds.width * size.width,
        blob.bounds.height * size.height,
      );
      // Draw a unit circle stretched into the blob's ellipse, fading to transparent.
      canvas.save();
      canvas.translate(rect.center.dx, rect.center.dy);
      canvas.scale(rect.width / 2, rect.height / 2);
      final paint = Paint()
        ..shader = ui.Gradient.radial(
          Offset.zero,
          1,
          [
            blob.color,
            blob.color.withValues(alpha: blob.color.a * 0.55),
            blob.color.withValues(alpha: 0),
          ],
          [0, 0.45, 1],
        );
      canvas.drawCircle(Offset.zero, 1, paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_BlobPainter old) =>
      old.base != base || old.blobs != blobs;
}

class _BandPainter extends CustomPainter {
  _BandPainter(this.bands, this.compact, this.drift) : super(repaint: drift);

  final List<Color> bands;
  final bool compact;
  final Animation<double> drift;

  static const _centers = [0.20, 0.43, 0.65, 0.84];
  static const _thickness = [0.30, 0.38, 0.36, 0.30];
  static const _amps = [0.12, 0.14, 0.11, 0.13];
  static const _freqs = [1.05, 0.8, 1.3, 0.95];
  static const _speeds = [1.0, -0.75, 0.65, -0.55];
  static const _starts = [0.4, 1.9, 3.3, 4.9];

  final _path = Path();
  Size? _paintSize;
  List<Paint> _paints = const [];

  void _prepare(Size size) {
    if (_paintSize == size) return;
    _paintSize = size;
    final grow = compact ? 1.15 : 1.0;
    final paints = <Paint>[];
    for (var i = 0; i < bands.length; i++) {
      final k = i % _centers.length;
      final mid = _centers[k] * size.height;
      final half = _thickness[k] * grow * size.height / 2;
      final amp = _amps[k] * size.height;
      final c = bands[i];
      paints.add(
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, mid - half - amp),
            Offset(0, mid + half + amp),
            [c.withValues(alpha: 0), c, c.withValues(alpha: 0)],
            const [0, 0.5, 1],
          ),
      );
    }
    _paints = paints;
  }

  @override
  void paint(Canvas canvas, Size size) {
    _prepare(size);
    final grow = compact ? 1.15 : 1.0;
    final phase = drift.value * math.pi * 2;
    final left = -size.width * 0.05;
    final span = size.width * 1.1;
    const steps = 24;
    for (var i = 0; i < bands.length; i++) {
      final k = i % _centers.length;
      final mid = _centers[k] * size.height;
      final half = _thickness[k] * grow * size.height / 2;
      final amp = _amps[k] * size.height;
      final freq = _freqs[k] * math.pi * 2;
      final shift = _starts[k] + phase * _speeds[k];
      _path.reset();
      for (var j = 0; j <= steps; j++) {
        final u = j / steps;
        final x = left + u * span;
        final y = mid - half + amp * math.sin(u * freq + shift);
        if (j == 0) {
          _path.moveTo(x, y);
        } else {
          _path.lineTo(x, y);
        }
      }
      for (var j = steps; j >= 0; j--) {
        final u = j / steps;
        final x = left + u * span;
        final y = mid + half + amp * math.sin(u * freq + shift + 0.35);
        _path.lineTo(x, y);
      }
      _path.close();
      canvas.drawPath(_path, _paints[i]);
    }
  }

  @override
  bool shouldRepaint(_BandPainter old) =>
      old.bands != bands || old.compact != compact;
}

/// Frosted bar: whatever scrolls under it shows through, blurred.
class GlassBar extends StatelessWidget {
  const GlassBar({
    super.key,
    required this.child,
    this.border = const Border(),
    this.radius = 0,
    this.color,
  });

  final Widget child;
  final BoxBorder border;
  final double radius;

  /// Defaults to the theme's bar colour.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: t.blurSigma, sigmaY: t.blurSigma),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color ?? t.bar,
            border: border,
            borderRadius: radius > 0 ? BorderRadius.circular(radius) : null,
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Background photo for the public pages.
class PhotoBackground extends StatelessWidget {
  const PhotoBackground({super.key});

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: StatusPalette.photoBackground),
        ImageFiltered(
          imageFilter: ui.ImageFilter.blur(
            sigmaX: 3,
            sigmaY: 3,
            tileMode: TileMode.clamp,
          ),
          child: const Image(
            image: AssetImage('web/background/kl-skyline.jpg'),
            fit: BoxFit.cover,
            alignment: Alignment(-0.2, 0),
          ),
        ),
        const ColoredBox(color: StatusPalette.photoVeil),
      ],
    );
  }
}

/// A plain card with a thin border.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.selected = false,
    this.radius = 16,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;

  /// Brighter "lifted" glass for the selected item.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return _GlassSurface(
      color: selected ? t.selected : t.card,
      edge: selected ? t.text.withValues(alpha: 0.25) : t.cardEdge,
      highlight: t.highlight,
      radius: radius,
      padding: padding,
      child: child,
    );
  }
}

class _GlassSurface extends StatelessWidget {
  const _GlassSurface({
    required this.color,
    required this.edge,
    required this.highlight,
    required this.radius,
    required this.padding,
    required this.child,
  });

  final Color color;
  final Color edge;
  final Color highlight;
  final double radius;
  final EdgeInsetsGeometry padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: BorderSide(color: edge),
      ),
      child: Container(
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              highlight.withValues(alpha: highlight.a * 0.35),
              highlight.withValues(alpha: 0),
            ],
            stops: const [0, 0.08],
          ),
        ),
        padding: padding,
        child: child,
      ),
    );
  }
}

/// The one dark card per page (e.g. "Upcoming interview").
class FocusCard extends StatelessWidget {
  const FocusCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        gradient: RadialGradient(
          center: const Alignment(-1.1, -1.3),
          radius: 1.1,
          colors: [t.focusGlow, t.focusCard],
        ),
      ),
      padding: const EdgeInsets.all(20),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: t.focusText),
        child: child,
      ),
    );
  }
}
