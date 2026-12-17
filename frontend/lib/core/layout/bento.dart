import 'package:flutter/material.dart';

import '../widgets/list_parts.dart';
import 'breakpoints.dart';

/// Cards side by side: one fixed height on wide screens, natural heights in
/// columns on medium screens, stacked on phones.
class BentoRow extends StatelessWidget {
  const BentoRow({
    super.key,
    required this.children,
    this.height,
    this.flex = const [],
  });

  final List<Widget> children;
  final double? height;
  final List<int> flex;

  @override
  Widget build(BuildContext context) {
    final size = ScreenSize.of(context);
    if (size.isCompact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Gaps.card,
        children: children,
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        // a 1100px window minus the menu is too narrow for fixed heights
        final fixed = height != null && box.maxWidth >= 900;
        final row = Row(
          crossAxisAlignment: fixed
              ? CrossAxisAlignment.stretch
              : CrossAxisAlignment.start,
          spacing: Gaps.card,
          children: [
            for (final (i, child) in children.indexed)
              Expanded(flex: i < flex.length ? flex[i] : 1, child: child),
          ],
        );
        return fixed ? SizedBox(height: height, child: row) : row;
      },
    );
  }
}

/// Scrolls inside a fixed bento cell instead of overflowing (big text sizes).
class BentoFill extends StatelessWidget {
  const BentoFill({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) =>
        box.hasBoundedHeight ? SingleChildScrollView(child: child) : child,
  );
}
