import 'package:flutter/material.dart';

import '../../app/theme/fathiyah_palette.dart';
import '../../app/theme/fiqz_palette.dart';

typedef SeekerColors = FathiyahPalette;

class FathiyahFrame extends StatelessWidget {
  const FathiyahFrame({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final text = base.textTheme.apply(
      fontFamily: 'Inter',
      bodyColor: SeekerColors.text,
      displayColor: SeekerColors.text,
    );
    return Theme(
      data: base.copyWith(
        colorScheme: const ColorScheme.light(
          primary: SeekerColors.accent,
          onSurface: SeekerColors.text,
          surface: SeekerColors.card,
          error: SeekerColors.red,
          outline: SeekerColors.muted,
        ),
        textTheme: text.copyWith(
          displaySmall: text.displaySmall?.copyWith(
            fontSize: FiqzPalette.heading,
          ),
          bodyMedium: text.bodyMedium?.copyWith(color: SeekerColors.muted),
        ),
        dividerTheme: const DividerThemeData(color: SeekerColors.line),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: SeekerColors.text,
            foregroundColor: SeekerColors.card,
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: SeekerColors.text,
            backgroundColor: SeekerColors.card,
            side: const BorderSide(color: SeekerColors.line),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(foregroundColor: SeekerColors.accent),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: SeekerColors.card,
          hintStyle: const TextStyle(color: SeekerColors.muted),
          labelStyle: const TextStyle(color: SeekerColors.muted),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(FiqzPalette.controlRadius),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(FiqzPalette.controlRadius),
            borderSide: const BorderSide(color: SeekerColors.line),
          ),
        ),
      ),
      child: DefaultTextStyle.merge(style: FiqzPalette.textStyle, child: child),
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
      color: SeekerColors.card,
      border: Border.all(color: SeekerColors.line),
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
      Text(text, style: const TextStyle(color: SeekerColors.muted));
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
