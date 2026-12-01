import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../data/data_store.dart';
import '../../data/filters.dart';
import '../../services/session.dart';
import '../../theme/app_theme.dart';
import '../../widgets/role_pill.dart';
import 'sidebar.dart';

/// The page header, RE style: condensed title, the scope line beside it,
/// and the role pill on the right. The signed-in person and Sign out live
/// in the sidebar footer now, as in RE.
class TopBar extends StatelessWidget {
  const TopBar({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final user = Session.instance.user;
    final isAdmin = user?.isAdmin ?? false;

    // Slim (72 px, layout B, 27 Nov): title and scope on ONE line, so
    // tables get the height. The sidebar's logo block is the same height,
    // so the two bottom lines still meet across the screen as in RE.
    return Container(
      height: Sidebar.headerHeight,
      padding: const EdgeInsets.symmetric(horizontal: 28),
      decoration: const BoxDecoration(
        color: AppColors.page,
        border: Border(bottom: BorderSide(color: AppColors.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(title, style: AppText.pageTitle.copyWith(fontSize: 26)),
          const SizedBox(width: 16),
          Expanded(
            // Rebuilds on its own when a filter changes, so the line beside
            // every page title always says what's being shown.
            child: ListenableBuilder(
              listenable: Listenable.merge([Filters.instance, DataStore.instance]),
              builder: (context, _) => Padding(
                // Nudged down to sit on the title's baseline.
                padding: const EdgeInsets.only(top: 4),
                child: Text(_scopeLine(isAdmin),
                    overflow: TextOverflow.ellipsis, style: AppText.pageSubtitle),
              ),
            ),
          ),
          if (user != null) ...[
            const SizedBox(width: 16),
            RolePill(label: user.roleLabel),
          ],
        ],
      ),
    );
  }
}

/// "Pig procurement · department-wide · James Kamau · Kiambu · Ruiru".
///
/// Says out loud whose data the page shows, so an EO never mistakes their
/// own numbers for the department's (or the other way round in a
/// meeting), then whatever filters are set. Step 3b adds the dates.
String _scopeLine(bool isAdmin) {
  final f = Filters.instance;
  return [
    'Pig procurement',
    isAdmin ? 'department-wide' : 'your farmers only',
    if (f.eoUid != null) DataStore.instance.eoName(f.eoUid!) ?? 'one EO',
    if (f.county != null) f.county!.isEmpty ? 'no location' : f.county!,
    if (f.subcounty != null) f.subcounty!,
  ].join(' · ');
}

/// The top bar for one record's page (a visit, 1 Dec, Ryan's pick 3 of 5):
/// back arrow, what the page is about, a grey line of context, and the
/// page's own actions on the right. It replaces both the section title
/// ("Visits") and the page's own back link and title, so the page says
/// what it is once instead of three times.
///
/// The page draws this itself (it knows the farmer's name and the date);
/// [AppShell.drawsOwnTopBar] tells the shell to leave its bar out.
class DetailTopBar extends StatelessWidget {
  const DetailTopBar({
    super.key,
    required this.title,
    required this.fallback,
    this.backTooltip = 'Back',
    this.subtitle,
    this.badges = const [],
    this.actions = const [],
  });

  final String title;

  /// Where the back arrow goes when there's no page to go back to (the
  /// page was opened from a link or a new tab).
  final String fallback;
  final String backTooltip;
  final String? subtitle;

  /// Small pills after the subtitle ("Legacy", "Draft").
  final List<Widget> badges;

  /// Buttons on the right (Download PDF).
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: Sidebar.headerHeight, // meets the sidebar's logo block, as TopBar does
      padding: const EdgeInsets.only(left: 18, right: 28),
      decoration: const BoxDecoration(
        color: AppColors.page,
        border: Border(bottom: BorderSide(color: AppColors.line)),
      ),
      child: Row(
        children: [
          Tooltip(
            message: backTooltip,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                shape: const CircleBorder(),
                side: const BorderSide(color: AppColors.inputBorder),
                backgroundColor: AppColors.white,
                foregroundColor: AppColors.inkSoft,
                padding: EdgeInsets.zero,
                minimumSize: const Size(38, 38),
                fixedSize: const Size(38, 38),
              ),
              onPressed: () => context.canPop() ? context.pop() : context.go(fallback),
              child: const Icon(Icons.arrow_back, size: 18),
            ),
          ),
          const SizedBox(width: 14),
          // A long farmer name gets more of the room than the grey line,
          // and both cut off with "…" before they push the buttons away.
          Flexible(
            flex: 3,
            child: Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.pageTitle.copyWith(fontSize: 24)),
          ),
          if (subtitle != null) ...[
            const SizedBox(width: 14),
            Flexible(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.only(top: 4), // on the title's baseline
                child: Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.pageSubtitle),
              ),
            ),
          ],
          for (final b in badges) ...[const SizedBox(width: 10), b],
          const Spacer(),
          for (final a in actions) ...[const SizedBox(width: 12), a],
        ],
      ),
    );
  }
}