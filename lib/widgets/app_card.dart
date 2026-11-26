import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// The white, bordered, round-cornered panel every page is built from
/// (RE's dark cards, made light). Optional title + subtitle in the RE
/// style; anything else goes in [child].
///
/// Border instead of a drop shadow on purpose: that's what gives RE its
/// flat, "printed" look, and it stays crisp on cheap office monitors where
/// soft shadows turn into grey smudges.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    this.title,
    this.subtitle,
    this.child,
    this.padding = const EdgeInsets.fromLTRB(26, 22, 26, 24),
  });

  final String? title;
  final String? subtitle;
  final Widget? child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null) Text(title!, style: AppText.cardTitle),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            Text(subtitle!, style: AppText.cardSubtitle),
          ],
          if (child != null) ...[
            if (title != null || subtitle != null) const SizedBox(height: 16),
            child!,
          ],
        ],
      ),
    );
  }
}