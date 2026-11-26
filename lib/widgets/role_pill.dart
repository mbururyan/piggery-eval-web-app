import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// "ADMIN" / "EO" in the page header: an outlined mono pill, like RE's
/// amber ADMIN pill, in brand red. Red is fine here: it's identity, not a
/// status.
class RolePill extends StatelessWidget {
  const RolePill({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.redBorder),
      ),
      child: Text(
        label.toUpperCase(),
        style: AppText.eyebrow.copyWith(color: AppColors.red),
      ),
    );
  }
}