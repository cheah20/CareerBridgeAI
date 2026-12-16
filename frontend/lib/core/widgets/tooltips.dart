import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Shows a control's tooltip when it gets keyboard focus; Esc hides it.
// look and motion from lucianlabs.dev/uxui-prompt/#437 (MIT, Seokwoooo)
class TooltipOnFocus extends StatefulWidget {
  const TooltipOnFocus({super.key, required this.child});

  final Widget child;

  @override
  State<TooltipOnFocus> createState() => _TooltipOnFocusState();
}

class _TooltipOnFocusState extends State<TooltipOnFocus> {
  FocusNode? _last;
  Timer? _wait;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_moved);
    HardwareKeyboard.instance.addHandler(_key);
  }

  @override
  void dispose() {
    _wait?.cancel();
    FocusManager.instance.removeListener(_moved);
    HardwareKeyboard.instance.removeHandler(_key);
    super.dispose();
  }

  void _moved() {
    final node = FocusManager.instance.primaryFocus;
    if (node == _last) return;
    _last = node;
    _wait?.cancel();
    // pointer focus already gets the hover tooltip
    if (FocusManager.instance.highlightMode != FocusHighlightMode.traditional) {
      return;
    }
    Tooltip.dismissAllToolTips();
    // same 400ms wait as hovering
    _wait = Timer(const Duration(milliseconds: 400), () {
      node?.context
          ?.findAncestorStateOfType<TooltipState>()
          ?.ensureTooltipVisible();
    });
  }

  // only swallow Esc when a tooltip was open, so dialogs still close on Esc
  bool _key(KeyEvent event) =>
      event is KeyDownEvent &&
      event.logicalKey == LogicalKeyboardKey.escape &&
      Tooltip.dismissAllToolTips();

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Rounded bubble with a small arrow pointing down at its control.
// look and motion from lucianlabs.dev/uxui-prompt/#437 (MIT, Seokwoooo)
class ArrowBubble extends ShapeBorder {
  const ArrowBubble({this.radius = 9, this.arrow = 6});

  final double radius;
  final double arrow;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.only(bottom: arrow);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final body = Rect.fromLTRB(
      rect.left,
      rect.top,
      rect.right,
      rect.bottom - arrow,
    );
    final mid = rect.center.dx;
    return Path()
      ..addRRect(RRect.fromRectAndRadius(body, Radius.circular(radius)))
      ..moveTo(mid - arrow, body.bottom)
      ..lineTo(mid, rect.bottom)
      ..lineTo(mid + arrow, body.bottom)
      ..close();
  }

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  bool operator ==(Object other) =>
      other is ArrowBubble && other.radius == radius && other.arrow == arrow;

  @override
  int get hashCode => Object.hash(radius, arrow);

  @override
  ShapeBorder scale(double t) =>
      ArrowBubble(radius: radius * t, arrow: arrow * t);
}
