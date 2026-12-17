import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/glass_tokens.dart';
import '../../app/theme/theme_palettes.dart';

/// Theme chips plus a Light/Dark switch. Used in the top bar and settings.
class ThemePicker extends ConsumerWidget {
  const ThemePicker({super.key, this.autofocus = false});

  final bool autofocus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choice = ref.watch(themeChoiceProvider);
    final notifier = ref.read(themeChoiceProvider.notifier);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final palette in themePalettes)
              _ThemeChip(
                palette: palette,
                selected: palette.id == choice.id,
                autofocus: autofocus && palette.id == choice.id,
                onTap: () => notifier.choose(palette.id),
              ),
          ],
        ),
        const SizedBox(height: 14),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
              value: false,
              icon: Icon(Icons.light_mode_outlined),
              label: Text('Light'),
            ),
            ButtonSegment(
              value: true,
              icon: Icon(Icons.dark_mode_outlined),
              label: Text('Dark'),
            ),
          ],
          selected: {choice.dark},
          onSelectionChanged: (value) => notifier.setDark(value.first),
        ),
      ],
    );
  }
}

class _ThemeChip extends StatelessWidget {
  const _ThemeChip({
    required this.palette,
    required this.selected,
    required this.autofocus,
    required this.onTap,
  });

  final ThemePalette palette;
  final bool selected;
  final bool autofocus;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final colors = palette.swatch;
    return Semantics(
      button: true,
      selected: selected,
      label: '${palette.name} theme${selected ? ', selected' : ''}',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        autofocus: autofocus,
        borderRadius: BorderRadius.circular(12),
        child: Ink(
          width: 88,
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? t.selected : t.row,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? t.accent : t.cardEdge,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            children: [
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: t.cardEdge),
                  // hard stops so each swatch colour reads as its own slice
                  gradient: SweepGradient(
                    colors: [
                      for (final c in colors) ...[c, c],
                    ],
                    stops: [
                      for (var i = 0; i < colors.length; i++) ...[
                        i / colors.length,
                        (i + 1) / colors.length,
                      ],
                    ],
                  ),
                ),
                child: selected
                    ? Icon(
                        Icons.check,
                        size: 16,
                        color: colors.first.computeLuminance() > 0.4
                            ? Colors.black
                            : Colors.white,
                      )
                    : null,
              ),
              const SizedBox(height: 6),
              Text(
                palette.name,
                style: TextStyle(
                  color: t.text,
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Palette button for the top bar; opens the picker under it.
class ThemeButton extends StatelessWidget {
  const ThemeButton({super.key});

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return MenuAnchor(
      // solid panel even when the dark card is see-through
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(
          Color.alphaBlend(t.card, t.sceneBase),
        ),
        side: WidgetStatePropertyAll(BorderSide(color: t.cardEdge)),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(14)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
      menuChildren: const [
        SizedBox(width: 280, child: ThemePicker(autofocus: true)),
      ],
      builder: (context, controller, _) => IconButton(
        tooltip: 'Theme',
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        icon: Icon(Icons.palette_outlined, color: t.textSub),
      ),
    );
  }
}
