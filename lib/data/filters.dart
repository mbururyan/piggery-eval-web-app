import 'package:flutter/foundation.dart';

import '../core/models/farmer.dart';
import '../core/models/visit.dart';

/// The date choices for visits. "This week", "Last week", "This month",
/// "Last 3 months" and "This year" follow the same rules as the phone's
/// Analytics periods (Monday-start weeks; last week = Mon–Sun; everything
/// else runs to the end of today); the rest are web-only.
enum DatePreset {
  thisWeek('This week'),
  lastWeek('Last week'),
  thisMonth('This month'),
  lastMonth('Last month'),
  last3Months('Last 3 months'),
  thisYear('This year'),
  last12Months('Last 12 months'),
  allTime('All time'),
  custom('Custom range…');

  const DatePreset(this.label);
  final String label;
}

/// The filters shared by every page.
///
/// Kept in memory (decided 27 Nov): they carry across pages while you
/// work and reset on reload or sign-out. A null value = no filter.
///
///  - EO, county, sub-county: set in the Filters panel, apply to farmers
///    AND visits.
///  - Dates: set with the date chip, apply to visits only (a farmer isn't
///    "in" a month; their visits are).
/// A span of days: [start] included, [end] NOT included (both midnight).
///
/// The web's own type, on purpose: an earlier version borrowed the phone's
/// DateRange and Period from lib/core, and broke the moment the phone's
/// Analytics periods were renamed. Dates are simple enough to own here.
class DayRange {
  const DayRange(this.start, this.end);
  final DateTime start;
  final DateTime end;

  bool contains(DateTime d) => !d.isBefore(start) && d.isBefore(end);
}

class Filters extends ChangeNotifier {
  Filters._();
  static final instance = Filters._();

  /// One EO's uid, [unassigned], or null for everyone. Admins only (EOs
  /// only ever see their own data anyway).
  String? eoUid;

  /// The "Unassigned" choice in the EO filter (handoff 1 Dec §3): farmers
  /// with no assigned EO (assigned_eo_uid null, read as ''). Not a real
  /// uid, so it can never match an account.
  static const unassigned = '__unassigned__';
  bool get isUnassigned => eoUid == unassigned;

  /// Farmers who are Unassigned right now, by id. Kept up to date by
  /// DataStore, so the Unassigned filter can find their visits (nobody
  /// "makes" a visit as Unassigned; a visit matches when its farmer is
  /// Unassigned).
  Set<String> unassignedFarmerIds = const {};

  /// A county as shown in the list. "" means "No location".
  String? county;

  /// A sub-county as shown in the list.
  String? subcounty;

  DatePreset datePreset = defaultPreset(DateTime.now());

  /// Target lines on the Overview charts (Ryan, 27 Nov: a switch, off by
  /// default). A display choice, not a filter: it doesn't count in
  /// [activeCount] and "Clear filters" leaves it alone.
  bool showTargets = false;

  void setShowTargets(bool on) {
    showTargets = on;
    notifyListeners();
  }

  /// Only used when [datePreset] is custom. Both days included.
  DateTime? customFrom;
  DateTime? customTo;

  /// The phone's rule (Ryan, 24 Nov): the department meets on Mondays, so
  /// on a Monday the natural question is last week. Otherwise this month.
  static DatePreset defaultPreset(DateTime now) =>
      now.weekday == DateTime.monday ? DatePreset.lastWeek : DatePreset.thisMonth;

  /// EO / county / sub-county only. Dates have their own chip and are
  /// always set, so they don't count as "filtered".
  bool get isActive => eoUid != null || county != null || subcounty != null;

  /// How many filters are set: the number on the Filters button.
  int get activeCount => [eoUid, county, subcounty].where((v) => v != null).length;

  void setEo(String? uid) {
    eoUid = uid;
    notifyListeners();
  }

  /// Changing county clears the sub-county: "Ruiru" under "Nakuru" would
  /// silently match nothing.
  void setCounty(String? value) {
    county = value;
    subcounty = null;
    notifyListeners();
  }

  void setSubcounty(String? value) {
    subcounty = value;
    notifyListeners();
  }

  void setDatePreset(DatePreset p) {
    datePreset = p;
    notifyListeners();
  }

  void setCustomRange(DateTime from, DateTime to) {
    customFrom = DateTime(from.year, from.month, from.day);
    customTo = DateTime(to.year, to.month, to.day);
    datePreset = DatePreset.custom;
    notifyListeners();
  }

  /// "Clear filters" in the panel: EO, county, sub-county. Dates stay.
  void clear() {
    if (!isActive) return;
    eoUid = null;
    county = null;
    subcounty = null;
    notifyListeners();
  }

  /// Sign-out: everything back to how a fresh session starts.
  void resetAll() {
    eoUid = null;
    county = null;
    subcounty = null;
    datePreset = defaultPreset(DateTime.now());
    customFrom = null;
    customTo = null;
    showTargets = false;
    notifyListeners();
  }

