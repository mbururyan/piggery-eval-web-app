import 'package:flutter/material.dart';

import '../../services/session.dart';
import '../../theme/app_theme.dart';
import '../../widgets/role_pill.dart';
import 'sidebar.dart';

/// The page header, RE style: big condensed title, a scope line under it,
/// and the role pill on the right. The signed-in person and Sign out live
/// in the sidebar footer now, as in RE.
class TopBar extends StatelessWidget {
  const TopBar({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final user = Session.instance.user;
    final isAdmin = user?.isAdmin ?? false;

    // Says out loud whose data the page shows, so an EO never mistakes
    // their own numbers for the department's (or the other way round in a
    // meeting). Step 3 appends the active filter: "· last 30 days".
    final scope = isAdmin
        ? 'Pig procurement · department-wide'
        : 'Pig procurement · your farmers only';

    return Container(
      height: Sidebar.headerHeight,
      padding: const EdgeInsets.symmetric(horizontal: 36),
      decoration: const BoxDecoration(
        color: AppColors.page,
        border: Border(bottom: BorderSide(color: AppColors.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    overflow: TextOverflow.ellipsis, style: AppText.pageTitle),
                const SizedBox(height: 4),
                Text(scope,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.pageSubtitle),
              ],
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