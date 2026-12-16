import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/tooltips.dart';
import 'glass_tokens.dart';

enum GlassStyle { paper, night }

/// Light or dark (default: light).
final glassStyleProvider = NotifierProvider<GlassStyleNotifier, GlassStyle>(
  GlassStyleNotifier.new,
);

class GlassStyleNotifier extends Notifier<GlassStyle> {
  @override
  GlassStyle build() => GlassStyle.paper;

  void toggle() =>
      state = state == GlassStyle.paper ? GlassStyle.night : GlassStyle.paper;
}

GlassTokens tokensFor(GlassStyle style) => switch (style) {
  GlassStyle.paper => GlassTokens.paper,
  GlassStyle.night => GlassTokens.night,
};

const appFont = 'Inter';

/// Material 3 theme with our colours and font.
ThemeData buildAppTheme(GlassTokens t) {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: t.accent,
        brightness: t.brightness,
      ).copyWith(
        primary: t.ink,
        onPrimary: t.inkText,
        secondary: t.accent,
        surface: t.sceneBase,
        onSurface: t.text,
        onSurfaceVariant: t.textSub,
        outline: t.cardEdge,
        outlineVariant: t.cardEdge,
        error: t.danger,
      );

  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: appFont,
  );
  final text = base.textTheme.apply(
    bodyColor: t.text,
    displayColor: t.text,
    fontFamily: appFont,
  );

  const figures = [FontFeature.tabularFigures()];
  final bodyStyle = text.bodyLarge?.copyWith(
    fontFeatures: figures,
    fontSize: 16,
    fontWeight: FontWeight.w400,
    height: 1.5,
  );

  final pillShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(10),
  );
  const buttonPadding = EdgeInsets.symmetric(horizontal: 18, vertical: 14);
  const buttonText = TextStyle(
    fontFamily: appFont,
    fontWeight: FontWeight.w700,
    fontSize: 14,
  );

  return base.copyWith(
    scaffoldBackgroundColor: t.sceneBase,
    extensions: [t],
    dataTableTheme: DataTableThemeData(
      dataTextStyle: text.bodyMedium?.copyWith(
        color: t.textSub,
        fontSize: 14,
        fontFeatures: figures,
      ),
    ),
    textTheme: text.copyWith(
      displayLarge: text.displayLarge?.copyWith(fontSize: 34),
      displayMedium: text.displayMedium?.copyWith(fontSize: 34),
      displaySmall: text.displaySmall?.copyWith(
        fontWeight: FontWeight.w700,
        fontSize: 34,
        letterSpacing: -0.6,
        height: 1.12,
      ),
      headlineLarge: text.headlineLarge?.copyWith(fontSize: 34),
      headlineMedium: text.headlineMedium?.copyWith(fontSize: 28),
      headlineSmall: text.headlineSmall?.copyWith(
        fontSize: 28,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
      ),
      titleLarge: text.titleLarge?.copyWith(fontSize: 20),
      titleMedium: bodyStyle,
      titleSmall: text.titleSmall?.copyWith(fontSize: 14),
      bodyLarge: bodyStyle,
      bodyMedium: text.bodyMedium?.copyWith(
        fontFeatures: figures,
        color: t.textSub,
        fontSize: 16,
        height: 1.5,
      ),
      bodySmall: text.bodySmall?.copyWith(fontSize: 13, fontFeatures: figures),
      labelLarge: text.labelLarge?.copyWith(fontSize: 14),
      labelMedium: text.labelMedium?.copyWith(fontSize: 13),
      labelSmall: text.labelSmall?.copyWith(
        color: t.textFaint,
        fontSize: 13,
        letterSpacing: 0,
      ),
    ),
    cardTheme: CardThemeData(
      margin: EdgeInsets.zero,
      color: t.card,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: t.cardEdge),
      ),
    ),
    iconTheme: IconThemeData(color: t.textSub, size: 20),
    dividerTheme: DividerThemeData(color: t.cardEdge, thickness: 1, space: 1),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: t.ink,
        foregroundColor: t.inkText,
        shape: pillShape,
        padding: buttonPadding,
        minimumSize: const Size(0, 44),
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: t.text,
        backgroundColor: t.card,
        side: const BorderSide(color: Color(0xFFCBD2DC)),
        shape: pillShape,
        padding: buttonPadding,
        minimumSize: const Size(0, 44),
        textStyle: buttonText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: t.text,
        textStyle: buttonText,
        shape: pillShape,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: t.row,
      hintStyle: TextStyle(color: t.textFaint),
      labelStyle: TextStyle(color: t.textSub),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: t.cardEdge),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: t.cardEdge),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: t.accent, width: 1.5),
      ),
    ),
    // bubble from lucianlabs.dev/uxui-prompt/#437: sits above with an arrow
    tooltipTheme: TooltipThemeData(
      // dark bubble by day, raised light-on-dark bubble with a ring at night
      decoration: ShapeDecoration(
        color: t.brightness == Brightness.light ? t.text : t.row,
        shape: const ArrowBubble(),
        shadows: [
          if (t.brightness == Brightness.dark)
            BoxShadow(color: t.cardEdge, spreadRadius: 1),
          BoxShadow(
            color: t.shadowStrong,
            offset: const Offset(0, 8),
            blurRadius: 20,
            spreadRadius: -8,
          ),
        ],
      ),
      constraints: const BoxConstraints(minHeight: 32),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      verticalOffset: 30,
      preferBelow: false,
      waitDuration: const Duration(milliseconds: 400),
      exitDuration: const Duration(milliseconds: 100),
      textStyle: TextStyle(
        inherit: false,
        color: t.brightness == Brightness.light ? t.card : t.text,
        fontSize: 13,
        fontWeight: FontWeight.w600,
        fontFamily: appFont,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: t.focusCard,
      showDragHandle: true,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: t.focusCard,
      surfaceTintColor: Colors.transparent,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          color: states.contains(WidgetState.disabled)
              ? t.focusTextSub
              : t.focusText,
          fontFamily: appFont,
          decoration: states.contains(WidgetState.focused)
              ? TextDecoration.underline
              : TextDecoration.none,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w400,
        ),
      ),
      textStyle: TextStyle(color: t.focusText, fontFamily: appFont),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}

