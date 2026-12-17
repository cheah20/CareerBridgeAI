import 'dart:async';

import '../admin/account_controls.dart';
import '../admin/brain_access.dart';
import '../../app/theme/status_palette.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/glass_tokens.dart';
import '../../core/layout/breakpoints.dart';
import '../../core/widgets/glass.dart';
import '../../mobile_ui/mobile_bottom_nav.dart';
import '../auth/session.dart';
import '../seeker/today_card.dart';
import 'nav_items.dart';
import 'notification_count.dart';

const _railWide = 232.0;
const _barHeight = 60.0;

/// Layout around every signed-in page: side menu, glass top bar, scrolling content.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 45), (_) {
      ref.invalidate(unreadNotificationCountProvider);
      ref.invalidate(todayProvider);
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  // The menu opens while the mouse is on it, or stays open when pinned.

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final role = session.role;
    if (role == null) {
      return const SizedBox.shrink(); // the router redirects guests away
    }
    final items = navItemsFor(role, superAdmin: session.isSuperAdmin);
    final location = GoRouterState.of(context).uri.path;
    final current = _currentItem(
      items,
      location == '/seeker/scan' ||
              (location == '/seeker/logbook' &&
                  !items.any((item) => item.path == location))
          ? '/seeker/analyse'
          : location,
    );
    final title = switch (location) {
      '/seeker/scan' => 'Scan and snap',
      '/recruiter/jobs/new' => 'Post a job',
      _ when RegExp(r'^/recruiter/jobs/[^/]+/edit$').hasMatch(location) =>
        'Edit job',
      _ when location.startsWith('/recruiter/applicants/') =>
        'Application review',
      _ when location.startsWith('/seeker/jobs/') => 'Job details',
      _ =>
        navItemsByRole[role]!
                .where((item) => item.path == location)
                .firstOrNull
                ?.label ??
            current.label,
    };
    final size = ScreenSize.of(context);

    if (size.isCompact) {
      return Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            const SceneBackground(),
            SafeArea(
              child: Column(
                children: [
                  _TopBar(role: role, title: title, compact: true),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                      child: SelectionArea(child: widget.child),
                    ),
                  ),
                  MobileBottomNav(items: items, current: current),
                ],
              ),
            ),
          ],
        ),
      );
    }

    const inset = _railWide;
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          const SceneBackground(),
          // Content scrolls under the glass top bar.
          AnimatedPadding(
            duration: const Duration(milliseconds: 180),
            padding: EdgeInsets.only(left: inset),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(40, _barHeight + 28, 40, 48),
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  // only the admin dashboard grid gets the wide layout; forms keep short lines
                  constraints: BoxConstraints(
                    maxWidth: location == '/admin' ? 1360 : 1180,
                  ),
                  child: SelectionArea(child: widget.child),
                ),
              ),
            ),
          ),
          AnimatedPositioned(
            duration: const Duration(milliseconds: 180),
            left: inset,
            right: 0,
            top: 0,
            height: _barHeight,
            child: _TopBar(role: role, title: title, compact: false),
          ),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            child: _Rail(items: items, current: current),
          ),
        ],
      ),
    );
  }

  static NavItem _currentItem(List<NavItem> items, String location) {
    // The longest matching path wins, so "/seeker/jobs" beats "/seeker".
    final matches =
        items
            .where(
              (i) => location == i.path || location.startsWith('${i.path}/'),
            )
            .toList()
          ..sort((a, b) => b.path.length.compareTo(a.path.length));
    return matches.isNotEmpty ? matches.first : items.first;
  }
}

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return Container(
      width: 32,
      height: 32,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: t.focusCard,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        'C',
        style: TextStyle(
          color: t.inkText,
          fontWeight: FontWeight.w700,
          fontSize: 16,
        ),
      ),
    );
  }
}

