import 'package:flutter/material.dart';

import '../../app/theme/glass_tokens.dart';

/// Dialog title with a close button on the right; Esc closes too (showDialog).
class ModalTitle extends StatelessWidget {
  const ModalTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Semantics(header: true, namesRoute: true, child: Text(text)),
      ),
      const SizedBox(width: 8),
      IconButton(
        tooltip: 'Close',
        visualDensity: VisualDensity.compact,
        onPressed: () => Navigator.maybePop(context),
        icon: const Icon(Icons.close, size: 20),
      ),
    ],
  );
}

/// Asks once more before an action that cannot be undone.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String detail,
  String action = 'Confirm',
  bool delete = false,
}) async =>
    await showDialog<bool>(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => ConfirmDialog(
        title: title,
        detail: detail,
        action: action,
        delete: delete,
      ),
    ) ??
    false;

// look and motion from lucianlabs.dev/uxui-prompt/#436 (MIT, Seokwoooo)
class ConfirmDialog extends StatefulWidget {
  const ConfirmDialog({
    super.key,
    required this.title,
    required this.detail,
    this.action = 'Confirm',
    this.delete = false,
  });

  final String title;
  final String detail;
  final String action;
  final bool delete;

  @override
  State<ConfirmDialog> createState() => _ConfirmDialogState();
}

