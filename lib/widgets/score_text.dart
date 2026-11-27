import 'package:flutter/material.dart';

import '../core/constants/visit_template.dart';
import '../theme/app_theme.dart';

/// "71%" coloured by its rating band (the phone's rule: 85+ Excellent,
/// 70–84 Good, 50–69 Fair, under 50 Poor). Green for Good and Excellent,
/// amber for Fair, orange for Poor: never red, which is brand only.
/// A dash when there's no score (legacy visits, or nothing scored).
class ScoreText extends StatelessWidget {
  const ScoreText(this.pct, {super.key});

  final int? pct;

  static Color colorFor(int? pct) => switch (Rating.of(pct)?.tone) {
        Tone.good => AppColors.green,
        Tone.warn => AppColors.amberText,
        Tone.bad => AppColors.alert,
        null => AppColors.faint,
      };

  @override
  Widget build(BuildContext context) {
    return Text(
      pct == null ? '—' : '$pct%',
      style: TextStyle(fontFamily: kMono, color: colorFor(pct)),
    );
  }
}

/// An answer tone's (text, tint) colours, like the phone's toneColors:
/// green for good, amber for warn, orange for bad.
(Color, Color) toneColors(Tone t) => switch (t) {
      Tone.good => (AppColors.green, AppColors.greenTint),
      Tone.warn => (AppColors.amberText, AppColors.amberTint),
      Tone.bad => (AppColors.alert, AppColors.alertTint),
    };