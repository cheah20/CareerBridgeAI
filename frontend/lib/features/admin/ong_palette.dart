import 'package:flutter/material.dart';

import '../../app/theme/fiqz_palette.dart';

abstract final class OngPalette {
  static const blue = FiqzPalette.accent;
  static const red = FiqzPalette.red;
  static const amber = FiqzPalette.amber;
  static const green = FiqzPalette.green;
  static const trends = [
    blue,
    Color(0xFF7C3AED),
    Color(0xFFD97706),
    Color(0xFF0891B2),
    FiqzPalette.muted,
    FiqzPalette.red,
  ];
  static const progress = Color(0xFF6D28D9);
  static const dotSize = 12.0;
  static const chartHeight = 184.0;
}
