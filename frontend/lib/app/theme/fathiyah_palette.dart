import 'package:flutter/material.dart';

import 'fiqz_palette.dart';

// Only tag colours live here; surfaces and text come from GlassTokens.
abstract final class FathiyahPalette {
  static const accent = FiqzPalette.accent;
  static const green = FiqzPalette.green;
  static const amber = FiqzPalette.amber;
  static const red = FiqzPalette.red;
  static const greenFill = FiqzPalette.greenBadge;
  static const amberFill = FiqzPalette.amberBadge;
  static const redFill = Color(0xFFFDECEC);
  static const blueFill = Color(0xFFFBE3D2);

  static const padding = FiqzPalette.cardPadding;
  static const radius = FiqzPalette.cardRadius;
  static const gap = FiqzPalette.gutter;
  static const inset = 16.0;
  static const smallGap = FiqzPalette.inputGap;
}
