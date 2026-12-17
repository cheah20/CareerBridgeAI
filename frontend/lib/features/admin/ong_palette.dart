import 'package:flutter/material.dart';

import '../../app/theme/fiqz_palette.dart';
import '../../app/theme/glass_tokens.dart';

abstract final class OngPalette {
  static const red = FiqzPalette.red;
  static const amber = FiqzPalette.amber;
  static const green = FiqzPalette.green;
  // the first and the grey series follow the theme, the rest stay fixed
  static List<Color> trends(GlassTokens t) => [
    t.ink,
    const Color(0xFF7C3AED),
    const Color(0xFFD97706),
    const Color(0xFF0891B2),
    t.textSub,
    FiqzPalette.red,
  ];
  static const progress = Color(0xFF6D28D9);
  static const dotSize = 12.0;
  static const chartHeight = 184.0;
}