class _ConfirmDialogState extends State<ConfirmDialog>
    with TickerProviderStateMixin {
  late final _bin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  );
  late final _gone = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );
  late final _in = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 550),
  )..forward();
  bool _closing = false;
  String _status = '';

  @override
  void dispose() {
    _bin.dispose();
    _gone.dispose();
    _in.dispose();
    super.dispose();
  }

  Future<void> _yes() async {
    if (_closing) return;
    if (!widget.delete) return Navigator.pop(context, true);
    // the bin plays, then the card drops away; reduced motion just waits 200ms
    final still = MediaQuery.disableAnimationsOf(context);
    setState(() => _closing = true);
    if (still) {
      await Future.delayed(const Duration(milliseconds: 200));
    } else {
      await Future.wait([
        _bin.forward().orCancel.catchError((_) {}),
        Future.delayed(const Duration(milliseconds: 1350)),
      ]);
    }
    if (!mounted) return;
    setState(() => _status = 'Deleted');
    if (!still) await _gone.forward().orCancel.catchError((_) {});
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final danger = t.brightness == Brightness.light
        ? const Color(0xFFD9304A)
        : const Color(0xFFE5484D);
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );
    const buttonText = TextStyle(fontSize: 14, fontWeight: FontWeight.w600);
    final close = IconButton(
      tooltip: 'Close',
      visualDensity: VisualDensity.compact,
      onPressed: _closing ? null : () => Navigator.pop(context, false),
      icon: const Icon(Icons.close, size: 20),
    );
    final title = Semantics(
      header: true,
      namesRoute: true,
      child: Text(
        widget.title,
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          color: t.text,
        ),
      ),
    );
    final out = const Cubic(.5, 0, .75, 0);
    final rise = const Cubic(.3, 1.45, .5, 1);
    final still = MediaQuery.disableAnimationsOf(context);
    return PopScope(
      // no Esc or scrim while the bin is playing
      canPop: !_closing,
      child: AnimatedBuilder(
        animation: Listenable.merge([_in, _gone]),
        builder: (context, child) {
          // opens from 14px low at .9, leaves 10px low at .92
          final i = still ? 1.0 : rise.transform(_in.value);
          final o = out.transform(_gone.value);
          final fadeIn = still ? 1.0 : (_in.value * 550 / 300).clamp(0.0, 1.0);
          final fadeOut = Curves.ease.transform((_gone.value / .8).clamp(0, 1));
          return Opacity(
            opacity: (Curves.ease.transform(fadeIn) - fadeOut).clamp(0, 1),
            child: Transform.translate(
              offset: Offset(0, 14 * (1 - i) + 10 * o),
              child: Transform.scale(
                scale: .9 + .1 * i - .08 * o,
                child: child,
              ),
            ),
          );
        },
        child: Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          child: Container(
            width: 296,
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
            decoration: BoxDecoration(
              color: t.brightness == Brightness.light ? t.card : t.row,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(color: t.cardEdge, spreadRadius: 1),
                BoxShadow(
                  color: t.shadowStrong,
                  offset: const Offset(0, 28),
                  blurRadius: 56,
                  spreadRadius: -24,
                ),
                BoxShadow(
                  color: t.shadow,
                  offset: const Offset(0, 4),
                  blurRadius: 12,
                  spreadRadius: -4,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.delete)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _BinTile(progress: _bin, color: danger, paper: t.card),
                      const Spacer(),
                      close,
                    ],
                  ),
                if (widget.delete)
                  title
                else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: title),
                      close,
                    ],
                  ),
                const SizedBox(height: 6),
                Text(
                  widget.detail,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.55,
                    color: t.textSub,
                  ),
                ),
                Semantics(
                  liveRegion: true,
                  label: _status,
                  child: const SizedBox(),
                ),
                const SizedBox(height: 20),
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        // the safe choice gets focus first
                        autofocus: true,
                        onPressed: _closing
                            ? null
                            : () => Navigator.pop(context, false),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(42),
                          shape: buttonShape,
                          foregroundColor: t.text,
                          side: BorderSide(color: t.cardEdge),
                          overlayColor: t.text,
                          textStyle: buttonText,
                        ),
                        child: const Text('Cancel'),
                      ),
                    ),
                    Expanded(
                      child: FilledButton(
                        onPressed: _closing ? null : _yes,
                        style:
                            FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(42),
                              shape: buttonShape,
                              backgroundColor: widget.delete ? danger : t.ink,
                              foregroundColor: widget.delete
                                  ? Colors.white
                                  : t.inkText,
                              disabledBackgroundColor: widget.delete
                                  ? danger
                                  : t.ink,
                              disabledForegroundColor: widget.delete
                                  ? Colors.white
                                  : t.inkText,
                              textStyle: buttonText,
                            ).copyWith(
                              // #436 red hover: darker by day, lighter at night
                              overlayColor: widget.delete
                                  ? WidgetStateProperty.resolveWith(
                                      (states) =>
                                          states.contains(WidgetState.hovered)
                                          ? (t.brightness == Brightness.light
                                                ? const Color(0x40A0001E)
                                                : const Color(0x26FFFFFF))
                                          : null,
                                    )
                                  : null,
                            ),
                        child: Text(widget.action),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// the trash can from #436: lid flips open, a page drops in, the lid snaps shut
class _BinTile extends StatelessWidget {
  const _BinTile({
    required this.progress,
    required this.color,
    required this.paper,
  });

  final Animation<double> progress;
  final Color color;
  final Color paper;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: progress,
    builder: (context, _) {
      final t = progress.value;
      // the whole tile dips when the lid lands
      final bounce = t < .74
          ? 0.0
          : t < .8
          ? 2 * _BinPainter._seg(t, .74, .8, Curves.easeOut)
          : t < .9
          ? 2 - 3 * _BinPainter._seg(t, .8, .9, Curves.easeOut)
          : -1 + _BinPainter._seg(t, .9, 1, Curves.easeOut);
      return Transform.translate(
        offset: Offset(0, bounce),
        child: Container(
          width: 60,
          height: 60,
          margin: const EdgeInsets.only(bottom: 16),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(18),
          ),
          child: CustomPaint(painter: _BinPainter(t, color, paper)),
        ),
      );
    },
  );
}

class _BinPainter extends CustomPainter {
  _BinPainter(this.t, this.color, this.paper);

  final double t;
  final Color color;
  final Color paper;

  // keyframe helper: value of a 0..1 segment of the 1.25s timeline
  static double _seg(double t, double from, double to, Curve curve) =>
      curve.transform(((t - from) / (to - from)).clamp(0.0, 1.0));

  double get _lid {
    const spring = Cubic(.3, 1.3, .5, 1);
    if (t < .22) return -38 * _seg(t, 0, .22, spring);
    if (t < .58) return -38;
    if (t < .74) return -38 + 45 * _seg(t, .58, .74, spring);
    if (t < .86) return 7 - 7 * _seg(t, .74, .86, spring);
    return 0;
  }

