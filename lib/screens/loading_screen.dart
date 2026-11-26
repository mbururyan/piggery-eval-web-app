import 'package:flutter/material.dart';

import '../constants/app_info.dart';
import '../theme/app_theme.dart';
import '../widgets/brand.dart';

/// Shown while Firebase restores a remembered login (usually under a
/// second).
///
/// Drawn to match the HTML boot loader in web/index.html exactly (same
/// lockup width, fonts, sizes, gaps and bar). The boot loader disappears on
/// Flutter's first frame, and this IS that first frame, so the hand-over
/// is invisible. If you change one, change the other.
class LoadingScreen extends StatelessWidget {
  const LoadingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.white,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const BrandLockup(width: 260),
            const SizedBox(height: 22),
            Text(AppInfo.tagline, style: AppText.eyebrow.copyWith(letterSpacing: 2)),
            const SizedBox(height: 6),
            Text(
              AppInfo.name.toUpperCase(),
              style: AppText.pageTitle.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 26),
            SizedBox(
              width: 180,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: const LinearProgressIndicator(
                  minHeight: 4,
                  backgroundColor: AppColors.line,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}