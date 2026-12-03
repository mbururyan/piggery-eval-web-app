import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../app/nav.dart';
import '../../constants/app_info.dart';
import '../../data/duplicate_visits.dart';
import '../../services/session.dart';
import '../../theme/app_theme.dart';
import '../../widgets/brand.dart';

/// Left-hand navigation, in RE's layout: logo + app name at the top, the
/// pages, then the signed-in person and Sign out pinned at the bottom.
class Sidebar extends StatelessWidget {
  const Sidebar({super.key, required this.location, required this.expanded});

  final String location;

  /// true = labels (264 wide); false = icons only (76 wide).
  final bool expanded;

  /// Same height as the page header, so the two line up across the screen.
  static const headerHeight = 72.0;

  @override
  Widget build(BuildContext context) {
    final session = Session.instance;
    final current = navItemFor(location);
    final visible =
        navItems.where((i) => session.isAdmin || !i.adminOnly).toList();

    final children = <Widget>[];
    for (final group in NavGroup.values) {
      final items = visible.where((i) => i.group == group).toList();
      if (items.isEmpty) continue; // EOs: no Admin heading at all

      // The main pages (Analytics) sit at the top with NO heading, as RE's
      // Overview/Visits/Farms do; only the later groups get one.
      if (group != NavGroup.values.first) {
        children.add(expanded
            ? Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                child: Text(group.label,
                    style: AppText.eyebrow.copyWith(color: AppColors.faint)),
              )
            // Collapsed: a thin line stands in for the heading.
            : const Padding(
                padding: EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                child: Divider(),
              ));
      }

      for (final item in items) {
        children.add(_NavTile(
          item: item,
          selected: item == current,
          expanded: expanded,
        ));
      }
    }

    return Container(
      width: expanded ? 264 : 76,
      decoration: const BoxDecoration(
        color: AppColors.white,
        border: Border(right: BorderSide(color: AppColors.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: headerHeight,
            child: expanded ? const _BrandHeader() : const Center(child: FclLogo(width: 44)),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(top: 4, bottom: 12),
              children: children,
            ),
          ),
          const Divider(),
          if (session.user != null)
            _UserFooter(user: session.user!, expanded: expanded),
        ],
      ),
    );
  }
}

class _BrandHeader extends StatelessWidget {
  const _BrandHeader();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          const FclLogo(width: 58),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  AppInfo.name,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: kCondensed,
                    fontSize: 20,
                    height: 1.1,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(AppInfo.unit,
                    style: AppText.eyebrow
                        .copyWith(fontSize: 11.5, letterSpacing: 1.6)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({
    required this.item,
    required this.selected,
    required this.expanded,
  });

  final NavItem item;
  final bool selected;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    // Filled red with white text for "you are here", as RE fills its active
    // item green. Brand red is allowed here: it's location, not status.
    final fg = selected ? AppColors.white : AppColors.inkSoft;
    final iconColor = selected ? AppColors.white : AppColors.muted;

    final tile = Padding(
      padding: EdgeInsets.symmetric(horizontal: expanded ? 10 : 14, vertical: 2),
      child: Material(
        color: selected ? AppColors.red : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          // The hover colour is painted ON TOP of the tile's fill. Off-white
          // is right on a plain tile, but on the active (red) tile it covered
          // the red and left white text on off-white. A see-through darker red
          // keeps the tile red and still shows the hover.
          hoverColor: selected
              ? AppColors.redDark.withValues(alpha: 0.35)
              : AppColors.page,
          // go(), not push(): each sidebar click REPLACES the page, like
          // clicking a link on a website, so Back goes to the previous page
          // rather than stacking dozens of pages up.
          onTap: () => context.go(item.path),
          child: SizedBox(
            height: 46,
            child: Row(
              mainAxisAlignment:
                  expanded ? MainAxisAlignment.start : MainAxisAlignment.center,
              children: [
                if (expanded) const SizedBox(width: 12),
                SvgPicture.asset(
                  item.svg,
                  width: 22,
                  height: 22,
                  // Drawn black; recoloured here (white on the red active
                  // tile, grey otherwise).
                  colorFilter: ColorFilter.mode(iconColor, BlendMode.srcIn),
                ),
                if (expanded) ...[
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      item.label,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15.5, color: fg),
                    ),
                  ),
                  if (item.path == '/data-quality') _DupBadge(selected: selected),
                  const SizedBox(width: 10),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    // Collapsed tiles have no text, so the name moves into a hover tooltip.
    return expanded
        ? tile
        : Tooltip(message: item.label, preferBelow: false, child: tile);
  }
}

/// Open duplicate-visit groups on the Data quality item (3 Dec): admins
/// are told, rather than having to go looking. Amber, like everything the
/// office has to act on. Hidden at 0.
class _DupBadge extends StatelessWidget {
  const _DupBadge({required this.selected});
  final bool selected;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: DuplicateWatch.instance,
        builder: (context, _) {
          final n = DuplicateWatch.instance.openCount;
          if (n == 0) return const SizedBox.shrink();
          return Tooltip(
            message: '$n ${n == 1 ? 'farm' : 'farms'} with duplicate visits',
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
              decoration: BoxDecoration(
                color: selected ? AppColors.white : AppColors.amberTint,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: AppColors.amberBorder),
              ),
              child: Text('$n',
                  style: const TextStyle(
                      fontFamily: kMono, fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.amberText)),
            ),
          );
        },
      );
}

/// Who's signed in, with Sign out, pinned to the bottom like RE's footer.
class _UserFooter extends StatelessWidget {
  const _UserFooter({required this.user, required this.expanded});

  final WebUser user;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final name = user.fullName.isEmpty ? user.username : user.fullName;

    // No navigation: signing out flips the session, and the router sends
    // us to /login by itself.
    final signOut = IconButton(
      tooltip: 'Sign out',
      icon: SvgPicture.asset(
        'assets/icons/sign-out.svg',
        width: 20,
        height: 20,
        colorFilter: const ColorFilter.mode(AppColors.muted, BlendMode.srcIn),
      ),
      onPressed: () => Session.instance.signOut(),
    );

    final avatar = Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.page,
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.line),
      ),
      child: Text(user.initials,
          style: const TextStyle(
              fontFamily: kMono, fontSize: 13, color: AppColors.ink)),
    );

    if (!expanded) {
      // Icon rail: avatar (hover for who) above a separate Sign out button.
      // Clicking the avatar itself does nothing, so nobody signs out by
      // accident while reaching for their name.
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          children: [
            Tooltip(message: '$name · ${user.roleLabel}', child: avatar),
            const SizedBox(height: 6),
            signOut,
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      child: Row(
        children: [
          avatar,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15.5, color: AppColors.ink)),
                const SizedBox(height: 2),
                Text(user.roleLabel.toUpperCase(),
                    style: AppText.eyebrow.copyWith(
                        fontSize: 11.5, letterSpacing: 1.6, color: AppColors.red)),
              ],
            ),
          ),
          signOut,
        ],
      ),
    );
  }
}