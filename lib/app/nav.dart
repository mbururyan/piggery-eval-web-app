import 'package:flutter/material.dart';

/// Sidebar sections. The order here is the order on screen.
enum NavGroup {
  analytics('Analytics'),
  records('Records'),
  admin('Admin');

  const NavGroup(this.label);
  final String label;
}

/// One page of the web app: its URL, its place in the sidebar, and who may
/// open it.
///
/// One list drives BOTH the sidebar and the router (router.dart builds a
/// route per item), so a page can't exist in one and be missing from the
/// other, and "admin only" is decided in exactly one place.
class NavItem {
  const NavItem({
    required this.path,
    required this.label,
    required this.icon,
    required this.group,
    required this.step,
    required this.blurb,
    this.adminOnly = false,
  });

  final String path;
  final String label;
  final IconData icon;
  final NavGroup group;

  /// Which build step fills this page in. Placeholder text only; removed
  /// as each page arrives.
  final int step;
  final String blurb;

  /// The sidebar's line icon (27 Nov: the wireframes' set), named after
  /// the page's path: /eo-performance → assets/icons/eo-performance.svg.
  String get svg => 'assets/icons$path.svg';

  /// EOs never see it in the sidebar, and the router bounces them if they
  /// type the URL.
  final bool adminOnly;
}

const kHomePath = '/overview';

const navItems = <NavItem>[
  // ── Analytics ─────────────────────────────────────────────────────────
  NavItem(
    path: '/overview',
    label: 'Overview',
    icon: Icons.space_dashboard_outlined,
    group: NavGroup.analytics,
    step: 4,
    blurb: 'Visits, new farmers, pigs per farm, scores, coverage and rating mix, '
        'department-wide with drill-down per EO.',
  ),
  NavItem(
    path: '/eo-performance',
    label: 'EO performance',
    icon: Icons.groups_outlined,
    group: NavGroup.analytics,
    step: 5,
    adminOnly: true,
    blurb: 'Visits per EO per week and month, coverage, new farmers and average '
        'scores. Feeds the monthly KPI report and the Monday meeting.',
  ),
  NavItem(
    path: '/projections',
    label: 'Projections',
    icon: Icons.trending_up,
    group: NavGroup.analytics,
    step: 6,
    blurb: 'Pigs reaching market age by month: department totals by EO, '
        'county and sub-county.',
  ),
  NavItem(
    path: '/production',
    label: 'Production KPIs',
    icon: Icons.query_stats,
    group: NavGroup.analytics,
    step: 7,
    blurb: 'Mortality, weaning, pigs per sow per year and sales to FCL, '
        'against the KPI targets.',
  ),
  NavItem(
    path: '/practices',
    label: 'Farm practices',
    icon: Icons.fact_check_outlined,
    group: NavGroup.analytics,
    step: 7,
    blurb: 'How well farms are run: ratings, section scores, weakest questions, '
        'and every biosecurity, herd health, records, feeds, breeding and housing '
        'question across farms, including swill feeding (ASF risk).',
  ),
  NavItem(
    path: '/herd-map',
    label: 'Herd map',
    icon: Icons.map_outlined,
    group: NavGroup.analytics,
    step: 4,
    blurb: 'Pigs, sows and farms on a map of Kenya by county and sub-county; '
        'click a county for its top farms.',
  ),

  // ── Records ───────────────────────────────────────────────────────────
  NavItem(
    path: '/farmers',
    label: 'Farmers',
    icon: Icons.agriculture_outlined,
    group: NavGroup.records,
    step: 3,
    blurb: 'Every farmer with their latest visit summary. Search, filter and '
        'export to Excel.',
  ),
  NavItem(
    path: '/visits',
    label: 'Visits',
    icon: Icons.assignment_outlined,
    group: NavGroup.records,
    step: 3,
    blurb: 'Every submitted and legacy visit, filterable by date, EO and area. '
        'Export to Excel.',
  ),
  NavItem(
    path: '/data-quality',
    label: 'Data quality',
    icon: Icons.rule_outlined,
    group: NavGroup.records,
    // Admins only (3 Dec): it deletes and corrects records.
    adminOnly: true,
    step: 8,
    blurb: 'Farmers missing a PF, ID, phone, email or location, and farmers '
        'never visited.',
  ),

  // ── Admin ─────────────────────────────────────────────────────────────
  NavItem(
    path: '/pf-queue',
    label: 'PF queue',
    icon: Icons.pending_actions_outlined,
    group: NavGroup.admin,
    step: 8,
    adminOnly: true,
    blurb: 'Farmers registered on the phone and waiting for a PF number.',
  ),
  NavItem(
    path: '/users',
    label: 'Users',
    icon: Icons.manage_accounts_outlined,
    group: NavGroup.admin,
    step: 9,
    adminOnly: true,
    blurb: 'Create, edit and deactivate accounts, and reset passwords.',
  ),
  NavItem(
    path: '/settings',
    label: 'Settings',
    icon: Icons.tune,
    group: NavGroup.admin,
    step: 11,
    adminOnly: true,
    blurb: 'KPI targets and the "due for a visit" limit.',
  ),
];

/// The item a URL belongs to. Matches on the first path segment, so later
/// detail pages (/farmers/abc123) still light up "Farmers" in the sidebar.
NavItem? navItemFor(String location) {
  final segments = Uri.parse(location).pathSegments;
  if (segments.isEmpty) return null;
  final first = segments.first;
  for (final item in navItems) {
    if (item.path == '/$first') return item;
  }
  return null;
}

bool isAdminOnlyPath(String location) =>
    navItemFor(location)?.adminOnly ?? false;