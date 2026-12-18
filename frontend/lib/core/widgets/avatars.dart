import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme/glass_tokens.dart';

String _initials(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  if (words.isEmpty) return '?';
  // Split by character so an emoji initial stays whole.
  return words.take(2).map((w) => w.characters.first.toUpperCase()).join();
}

class AvatarStack extends StatelessWidget {
  const AvatarStack({super.key, required this.names, this.size = 28});

  final List<String> names;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (names.isEmpty) return const SizedBox.shrink();
    final t = GlassTokens.of(context);
    final hues = [t.accent, t.success, t.warning, t.danger];
    final shown = math.min(4, names.length);
    final extra = names.length - shown;
    final count = shown + (extra > 0 ? 1 : 0);
    final step = size * .7;
    Widget face(String text, Color color) => Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: t.card, width: size * .07),
      ),
      child: Text(
        text,
        style: TextStyle(
          // Use white text on dark colours and dark text on light ones, such as night colours.
          color: ThemeData.estimateBrightnessForColor(color) == Brightness.dark
              ? Colors.white
              : Colors.black87,
          fontWeight: FontWeight.w700,
          fontSize: math.max(10, size * .36),
          height: 1,
        ),
      ),
    );
    return Semantics(
      label: '${names.length} applicant${names.length == 1 ? '' : 's'}',
      excludeSemantics: true,
      child: Tooltip(
        message: names.join(', '),
        child: SizedBox(
          width: size + (count - 1) * step,
          height: size,
          child: Stack(
            children: [
              for (var i = 0; i < shown; i++)
                Positioned(
                  left: i * step,
                  child: face(_initials(names[i]), hues[i]),
                ),
              if (extra > 0)
                Positioned(
                  left: shown * step,
                  child: face('+$extra', t.textFaint),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
