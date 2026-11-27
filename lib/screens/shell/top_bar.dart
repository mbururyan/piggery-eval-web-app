import 'package:flutter/material.dart';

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