  /// The visit dates to load: from start (inclusive) to end (exclusive),
  /// or null for all time.
  DayRange? visitRange([DateTime? at]) {
    final now = at ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    // Monday of this week. DateTime.weekday is 1 for Monday … 7 for Sunday.
    final monday = DateTime(today.year, today.month, today.day - (today.weekday - 1));
    return switch (datePreset) {
      DatePreset.thisWeek => DayRange(monday, tomorrow),
      // Ends where this week starts (Monday 00:00), so last Sunday's
      // visits are in it: a Sunday visit counts in its week.
      DatePreset.lastWeek => DayRange(DateTime(monday.year, monday.month, monday.day - 7), monday),
      DatePreset.thisMonth => DayRange(DateTime(today.year, today.month, 1), tomorrow),
      DatePreset.lastMonth =>
        DayRange(DateTime(today.year, today.month - 1, 1), DateTime(today.year, today.month, 1)),
      // This month and the two before it (1 Sep – today, in November).
      DatePreset.last3Months => DayRange(DateTime(today.year, today.month - 2, 1), tomorrow),
      DatePreset.thisYear => DayRange(DateTime(today.year, 1, 1), tomorrow),
      DatePreset.last12Months => DayRange(_monthsBack(tomorrow, 12), tomorrow),
      DatePreset.allTime => null,
      DatePreset.custom => (customFrom == null || customTo == null)
          ? DayRange(DateTime(today.year, today.month, 1), tomorrow)
          // +1 day: the "to" day itself is included.
          : DayRange(customFrom!, DateTime(customTo!.year, customTo!.month, customTo!.day + 1)),
    };
  }

  /// [d] moved back [n] calendar months, the day held where it can be
  /// (31 Mar − 1 month = 28 Feb, not 3 Mar as plain DateTime would give).
  static DateTime _monthsBack(DateTime d, int n) {
    final first = DateTime(d.year, d.month - n, 1);
    final lastDay = DateTime(first.year, first.month + 1, 0).day;
    return DateTime(first.year, first.month, d.day > lastDay ? lastDay : d.day);
  }

  /// "Last week · 16–22 Nov 2026", for the date chip and scope line.
  String get dateLabel {
    final r = visitRange();
    if (r == null) return 'All time';
    final last = r.end.subtract(const Duration(days: 1));
    final label = datePreset == DatePreset.custom ? null : datePreset.label;
    final span = _span(r.start, last);
    return label == null ? span : '$label · $span';
  }

  static const _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  static String _span(DateTime a, DateTime b) {
    if (a.year == b.year && a.month == b.month) {
      return a.day == b.day
          ? '${a.day} ${_mon[a.month - 1]} ${a.year}'
          : '${a.day}–${b.day} ${_mon[b.month - 1]} ${b.year}';
    }
    if (a.year == b.year) return '${a.day} ${_mon[a.month - 1]} – ${b.day} ${_mon[b.month - 1]} ${b.year}';
    return '${a.day} ${_mon[a.month - 1]} ${a.year} – ${b.day} ${_mon[b.month - 1]} ${b.year}';
  }

  /// "EO: Dennis Ngetich · County: Kiambu · Sub-county: all", for the
  /// About sheet of an export, so a file says what it was filtered to.
  String describe(String? Function(String uid) eoName, {bool withDates = false}) => [
        if (withDates) 'Dates: $dateLabel',
        'EO: ${eoUid == null ? 'all' : (eoName(eoUid!) ?? eoUid)}',
        'County: ${county == null ? 'all' : (county!.isEmpty ? 'no location' : county)}',
        'Sub-county: ${subcounty ?? 'all'}',
      ].join(' · ');

  /// Does this farmer pass the filters? Uses the farmer's CURRENT assigned
  /// EO and location (where the farm is today).
  bool farmer(Farmer f) =>
      eoFarmer(f) &&
      (county == null || _same(f.location.county, county!)) &&
      (subcounty == null || _same(f.location.subcounty, subcounty!));

  /// Does this visit pass the filters? Uses the EO who DID the visit and
  /// the county/sub-county COPIED onto it on the day, so history doesn't
  /// move when a farmer moves or is reassigned. (Dates are applied when
  /// the visits are loaded.)
  bool visit(Visit v) =>
      eoVisit(v) &&
      (county == null || _same(v.county ?? '', county!)) &&
      (subcounty == null || _same(v.subcounty ?? '', subcounty!));

  /// The EO part of the filters on its own, for pages that do their own
  /// location matching (Herd map, EO performance).
  bool eoFarmer(Farmer f) =>
      eoUid == null || (isUnassigned ? f.assignedEoUid.isEmpty : f.assignedEoUid == eoUid);

  bool eoVisit(Visit v) =>
      eoUid == null || (isUnassigned ? unassignedFarmerIds.contains(v.farmerId) : v.eoUid == eoUid);

  /// Locations are typed by people: ignore case and stray spaces.
  static bool _same(String a, String b) => a.trim().toLowerCase() == b.trim().toLowerCase();
}