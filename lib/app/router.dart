import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../screens/data_quality/data_quality_page.dart';
import '../screens/data_quality/duplicates_page.dart';
import '../screens/data_quality/missing_details_page.dart';
import '../screens/data_quality/never_visited_page.dart';
import '../screens/data_quality/pf_review_page.dart';
import '../screens/eo_performance/eo_performance_page.dart';
import '../screens/farmers/farmer_detail_page.dart';
import '../screens/farmers/farmers_page.dart';
import '../screens/herd_map/herd_map_page.dart';
import '../screens/loading_screen.dart';
import '../screens/login_screen.dart';
import '../screens/not_found_page.dart';
import '../screens/overview/overview_page.dart';
import '../screens/placeholder_page.dart';
import '../screens/practices/practices_page.dart';
import '../screens/production/production_page.dart';
import '../screens/projections/projections_eo_page.dart';
import '../screens/projections/projections_location_page.dart';
import '../screens/projections/projections_month_page.dart';
import '../screens/projections/projections_page.dart';
import '../screens/settings/settings_page.dart';
import '../screens/shell/app_shell.dart';
import '../screens/users/users_page.dart';
import '../screens/visits/visit_detail_page.dart';
import '../screens/visits/visit_edit_page.dart';
import '../screens/visits/visits_page.dart';
import '../services/session.dart';
import 'nav.dart';

/// Builds the app's router. Created once (in main.dart): a new GoRouter on
/// every rebuild would throw away the browser history.
GoRouter buildRouter(Session session) {
  return GoRouter(
    initialLocation: kHomePath,
    // Re-run redirect() whenever the session changes, so signing in, out,
    // or being refused moves the page with no screen doing it by hand.
    refreshListenable: session,
    redirect: (context, state) => _redirect(session, state),
    errorBuilder: (context, state) => const NotFoundPage(),
    routes: [
      GoRoute(path: '/', redirect: (_, _) => kHomePath),
      GoRoute(
        path: '/loading',
        pageBuilder: (_, state) =>
            NoTransitionPage(key: state.pageKey, child: const LoadingScreen()),
      ),
      GoRoute(
        path: '/login',
        pageBuilder: (_, state) =>
            NoTransitionPage(key: state.pageKey, child: const LoginScreen()),
      ),
      // Every signed-in page sits inside the shell (sidebar + top bar).
      // Only the middle part (`child`) changes when you click around.
      ShellRoute(
        // uri.path, not matchedLocation: inside a ShellRoute builder the
        // matched part can be the shell's own (empty) path, and the
        // sidebar needs the real page address to highlight the right item.
        builder: (context, state, child) =>
            AppShell(location: state.uri.path, child: child),
        routes: [
          for (final item in navItems)
            GoRoute(
              path: item.path,
              // No slide animation between pages: a dashboard that slides
              // feels slow, and a website doesn't do it. pageKey gives each
              // address its own page, so Flutter never mistakes one page
              // for another and hands it the wrong state.
              pageBuilder: (_, state) => NoTransitionPage(
                  key: state.pageKey, child: _pageFor(item)),
              // Detail pages are CHILDREN of their list (/farmers/<id>), so
              // the list stays underneath in the page stack: Back returns
              // to it with its search, scroll and sort exactly as left.
              routes: _detailRoutes(item.path),
            ),
        ],
      ),
    ],
  );
}

