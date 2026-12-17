import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// All app colours in one place. [GlassTokens.paper] is the default.
/// Use `GlassTokens.of(context)` to read them.
@immutable
class GlassTokens extends ThemeExtension<GlassTokens> {
  const GlassTokens({
    required this.brightness,
    required this.text,
    required this.textSub,
    required this.textFaint,
    required this.shell,
    required this.shellEdge,
    required this.bar,
    required this.card,
    required this.cardEdge,
    required this.highlight,
    required this.row,
    required this.selected,
    required this.accent,
    required this.focusCard,
    required this.focusText,
    required this.focusTextSub,
    required this.focusGlow,
    required this.ink,
    required this.inkText,
    required this.success,
    required this.successSoft,
    required this.warning,
    required this.danger,
    required this.sceneBase,
    required this.sceneBlobs,
    required this.sceneBands,
    required this.sceneVeil,
    required this.blurSigma,
  });

  final Brightness brightness;

  // Text.
  final Color text;
  final Color textSub;
  final Color textFaint;

  // Side menu.
  final Color shell;
  final Color shellEdge;

  // Frosted glass for the top bar and the open side menu (content scrolls under it).
  final Color bar;

  // Cards.
  final Color card;
  final Color cardEdge;
  final Color highlight;
  final Color row;
  final Color selected;

  // Links and small highlights.
  final Color accent;

  // The one dark card per page (e.g. "Upcoming interview").
  final Color focusCard;
  final Color focusText;
  final Color focusTextSub;
  final Color focusGlow;

  // Main button.
  final Color ink;
  final Color inkText;

  // Green = you have it, amber = points you can add, red = problem.
  final Color success;
  final Color successSoft;
  final Color warning;
  final Color danger;

  // Background behind everything.
  final Color sceneBase;
  final List<SceneBlob> sceneBlobs;
  final List<Color> sceneBands;
  final Color sceneVeil;

  /// Blur used by the glass bars.
  final double blurSigma;

  // Drop shadows for floating bits (tooltip, dialog, sliding tab).
  Color get shadow => brightness == Brightness.light
      ? const Color(0x24281E50)
      : const Color(0x73000000);
  Color get shadowStrong => brightness == Brightness.light
      ? const Color(0x4D281E50)
      : const Color(0xB8000000);

  // ink can sit just under 4.5:1 on a card, so text links get pulled toward text
  Color get link {
    final back = Color.alphaBlend(card, sceneBase);
    double ratio(Color c) {
      final a = c.computeLuminance(), b = back.computeLuminance();
      return (a > b ? a + .05 : b + .05) / (a > b ? b + .05 : a + .05);
    }

    for (var i = 0; i <= 20; i++) {
      final c = Color.lerp(ink, text, i / 20)!;
      if (ratio(c) >= 4.5) return c;
    }
    return text;
  }

  // soft fill for warning notes; the body text stays [text]
  Color get warningSoft =>
      Color.alphaBlend(warning.withValues(alpha: .1), card);

  /// Light: oatmilk latte with atomic orange. All text is 4.5:1 or more.
  static const paper = GlassTokens(
    brightness: Brightness.light,
    text: Color(0xFF2A2118),
    textSub: Color(0xFF5E5447),
    textFaint: Color(0xFF6B6052),
    shell: Color(0xFFF7F6EF),
    shellEdge: Color(0xFFE0D4BC),
    bar: Color(0xA8F7F6EF),
    card: Color(0xFFF7F6EF),
    cardEdge: Color(0xFFE0D4BC),
    highlight: Color(0x00FFFFFF),
    row: Color(0xFFEBEBDF),
    selected: Color(0xFFFBE3D2),
    accent: Color(0xFFE9631A),
    focusCard: Color(0xFF2A2118),
    focusText: Color(0xFFEBEBDF),
    focusTextSub: Color(0xFFD3C8B6),
    focusGlow: Color(0xFF5A2E12),
    ink: Color(0xFFC24E12),
    inkText: Color(0xFFFFFBF5),
    success: Color(0xFF04694B),
    successSoft: Color(0xFFE6F4EE),
    warning: Color(0xFF8A4B06),
    danger: Color(0xFFA3231B),
    sceneBase: Color(0xFFEDE5D3),
    sceneBlobs: [],
    sceneBands: paperBands,
    sceneVeil: Color(0x00000000),
    blurSigma: 16,
  );

