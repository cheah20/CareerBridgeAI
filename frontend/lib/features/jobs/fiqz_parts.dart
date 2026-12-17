import 'package:flutter/material.dart';

import '../../app/theme/fiqz_palette.dart';
import '../../app/theme/glass_tokens.dart';
import '../../core/layout/breakpoints.dart';
import 'job_widgets.dart';

typedef Fiqz = FiqzPalette;

// no colour means it takes the text colour around it
TextStyle fiqzText(
  double size, {
  Color? color,
  FontWeight weight = FontWeight.w400,
  double height = 1.6,
}) => Fiqz.textStyle.copyWith(
  fontSize: size,
  color: color,
  fontWeight: weight,
  height: height,
);

BoxDecoration fiqzBox(
  GlassTokens t, {
  Color? color,
  Color? border,
  double radius = Fiqz.controlRadius,
}) => BoxDecoration(
  color: color ?? t.card,
  border: Border.all(color: border ?? t.cardEdge),
  borderRadius: BorderRadius.circular(radius),
);

// her page type; the app shell gives the sidebar and scrolling
class FiqzFrame extends StatelessWidget {
  const FiqzFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DefaultTextStyle(
    style: Fiqz.textStyle.copyWith(color: GlassTokens.of(context).text),
    child: child,
  );
}

class FiqzCard extends StatelessWidget {
  const FiqzCard({super.key, required this.child, this.color});
  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) => Container(
    // nested cards eat the width on a phone
    padding: EdgeInsets.all(
      ScreenSize.of(context).isCompact ? 12 : Fiqz.cardPadding,
    ),
    decoration:
        fiqzBox(
          GlassTokens.of(context),
          color: color,
          radius: Fiqz.cardRadius,
        ).copyWith(
          boxShadow: const [
            BoxShadow(color: Fiqz.shadow, offset: Offset(0, 1), blurRadius: 2),
          ],
        ),
    child: child,
  );
}

class FiqzButton extends StatelessWidget {
  const FiqzButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.primary = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
    this.size = 13.3,
  });
  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final EdgeInsets padding;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        backgroundColor: primary ? t.ink : t.card,
        foregroundColor: primary ? t.inkText : t.text,
        disabledBackgroundColor: t.row,
        side: BorderSide(color: primary ? t.ink : t.cardEdge),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Fiqz.controlRadius),
        ),
        minimumSize: Size.zero,
        padding: padding,
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        // her btn font rule is invalid css, so browsers draw it plain
        textStyle: fiqzText(size, height: 1.15),
      ),
      child: Text(label),
    );
  }
}

InputDecoration fiqzInput(GlassTokens t, {String? hint}) => InputDecoration(
  hintText: hint,
  isDense: true,
  filled: true,
  fillColor: t.card,
  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(Fiqz.controlRadius),
    borderSide: BorderSide(color: t.cardEdge),
  ),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(Fiqz.controlRadius),
    borderSide: BorderSide(color: t.link, width: 2),
  ),
);

class FiqzSelect extends StatelessWidget {
  const FiqzSelect({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });
  final String label;
  final String? value;
  final Map<String, String> options;
  final ValueChanged<String?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: fiqzText(14, weight: FontWeight.w600)),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          key: ValueKey(value),
          initialValue: value ?? '',
          isExpanded: true,
          // her select is 44 px tall
          decoration: fiqzInput(t).copyWith(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 13,
            ),
          ),
          // the menu floats over the page, so it needs a solid fill
          dropdownColor: Color.alphaBlend(t.card, t.sceneBase),
          style: Fiqz.textStyle.copyWith(color: t.text),
          items: [
            for (final option in options.entries)
              DropdownMenuItem(
                value: option.key,
                child: Text(option.value, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class FiqzPill extends StatelessWidget {
  const FiqzPill(
    this.label, {
    super.key,
    this.color,
    this.fill,
    this.border,
    this.size = Fiqz.small,
    this.weight = FontWeight.w600,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
  });
  final String label;
  final Color? color;
  final Color? fill;
  final Color? border;
  final double size;
  final FontWeight weight;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    widthFactor: 1,
    heightFactor: 1,
    child: Container(
      padding: padding,
      decoration: BoxDecoration(
        color: fill ?? GlassTokens.of(context).row,
        border: border == null ? null : Border.all(color: border!),
        borderRadius: BorderRadius.circular(Fiqz.pillRadius),
      ),
      child: Text(
        label,
        style: fiqzText(size, color: color, weight: weight),
      ),
    ),
  );
}

class JobFit {
  JobFit(Map job)
    : matched = (job['matched_skills'] as List? ?? []).cast<String>(),
      missing = (job['missing_skills'] as List? ?? []).cast<String>(),
      coverage = (job['coverage'] as num? ?? 0) * 100;

  final List<String> matched;
  final List<String> missing;
  final num coverage;

  String get count =>
      '${matched.length} of ${matched.length + missing.length} skills covered';
  String get percentage =>
      '${coverage.toStringAsFixed(coverage % 1 == 0 ? 0 : 1)}%';
  bool get strong => coverage >= 80;

  // plain text on a card; the badge keeps its own fixed pair
  Color tone(GlassTokens t) => strong ? t.success : t.warning;

  FiqzPill badge({double size = Fiqz.small}) => FiqzPill(
    strong
        ? 'Strong Fit'
        : coverage >= 50
        ? 'Partial Fit'
        : 'Low Fit',
    size: size,
    color: strong ? Fiqz.green : Fiqz.amber,
    fill: strong ? Fiqz.greenBadge : Fiqz.amberBadge,
  );
}

String jobValue(dynamic value) =>
    const {
      'full_time': 'Full-time',
      'part_time': 'Part-time',
      'on_site': 'On-site',
      'entry': 'Fresh Graduate',
      'mid': 'Mid-Level',
    }[value] ??
    fieldLabel(value);

String jobSalary(Map job) {
  final from = job['salary_min'];
  final to = job['salary_max'];
  if (from == null && to == null) return 'Salary not stated';
  final currency = job['currency'] ?? 'MYR';
  final prefix = currency == 'MYR' ? 'RM' : currency;
  String amount(dynamic value) {
    final parts = '$value'.split('.');
    final whole = parts.first.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    final fraction = parts.length > 1
        ? parts[1].replaceFirst(RegExp(r'0+$'), '')
        : '';
    return '$prefix $whole${fraction.isEmpty ? '' : '.$fraction'}';
  }

  if (from == to) return amount(from);
  if (from == null) return 'Up to ${amount(to)}';
  if (to == null) return 'From ${amount(from)}';
  return '${amount(from)} – ${amount(to)}';
}

// a line icon reads the same on every system, unlike an emoji
class JobFact extends StatelessWidget {
  const JobFact(this.icon, this.text, {super.key, this.bold = false});
  final IconData icon;
  final String text;
  final bool bold;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 15, color: GlassTokens.of(context).textSub),
      const SizedBox(width: 5),
      Text(
        text,
        style: fiqzText(
          13,
          color: GlassTokens.of(context).textSub,
          weight: bold ? FontWeight.w700 : FontWeight.w400,
        ),
      ),
    ],
  );
}
