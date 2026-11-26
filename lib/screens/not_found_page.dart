import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../app/nav.dart';
import '../theme/app_theme.dart';

/// A mistyped or outdated address. Plain and calm, with one way out.
class NotFoundPage extends StatelessWidget {
  const NotFoundPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('404', style: AppText.eyebrow.copyWith(letterSpacing: 2.6)),
            const SizedBox(height: 8),
            const Text('Page not found', style: AppText.pageTitle),
            const SizedBox(height: 6),
            const Text("That address isn't part of Piggery Evaluator.",
                style: AppText.pageSubtitle),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () => context.go(kHomePath),
              child: const Text('Go to Overview'),
            ),
          ],
        ),
      ),
    );
  }
}