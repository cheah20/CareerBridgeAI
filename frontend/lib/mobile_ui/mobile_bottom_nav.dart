import 'package:flutter/material.dart';

import '../app/theme/glass_tokens.dart';
import '../features/shell/nav_items.dart';

/// Bottom navigation for narrow screens (phones).
/// Parked: mobile layouts are scheduled after the web demo (see README.md in this folder).
class MobileBottomNav extends StatelessWidget {
  const MobileBottomNav({super.key, required this.items, required this.current});

  final List<NavItem> items;
  final NavItem current;

  static const _visible = 4;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final shown = items.take(_visible).toList();
    final moreSelected = !shown.contains(current);
    return Container(
      key: const Key('bottom-nav'),
      // the shell wraps us in SafeArea, so the home indicator inset is already there
      margin: const EdgeInsets.fromLTRB(14, 8, 14, 14),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: t.cardEdge),
        boxShadow: [BoxShadow(color: t.shadow, blurRadius: 18, offset: const Offset(0, 6))],
      ),
      child: Row(
        children: [
          for (final item in shown)
            Expanded(
              child: _BottomTab(
                icon: item.icon,
                label: _short(item, shown),
                selected: item == current,
                onTap: () => goNav(context, item.path),
              ),
            ),
          if (items.length > _visible)
            Expanded(
              child: _BottomTab(
                icon: Icons.more_horiz,
                label: 'More',
                selected: moreSelected,
                onTap: () => _showMore(context, items.skip(_visible).toList()),
              ),
            ),
        ],
      ),
    );
  }

  void _showMore(BuildContext context, List<NavItem> rest) {
    final t = GlassTokens.of(context);
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final item in rest)
              ListTile(
                leading: Icon(item.icon, color: t.focusTextSub),
                title: Text(item.label, style: TextStyle(color: t.focusText)),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  goNav(context, item.path);
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

// first word, unless two tabs share it ("Resume profile", "Resume analysis")
String _short(NavItem item, List<NavItem> shown) {
  final words = item.label.split(' ');
  final shared = shown.where((o) => o.label.split(' ').first == words.first).length > 1;
  if (!shared || words.length == 1) return words.first;
  return words.last[0].toUpperCase() + words.last.substring(1);
}

class _BottomTab extends StatelessWidget {
  const _BottomTab({required this.icon, required this.label, required this.selected, required this.onTap});

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            color: selected ? t.selected : Colors.transparent,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20, color: selected ? t.text : t.textSub),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10.5, color: selected ? t.text : t.textSub, fontWeight: selected ? FontWeight.w600 : FontWeight.w500),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