class OwnerPageTheme extends StatelessWidget {
  const OwnerPageTheme({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final tokens = GlassTokens.of(context);
    final focus = BorderSide(color: tokens.accent, width: 2);
    final focusFill = tokens.accent.withValues(alpha: 0.24);

    ButtonStyle focusStyle(ButtonStyle? style) =>
        (style ?? const ButtonStyle()).copyWith(
          foregroundBuilder: (context, states, child) {
            if (!states.contains(WidgetState.focused)) return child!;
            final shape =
                style?.shape?.resolve(states) ??
                const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(10)),
                );
            return DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: ShapeDecoration(shape: shape.copyWith(side: focus)),
              child: child,
            );
          },
          overlayColor: WidgetStateProperty.resolveWith((states) {
            return states.contains(WidgetState.focused)
                ? focusFill
                : style?.overlayColor?.resolve(states);
          }),
        );

    TextStyle? figures(TextStyle? style) =>
        style?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

    return Theme(
      data: base.copyWith(
        focusColor: focusFill,
        textSelectionTheme: TextSelectionThemeData(
          cursorColor: tokens.accent,
          selectionColor: tokens.accent.withValues(alpha: 0.28),
          selectionHandleColor: tokens.accent,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: focusStyle(base.filledButtonTheme.style),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: focusStyle(base.outlinedButtonTheme.style),
        ),
        textButtonTheme: TextButtonThemeData(
          style: focusStyle(base.textButtonTheme.style),
        ),
        iconButtonTheme: IconButtonThemeData(
          style: focusStyle(base.iconButtonTheme.style).copyWith(
            side: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.focused) ? focus : null,
            ),
          ),
        ),
        // the chosen segment is a raised card, the rest sit on the track
        segmentedButtonTheme: SegmentedButtonThemeData(
          style: focusStyle(base.segmentedButtonTheme.style).copyWith(
            backgroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? tokens.card
                  : tokens.row,
            ),
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? tokens.text
                  : tokens.textFaint,
            ),
          ),
        ),
        dataTableTheme: base.dataTableTheme.copyWith(
          headingRowColor: WidgetStatePropertyAll(tokens.row),
          headingTextStyle: base.textTheme.bodySmall?.copyWith(
            color: tokens.textSub,
            fontWeight: FontWeight.w600,
          ),
          dataTextStyle: figures(
            base.textTheme.bodyMedium?.copyWith(fontSize: 14, height: 1.35),
          ),
        ),
        textTheme: base.textTheme.copyWith(
          bodyLarge: figures(base.textTheme.bodyLarge),
          bodyMedium: figures(base.textTheme.bodyMedium),
          bodySmall: figures(base.textTheme.bodySmall),
          headlineSmall: figures(base.textTheme.headlineSmall),
          displaySmall: figures(base.textTheme.displaySmall),
        ),
      ),
      child: child,
    );
  }
}

class OwnerFocusRing extends StatefulWidget {
  const OwnerFocusRing({super.key, required this.child});

  final Widget child;

  @override
  State<OwnerFocusRing> createState() => _OwnerFocusRingState();
}

class _OwnerFocusRingState extends State<OwnerFocusRing> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    if (context.findAncestorWidgetOfExactType<OwnerPageTheme>() == null) {
      return widget.child;
    }
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: _focused
              ? Border.all(color: GlassTokens.of(context).accent, width: 2)
              : null,
          borderRadius: BorderRadius.circular(8),
        ),
        child: widget.child,
      ),
    );
  }
}