class _Rail extends ConsumerWidget {
  const _Rail({required this.items, required this.current});
  final List<NavItem> items;
  final NavItem current;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = GlassTokens.of(context);
    final unread = ref.watch(unreadNotificationCountProvider).asData?.value;
    return Container(
      width: _railWide,
      decoration: BoxDecoration(
        color: t.shell,
        border: Border(right: BorderSide(color: t.shellEdge)),
      ),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 24),
            child: Row(
              children: [
                const _Logo(),
                const SizedBox(width: 10),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'CareerBridge',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: t.text,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (final (index, item) in items.indexed) ...[
            if (index == 0 || item.group != items[index - 1].group)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 16, 12, 6),
                child: Text(
                  item.group,
                  style: TextStyle(
                    fontSize: 12,
                    color: t.textFaint,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Material(
                color: item == current ? t.selected : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => goNav(context, item.path),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.label,
                            style: TextStyle(
                              fontSize: 15,
                              color: item == current
                                  ? StatusPalette.infoText
                                  : t.textSub,
                              fontWeight: item == current
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                        ),
                        if (item.path == brainPath)
                          Icon(Icons.open_in_new, size: 15, color: t.textFaint),
                        if (item.label == 'Notifications' &&
                            unread != null &&
                            unread > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: t.accent,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              '$unread',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TopBar extends ConsumerWidget {
  const _TopBar({
    required this.role,
    required this.title,
    required this.compact,
  });

  final UserRole role;
  final String title;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = GlassTokens.of(context);
    final style = ref.watch(glassStyleProvider);
    return GlassBar(
      border: Border(bottom: BorderSide(color: t.shellEdge)),
      child: SizedBox(
        height: compact ? 56 : _barHeight,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 40),
          child: Row(
            children: [
              if (compact) ...[const _Logo(), const SizedBox(width: 10)],
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      if (!compact)
                        TextSpan(
                          text: '${role.label} / ',
                          style: TextStyle(color: t.textSub),
                        ),
                      TextSpan(
                        text: title,
                        style: TextStyle(
                          color: t.text,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  style: const TextStyle(fontSize: 15),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              NotificationsBell(
                unread: ref
                    .watch(unreadNotificationCountProvider)
                    .asData
                    ?.value,
                onPressed: () => context.go(
                  role == UserRole.jobSeeker
                      ? '/seeker/notifications'
                      : '/${role.apiValue}/notifications',
                ),
              ),
              IconButton(
                tooltip: style == GlassStyle.night
                    ? 'Switch to light'
                    : 'Switch to dark',
                onPressed: () => ref.read(glassStyleProvider.notifier).toggle(),
                icon: Icon(
                  style == GlassStyle.night
                      ? Icons.light_mode_outlined
                      : Icons.dark_mode_outlined,
                  color: t.textSub,
                ),
              ),
              const SizedBox(width: 4),
              _AccountMenu(role: role, compact: compact),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccountMenu extends ConsumerWidget {
  const _AccountMenu({required this.role, required this.compact});

  final UserRole role;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = GlassTokens.of(context);
    final name = ref.watch(sessionProvider).displayName;
    return Theme(
      data: Theme.of(context).copyWith(
        focusColor: t.focusGlow,
        hoverColor: t.focusGlow,
        iconTheme: IconThemeData(color: t.focusText),
        listTileTheme: ListTileThemeData(iconColor: t.focusText),
      ),
      child: PopupMenuButton<String>(
        tooltip: 'Account',
        position: PopupMenuPosition.under,
        initialValue: ref.watch(sessionProvider).isPreview
            ? role.apiValue
            : null,
        onSelected: (value) {
          if (ref.read(sessionProvider).isPreview && value != 'sign-out') {
            final selected = UserRole.fromApi(value);
            ref.read(sessionProvider.notifier).previewAs(selected);
            context.go(selected.homePath);
          }
          if (value == 'sign-out') {
            context.go('/');
            ref.read(sessionProvider.notifier).signOut();
          }
        },
        itemBuilder: (context) => [
          PopupMenuItem(
            enabled: false,
            child: Text(name, style: TextStyle(color: t.focusTextSub)),
          ),
          if (ref.read(sessionProvider).isPreview)
            for (final option in UserRole.values)
              CheckedPopupMenuItem(
                value: option.apiValue,
                checked: option == role,
                child: Text('Preview ${option.label}'),
              ),
          const PopupMenuItem(value: 'sign-out', child: Text('Sign out')),
        ],
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 15,
              backgroundColor: t.accent,
              child: Text(
                role.label[0],
                style: TextStyle(
                  fontSize: 13,
                  color: t.inkText,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (!compact) ...[
              const SizedBox(width: 8),
              Text(name, style: TextStyle(fontSize: 15, color: t.text)),
            ],
            const SizedBox(width: 2),
            Icon(Icons.expand_more, size: 18, color: t.textSub),
          ],
        ),
      ),
    );
  }
}
