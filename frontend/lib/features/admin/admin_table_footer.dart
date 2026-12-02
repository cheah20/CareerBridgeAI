import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/glass_tokens.dart';

class AdminTableFooter extends StatelessWidget {
  const AdminTableFooter({
    super.key,
    required this.total,
    required this.noun,
    this.plural,
    required this.page,
    required this.pageSize,
    required this.sizes,
    required this.onPage,
    this.onSize,
  });

  final int total;
  final String noun;
  final String? plural;
  final int page;
  final int pageSize;
  final List<int> sizes;
  final ValueChanged<int>? onPage;
  final ValueChanged<int>? onSize;

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final last = total == 0 ? 0 : (total - 1) ~/ pageSize;
    final current = page.clamp(0, last);
    final muted = TextStyle(
      fontFamily: appFont,
      fontSize: 13,
      color: tokens.textSub,
    );
    const padding = EdgeInsets.symmetric(horizontal: 24, vertical: 12);
    if (last == 0) {
      return Padding(
        padding: padding,
        child: Text(
          '$total ${total == 1 ? noun : plural ?? '${noun}s'}',
          style: muted,
        ),
      );
    }

    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(6),
    );
    final style = OutlinedButton.styleFrom(
      minimumSize: const Size(32, 32),
      maximumSize: const Size(double.infinity, 32),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
      foregroundColor: tokens.text,
      disabledForegroundColor: tokens.textFaint,
      side: BorderSide(color: tokens.cardEdge),
      shape: shape,
      textStyle: muted.copyWith(fontWeight: FontWeight.w600),
    );
    Widget numberedPage(int number) {
      final selected = number == current;
      return Semantics(
        selected: selected,
        child: OutlinedButton(
          style: selected
              ? style.copyWith(
                  backgroundColor: WidgetStatePropertyAll(tokens.accent),
                  foregroundColor: WidgetStatePropertyAll(
                    ThemeData.estimateBrightnessForColor(tokens.accent) ==
                            Brightness.dark
                        ? Colors.white
                        : Colors.black,
                  ),
                  side: const WidgetStatePropertyAll(BorderSide.none),
                )
              : style,
          onPressed: onPage == null ? null : () => onPage!(number),
          child: Text('${number + 1}'),
        ),
      );
    }

    final numbers = last <= 6
        ? List.generate(last + 1, (number) => number)
        : [
            0,
            for (
              var number = (current - 1).clamp(1, last - 1);
              number <= (current + 1).clamp(1, last - 1);
              number++
            )
              number,
            last,
          ];
    return Padding(
      padding: padding,
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Showing ${current * pageSize + 1} to ${((current + 1) * pageSize).clamp(0, total)} of $total',
                  style: muted,
                ),
                const SizedBox(width: 16),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    Text('Rows per page', style: muted),
                    Semantics(
                      label: 'Rows per page',
                      child: Container(
                        height: 32,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: ShapeDecoration(
                          shape: shape.copyWith(
                            side: BorderSide(color: tokens.cardEdge),
                          ),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<int>(
                            value: pageSize,
                            isDense: true,
                            iconSize: 16,
                            borderRadius: BorderRadius.circular(6),
                            style: muted.copyWith(color: tokens.text),
                            items: [
                              for (final size in sizes)
                                DropdownMenuItem(
                                  value: size,
                                  child: Text('$size'),
                                ),
                            ],
                            onChanged: onSize == null
                                ? null
                                : (size) => onSize!(size!),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: SizedBox(
                        width: 1,
                        height: 20,
                        child: ColoredBox(color: tokens.cardEdge),
                      ),
                    ),
                    OutlinedButton(
                      style: style,
                      onPressed: current == 0 || onPage == null
                          ? null
                          : () => onPage!(current - 1),
                      child: const Text('Previous'),
                    ),
                    for (final (index, number) in numbers.indexed) ...[
                      if (index > 0 && number > numbers[index - 1] + 1)
                        Text('…', style: muted),
                      numberedPage(number),
                    ],
                    OutlinedButton(
                      style: style,
                      onPressed: current == last || onPage == null
                          ? null
                          : () => onPage!(current + 1),
                      child: const Text('Next'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
