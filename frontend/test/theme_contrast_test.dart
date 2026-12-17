import 'dart:math' as math;

import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/app/theme/theme_palettes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _lum(Color c) {
  double ch(int x) {
    final s = x / 255;
    return s <= 0.03928
        ? s / 12.92
        : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
  }

  final v = c.toARGB32();
  return 0.2126 * ch((v >> 16) & 0xFF) +
      0.7152 * ch((v >> 8) & 0xFF) +
      0.0722 * ch(v & 0xFF);
}

double _ratio(Color a, Color b) {
  final la = _lum(a);
  final lb = _lum(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

// Translucent cards are blended over sceneBase the way the scene draws them.
Color _cardOver(GlassTokens t) {
  final fg = t.card.toARGB32();
  final a = ((fg >> 24) & 0xFF) / 255;
  if (a >= 1) return t.card;
  final bg = t.sceneBase.toARGB32();
  int mix(int shift) {
    final f = (fg >> shift) & 0xFF;
    final b = (bg >> shift) & 0xFF;
    return (f * a + b * (1 - a)).round();
  }

  return Color.fromARGB(255, mix(16), mix(8), mix(0));
}

void main() {
  test('ids are unique, oat is the default and matches paper/night', () {
    expect(themePalettes.first.id, 'oat');
    expect(themePalettes.map((p) => p.id).toSet().length, themePalettes.length);
    expect(paletteById('nope').id, 'oat');
    expect(paletteById(null).id, 'oat');
    final oat = paletteById('oat');
    expect(oat.light, same(GlassTokens.paper));
    expect(oat.dark, same(GlassTokens.night));
  });

  for (final p in themePalettes) {
    for (final (mode, t) in [('light', p.light), ('dark', p.dark)]) {
      test('${p.id} $mode contrast', () {
        final card = _cardOver(t);

        void check(String what, Color fg, Color bg, double min) {
          final r = _ratio(fg, bg);
          expect(
            r,
            greaterThanOrEqualTo(min),
            reason: '${p.id} $mode $what is ${r.toStringAsFixed(2)}',
          );
        }

        check('text on card', t.text, card, 4.5);
        check('text on sceneBase', t.text, t.sceneBase, 4.5);
        check('textSub on card', t.textSub, card, 4.5);
        check('textFaint on card', t.textFaint, card, 3);
        check('inkText on ink', t.inkText, t.ink, 4.5);
        check('focusText on focusCard', t.focusText, t.focusCard, 4.5);
        check('focusTextSub on focusCard', t.focusTextSub, t.focusCard, 3);
        check('accent on card', t.accent, card, 3);
        check('link on card', t.link, card, 4.5);
        check('danger on card', t.danger, card, 3);
      });
    }
  }
}
