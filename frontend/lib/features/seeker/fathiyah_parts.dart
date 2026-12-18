import 'package:flutter/material.dart';

import '../../app/theme/fathiyah_palette.dart';
import '../../app/theme/fiqz_palette.dart';
import '../../app/theme/glass_tokens.dart';

typedef SeekerColors = FathiyahPalette;

class FathiyahFrame extends StatelessWidget {
  const FathiyahFrame({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final t = GlassTokens.of(context);
    final text = base.textTheme.apply(
      fontFamily: 'Inter',
      bodyColor: t.text,
      displayColor: t.text,
    );
    return Theme(
      data: base.copyWith(
        colorScheme: ColorScheme.light(
          brightness: t.brightness,
          primary: t.ink,
          onPrimary: t.inkText,
          onSurface: t.text,
          surface: t.card,
          error: t.danger,
          outline: t.textSub,
        ),
        textTheme: text.copyWith(
          displaySmall: text.displaySmall?.copyWith(
            fontSize: FiqzPalette.heading,
          ),
          bodyMedium: text.bodyMedium?.copyWith(color: t.textSub),
        ),
        dividerTheme: DividerThemeData(color: t.cardEdge),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: t.text,
            // The card is see-through at night, so the label uses the page colour.
            foregroundColor: t.sceneBase,
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: t.text,
            backgroundColor: t.card,
            side: BorderSide(color: t.cardEdge),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(foregroundColor: t.link),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: t.card,
          hintStyle: TextStyle(color: t.textSub),
          labelStyle: TextStyle(color: t.textSub),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(FiqzPalette.controlRadius),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(FiqzPalette.controlRadius),
            borderSide: BorderSide(color: t.cardEdge),
          ),
        ),
      ),
      child: DefaultTextStyle.merge(
        style: FiqzPalette.textStyle.copyWith(color: t.text),
        child: child,
      ),
    );
  }
}

class FathiyahCard extends StatelessWidget {
  const FathiyahCard({
    super.key,
    required this.title,
    required this.children,
    this.titleStyle = const TextStyle(
      fontSize: FiqzPalette.section,
      fontWeight: FontWeight.w700,
    ),
  });
  final String title;
  final TextStyle titleStyle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(SeekerColors.padding),
    decoration: BoxDecoration(
      color: GlassTokens.of(context).card,
      border: Border.all(color: GlassTokens.of(context).cardEdge),
      borderRadius: BorderRadius.circular(SeekerColors.radius),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SeekerColors.smallGap,
      children: [
        Text(title, style: titleStyle),
        ...children,
      ],
    ),
  );
}

class FathiyahMuted extends StatelessWidget {
  const FathiyahMuted(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: TextStyle(color: GlassTokens.of(context).textSub));
}

Widget seekerTag(String label, Color color, Color fill) => DecoratedBox(
  decoration: BoxDecoration(
    color: fill,
    borderRadius: BorderRadius.circular(FiqzPalette.pillRadius),
  ),
  child: Padding(
    padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 10),
    child: Text(
      label,
      style: TextStyle(color: color, fontWeight: FontWeight.w600),
    ),
  ),
);
