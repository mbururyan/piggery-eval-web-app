import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// The colour families a chip (and later a number card) can take.
/// There is deliberately no "red": red is brand, never status.
///
/// Named ChipTone, not Tone: piggery_core already has a Tone (good / warn /
/// bad, an ANSWER's colour), and pages import both.
enum ChipTone { neutral, green, amber, alert }

/// Tint, border and text colour for each [ChipTone]. Shared so the number
/// cards in step 4 use exactly the same three colours per tone.
class ToneColors {
  const ToneColors(this.fill, this.border, this.text);

  final Color fill;
  final Color border;
  final Color text;

  static ToneColors of(ChipTone tone) => switch (tone) {
        ChipTone.neutral =>
          const ToneColors(AppColors.page, AppColors.line, AppColors.muted),
        ChipTone.green => const ToneColors(
            AppColors.greenTint, AppColors.greenBorder, AppColors.green),
        ChipTone.amber => const ToneColors(
            AppColors.amberTint, AppColors.amberBorder, AppColors.amberText),
        ChipTone.alert => const ToneColors(
            AppColors.alertTint, AppColors.alertBorder, AppColors.alert),
      };
}

/// A small mono pill: "ARRIVES IN STEP 4", later "PENDING PF", "LEGACY",
/// "NEEDS UPDATE" and so on.
class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.label, this.tone = ChipTone.neutral});

  final String label;
  final ChipTone tone;

  @override
  Widget build(BuildContext context) {
    final c = ToneColors.of(tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: c.fill,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.border),
      ),
      child: Text(
        label.toUpperCase(),
        style: AppText.eyebrow.copyWith(fontSize: 11.5, color: c.text),
      ),
    );
  }
}