  @override
  void paint(Canvas canvas, Size size) {
    // the 32x32 viewBox drawn into the 38px icon box in the tile centre
    canvas.translate((size.width - 38) / 2, (size.height - 38) / 2);
    canvas.scale(38 / 32);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // page falls into the bin, hidden once it passes the rim
    if (t > .14) {
      const fall = Cubic(.5, 0, .6, 1);
      final (y, turn) = t < .26
          ? (
              -14 + 2 * _seg(t, .14, .26, fall),
              -8 + 4 * _seg(t, .14, .26, fall),
            )
          : t < .52
          ? (
              -12 + 21 * _seg(t, .26, .52, fall),
              -4 + 4 * _seg(t, .26, .52, fall),
            )
          : (9 + 5 * _seg(t, .52, .6, fall), 0.0);
      final fade = t < .26 ? _seg(t, .14, .26, Curves.linear) : 1.0;
      canvas.save();
      canvas.clipRect(const Rect.fromLTRB(-10, -30, 42, 10.5));
      canvas.translate(16.5, 4 + y);
      canvas.rotate(turn * 3.1415926 / 180);
      canvas.translate(-16.5, -4);
      final page = Path()
        ..moveTo(12.5, -1.5)
        ..relativeLineTo(5, 0)
        ..relativeLineTo(3, 3)
        ..relativeLineTo(0, 8)
        ..relativeLineTo(-8, 0)
        ..close();
      final ink = Color.from(
        alpha: color.a * fade,
        red: color.r,
        green: color.g,
        blue: color.b,
      );
      canvas.drawPath(page, Paint()..color = paper.withValues(alpha: fade));
      canvas.drawPath(
        page,
        Paint.from(line)
          ..color = ink
          ..strokeWidth = 1.5,
      );
      final rule = Paint.from(line)
        ..color = ink
        ..strokeWidth = 1.2;
      canvas.drawLine(const Offset(14.5, 3.5), const Offset(18, 3.5), rule);
      canvas.drawLine(const Offset(14.5, 6), const Offset(18, 6), rule);
      canvas.restore();
    }

    // body squashes when the lid lands
    final (sx, sy) = t < .72
        ? (1.0, 1.0)
        : t < .8
        ? (
            1 + .07 * _seg(t, .72, .8, Curves.easeOut),
            1 - .1 * _seg(t, .72, .8, Curves.easeOut),
          )
        : t < .9
        ? (
            1.07 - .1 * _seg(t, .8, .9, Curves.easeOut),
            .9 + .14 * _seg(t, .8, .9, Curves.easeOut),
          )
        : (
            .97 + .03 * _seg(t, .9, 1, Curves.easeOut),
            1.04 - .04 * _seg(t, .9, 1, Curves.easeOut),
          );
    canvas.save();
    canvas.translate(16, 27);
    canvas.scale(sx, sy);
    canvas.translate(-16, -27);
    final body = Path()
      ..moveTo(8, 10.5)
      ..lineTo(9.3, 25.1)
      ..arcToPoint(
        const Offset(11.7, 27.3),
        radius: const Radius.circular(2.4),
        clockwise: false,
      )
      ..lineTo(20.3, 27.3)
      ..arcToPoint(
        const Offset(22.7, 25.1),
        radius: const Radius.circular(2.4),
        clockwise: false,
      )
      ..lineTo(24, 10.5);
    canvas.drawPath(body, line);
    canvas.drawLine(const Offset(13.5, 15), const Offset(13.5, 22.5), line);
    canvas.drawLine(const Offset(18.5, 15), const Offset(18.5, 22.5), line);
    canvas.restore();

    // lid hinges on its left end
    canvas.save();
    canvas.translate(6, 9.5);
    canvas.rotate(_lid * 3.1415926 / 180);
    canvas.translate(-6, -9.5);
    canvas.drawLine(const Offset(5.5, 9.5), const Offset(26.5, 9.5), line);
    final handle = Path()
      ..moveTo(12.5, 9)
      ..lineTo(12.5, 7)
      ..arcToPoint(const Offset(14, 5.5), radius: const Radius.circular(1.5))
      ..lineTo(18, 5.5)
      ..arcToPoint(const Offset(19.5, 7), radius: const Radius.circular(1.5))
      ..lineTo(19.5, 9);
    canvas.drawPath(handle, line);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BinPainter old) =>
      old.t != t || old.color != color || old.paper != paper;
}