/// The pages that open from a list row.
///  /farmers/<id>                  a farmer
///  /farmers/<id>/visits/<vid>     a visit opened from that farmer's
///                                 history (Back returns to the farmer)
///  /visits/<vid>                  a visit opened from the Visits list
List<RouteBase> _detailRoutes(String listPath) => switch (listPath) {
      '/farmers' => [
          GoRoute(
            path: ':id',
            pageBuilder: (_, state) => NoTransitionPage(
              key: state.pageKey,
              child: FarmerDetailPage(farmerId: state.pathParameters['id']!),
            ),
            routes: [
              GoRoute(
                path: 'visits/:vid',
                pageBuilder: (_, state) => NoTransitionPage(
                  key: state.pageKey,
                  child: VisitDetailPage(
                    visitId: state.pathParameters['vid']!,
                    fromFarmerId: state.pathParameters['id'],
                  ),
                ),
                routes: [
                  // Admins only: _redirect sends an EO to the visit instead.
                  GoRoute(
                    path: 'edit',
                    pageBuilder: (_, state) => NoTransitionPage(
                      key: state.pageKey,
                      child: VisitEditPage(
                        visitId: state.pathParameters['vid']!,
                        fromFarmerId: state.pathParameters['id'],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      '/visits' => [
          GoRoute(
            path: ':vid',
            pageBuilder: (_, state) => NoTransitionPage(
              key: state.pageKey,
              child: VisitDetailPage(visitId: state.pathParameters['vid']!),
            ),
            routes: [
              GoRoute(
                path: 'edit',
                pageBuilder: (_, state) => NoTransitionPage(
                  key: state.pageKey,
                  child: VisitEditPage(visitId: state.pathParameters['vid']!),
                ),
              ),
            ],
          ),
        ],
      // Data quality's four screens (3 Dec), each opened from a hub card.
      '/data-quality' => [
          for (final (path, page) in [
            ('duplicates', const DuplicateVisitsPage()),
            ('pf', const PfReviewPage()),
            ('missing', const MissingDetailsPage()),
            ('never', const NeverVisitedPage()),
          ])
            GoRoute(
              path: path,
              pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: page),
            ),
        ],
      // Projections' three screens (4 Dec), each opened from a hub card.
      // ?m= picks the month on By month (a bar clicked on the hub).
      '/projections' => [
          GoRoute(
            path: 'month',
            pageBuilder: (_, state) => NoTransitionPage(
              key: state.pageKey,
              child: ProjectionsMonthPage(
                initialMonth: int.tryParse(state.uri.queryParameters['m'] ?? '') ?? 0,
              ),
            ),
          ),
          GoRoute(
            path: 'eo',
            pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: const ProjectionsEoPage()),
          ),
          GoRoute(
            path: 'location',
            pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: const ProjectionsLocationPage()),
          ),
        ],
      _ => const [],
    };

/// The real page for a sidebar item, or its "Coming soon" placeholder.
/// One line per page as each step lands.
Widget _pageFor(NavItem item) => switch (item.path) {
      '/overview' => const OverviewPage(),
      '/farmers' => const FarmersPage(),
      '/visits' => const VisitsPage(),
      '/practices' => const PracticesPage(),
      '/herd-map' => const HerdMapPage(),
      '/eo-performance' => const EoPerformancePage(),
      '/settings' => const SettingsPage(),
      '/users' => const UsersPage(),
      '/data-quality' => const DataQualityPage(),
      '/production' => const ProductionPage(),
      '/projections' => const ProjectionsPage(),
      _ => PlaceholderPage(item: item),
    };

/// The whole access policy, in one place. Returns where to go instead, or
/// null to let the page open.
String? _redirect(Session session, GoRouterState state) {
  final loc = state.matchedLocation;
  final from = state.uri.queryParameters['from'];

  switch (session.status) {
    case SessionStatus.starting:
      // Firebase is still restoring a remembered login. Hold on /loading,
      // but remember where they were heading (a bookmark, a pasted link).
      if (loc == '/loading') return null;
      return _withFrom('/loading', state.uri.toString());

    case SessionStatus.signedOut:
      if (loc == '/login') return null;
      // Coming from /loading, the real destination is in its ?from=.
      return _withFrom('/login', loc == '/loading' ? from : state.uri.toString());

    case SessionStatus.ready:
      if (loc == '/login' || loc == '/loading') {
        return _safeTarget(from, session.isAdmin) ?? kHomePath;
      }
      // An EO who types /users gets Overview, not an error page: the
      // sidebar never showed them the link, so it's probably an old bookmark.
      if (isAdminOnlyPath(loc) && !session.isAdmin) return kHomePath;
      // Editing a visit is admins only (3 Dec): an EO sent there sees the
      // visit itself instead.
      if (loc.endsWith('/edit') && !session.isAdmin) return loc.substring(0, loc.length - '/edit'.length);
      return null;
  }
}

String _withFrom(String path, String? target) {
  if (target == null ||
      target == '/' ||
      target == kHomePath ||
      target.startsWith('/login') ||
      target.startsWith('/loading')) {
    return path;
  }
  return '$path?from=${Uri.encodeComponent(target)}';
}

/// Only follow ?from= to a page inside this app that the person may open.
/// Stops a crafted link like /login?from=https://evil.example from sending
/// someone off-site after they type their password.
String? _safeTarget(String? from, bool isAdmin) {
  if (from == null || !from.startsWith('/') || from.startsWith('//')) {
    return null;
  }
  if (isAdminOnlyPath(from) && !isAdmin) return null;
  return from;
}