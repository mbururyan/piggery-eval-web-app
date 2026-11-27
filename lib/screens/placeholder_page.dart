import 'package:flutter/material.dart';

import '../app/nav.dart';
import '../services/session.dart';
import '../theme/app_theme.dart';
import '../widgets/app_card.dart';
import '../widgets/status_chip.dart';

/// Stand-in for a page that hasn't been built yet. Lets you click through
/// the whole sidebar now and check routing, the admin/EO split and the
/// layout before any real data arrives. Each one is replaced in its step.
class PlaceholderPage extends StatelessWidget {
  const PlaceholderPage({super.key, required this.item});

  final NavItem item;

  /// Page padding used by every real page too (RE's generous margins).
  static const pagePadding = EdgeInsets.fromLTRB(36, 28, 36, 36);

  @override
  Widget build(BuildContext context) {
    final isAdmin = Session.instance.isAdmin;

    return SingleChildScrollView(
      padding: pagePadding,
      // Top-left, not centred: real pages fill from the top-left, so the
      // placeholder sits where the first card will be.
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: AppCard(
            title: 'Coming soon',
            subtitle: item.blurb,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StatusChip(label: 'Arrives in step ${item.step}', tone: ChipTone.amber),
                if (!isAdmin) ...[
                  const SizedBox(height: 14),
                  const Text(
                    "You'll see your own farmers and visits here.",
                    style: AppText.cardSubtitle,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}