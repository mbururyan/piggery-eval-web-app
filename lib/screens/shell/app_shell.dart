import 'package:flutter/material.dart';

import '../../app/nav.dart';
import 'sidebar.dart';
import 'top_bar.dart';

/// The frame around every signed-in page: sidebar on the left, page header
/// above, the page itself ([child]) in the rest. Same arrangement as RE.
///
/// The router keeps ONE AppShell alive while you move between pages and
/// only swaps [child], so the sidebar doesn't flicker or lose its scroll
/// position on every click.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.location, required this.child});

  /// The current page address, e.g. "/projections".
  final String location;
  final Widget child;

  /// At or above this width the sidebar shows labels; below it, icons only.
  /// 1100 keeps the full sidebar on a normal office laptop (1366 wide) and
  /// still leaves the page room on a smaller window.
  static const _wideBreakpoint = 1100.0;

  /// Pages that draw their own [DetailTopBar]: a visit, opened from
  /// Visits (/visits/v1) or from a farmer (/farmers/f1/visits/v1), and
  /// its edit page (…/edit), and Data quality's four screens.
  static final _ownTopBar =
      RegExp(r'^/((visits/[^/]+|farmers/[^/]+/visits/[^/]+)(/edit)?|data-quality/[^/]+)/?$');
  static bool drawsOwnTopBar(String location) => _ownTopBar.hasMatch(Uri.parse(location).path);

  @override
  Widget build(BuildContext context) {
    final item = navItemFor(location);

    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= _wideBreakpoint;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Sidebar(location: location, expanded: wide),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!drawsOwnTopBar(location)) TopBar(title: item?.label ?? ''),
                    Expanded(child: child),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}