  /// Dark: smoky glass over soft purple and teal light.
  static const night = GlassTokens(
    brightness: Brightness.dark,
    text: Color(0xFFF2F2F4),
    textSub: Color(0xFFC4C6CF),
    textFaint: Color(0xFF9EA1AE),
    shell: Color(0x8C12141C),
    shellEdge: Color(0x1FFFFFFF),
    bar: Color(0x9912141C),
    card: Color(0x8C1E1F26),
    cardEdge: Color(0x1FFFFFFF),
    highlight: Color(0x2EFFFFFF),
    row: Color(0x0FFFFFFF),
    selected: Color(0x24FFFFFF),
    accent: Color(0xFFFF8A4C),
    focusCard: Color(0xE6070A14),
    focusText: Color(0xFFF2F2F4),
    focusTextSub: Color(0xFFB4B8C4),
    focusGlow: Color(0x993B2A7A),
    ink: Color(0xFFF2F2F4),
    inkText: Color(0xFF0B1020),
    success: Color(0xFF5FD7A5),
    successSoft: Color(0x245FD7A5),
    warning: Color(0xFFFFC46B),
    danger: Color(0xFFFF8A80),
    sceneBase: Color(0xFF0B1020),
    sceneBlobs: nightScene,
    sceneBands: nightBands,
    sceneVeil: Color(0x00000000),
    blurSigma: 24,
  );

  /// Soft purple and teal glow for dark mode.
  static const nightScene = <SceneBlob>[
    SceneBlob(Rect.fromLTWH(-0.15, -0.20, 0.75, 0.75), Color(0xB33B2A7A)),
    SceneBlob(Rect.fromLTWH(0.50, 0.40, 0.70, 0.80), Color(0xA60D4F6E)),
  ];

  /// Warm oatmilk, orange and amber bands for light mode.
  static const paperBands = <Color>[
    Color(0xB3FFD8A8),
    Color(0x99F39C3C),
    Color(0x8CE2541A),
    Color(0x99F7C66B),
  ];

  /// Deep amber and burnt orange bands for dark mode.
  static const nightBands = <Color>[
    Color(0x998A3A12),
    Color(0x80D9621F),
    Color(0x66FF9A5A),
    Color(0x80B8740F),
  ];

  static GlassTokens of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<GlassTokens>() ??
        (theme.brightness == Brightness.dark ? night : paper);
  }

  @override
  GlassTokens copyWith() => this;

  @override
  GlassTokens lerp(covariant GlassTokens? other, double t) {
    if (other == null) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    return GlassTokens(
      brightness: t < 0.5 ? brightness : other.brightness,
      text: c(text, other.text),
      textSub: c(textSub, other.textSub),
      textFaint: c(textFaint, other.textFaint),
      shell: c(shell, other.shell),
      shellEdge: c(shellEdge, other.shellEdge),
      bar: c(bar, other.bar),
      card: c(card, other.card),
      cardEdge: c(cardEdge, other.cardEdge),
      highlight: c(highlight, other.highlight),
      row: c(row, other.row),
      selected: c(selected, other.selected),
      accent: c(accent, other.accent),
      focusCard: c(focusCard, other.focusCard),
      focusText: c(focusText, other.focusText),
      focusTextSub: c(focusTextSub, other.focusTextSub),
      focusGlow: c(focusGlow, other.focusGlow),
      ink: c(ink, other.ink),
      inkText: c(inkText, other.inkText),
      success: c(success, other.success),
      successSoft: c(successSoft, other.successSoft),
      warning: c(warning, other.warning),
      danger: c(danger, other.danger),
      sceneBase: c(sceneBase, other.sceneBase),
      sceneBlobs: t < 0.5 ? sceneBlobs : other.sceneBlobs,
      sceneBands: t < 0.5 ? sceneBands : other.sceneBands,
      sceneVeil: c(sceneVeil, other.sceneVeil),
      blurSigma: lerpDouble(blurSigma, other.blurSigma, t)!,
    );
  }
}

/// One soft colour shape in the background.
@immutable
class SceneBlob {
  const SceneBlob(this.bounds, this.color);

  /// Position and size as fractions of the screen (0 to 1, may go past the edges).
  final Rect bounds;
  final Color color;
}

extension SectionHeadingText on TextTheme {
  TextStyle? get sectionHeading => titleLarge?.copyWith(
    fontSize: 20,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.15,
    height: 1.5,
  );
}

abstract final class SkillGapTokens {
  static const radius = BorderRadius.all(Radius.circular(8));
  static const cellPadding = EdgeInsets.all(16);
  static const rowPadding = EdgeInsets.symmetric(horizontal: 16, vertical: 8);
  static const slotPadding = EdgeInsets.symmetric(horizontal: 12, vertical: 10);
  static const compactPadding = EdgeInsets.symmetric(
    horizontal: 12,
    vertical: 6,
  );
  static const sectionGap = 16.0;
  static const gap = 6.0;
  static const barHeight = 6.0;
  static const outlineWidth = 1.5;
  static const dash = 5.0;
}
