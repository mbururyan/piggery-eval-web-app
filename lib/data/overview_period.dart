import 'package:flutter/foundation.dart';

import '../core/services/analytics.dart';

/// What the Overview is looking at: one of the phone's periods (a week,
/// month, quarter or year, picked from the pills) OR a custom range from
/// the calendar button (Ryan, 27 Nov: "pills like in app, calendar button
/// to the side").
///
/// Separate from the list pages' dates (Filters.datePreset) on purpose:
/// looking at last quarter on the Overview shouldn't change what the
/// Visits table shows, and the other way round. EO / county / sub-county
/// ARE shared (Filters), so "Kiambu" stays picked across pages.
///
/// One per session, so the choice survives leaving the page and coming
/// back; [reset] runs on sign-out.
class OverviewPeriod extends ChangeNotifier {
  OverviewPeriod._();
  static final instance = OverviewPeriod._();

  Period? _period = _defaultPeriod(DateTime.now());
  DateTime? _from;
  DateTime? _to;

  /// True when the pick was "the current one" (This week, This month…):
  /// at midnight it moves on with the calendar. A past period or a custom
  /// range stays exactly as picked.
  bool _followsToday = _defaultPeriod(DateTime.now()).isCurrent(DateTime.now());

  /// The phone's default: on a Monday last week (the department meets on
  /// Mondays), otherwise this month.
  static Period _defaultPeriod(DateTime now) => now.weekday == DateTime.monday
      ? Period.containing(PeriodKind.week, now).before
      : Period.containing(PeriodKind.month, now);

  /// The pill in use, or null when a custom range is.
  Period? get period => _period;
  bool get isCustom => _period == null;

  /// Custom range, both days included. Null unless [isCustom].
  DateTime? get customFrom => _from;
  DateTime? get customTo => _to;

  void setPeriod(Period p) {
    _period = p;
    _from = _to = null;
    _followsToday = p.isCurrent(DateTime.now());
    notifyListeners();
  }

  void setCustom(DateTime from, DateTime to) {
    _period = null;
    _followsToday = false;
    _from = DateTime(from.year, from.month, from.day);
    _to = DateTime(to.year, to.month, to.day);
    notifyListeners();
  }

  void reset() {
    final now = DateTime.now();
    _period = _defaultPeriod(now);
    _from = _to = null;
    _followsToday = _period!.isCurrent(now);
    notifyListeners();
  }

  /// Called just after midnight (OverviewData's timer), for a tab left
  /// open overnight: "This week" becomes the new week on Monday, and
  /// everything is re-dated (a current period's range runs to the end of
  /// today, so the data window must move even within the same month).
  void newDay(DateTime now) {
    final p = _period;
    if (_followsToday && p != null) _period = Period.containing(p.kind, now);
    notifyListeners();
  }

  // ───────────────────────────── ranges ──────────────────────────────────

  /// The days counted, end exclusive. A pill uses the phone's own rule
  /// (the current period runs to the end of today), so the web and the
  /// phone show the same numbers for "This month".
  DateRange range(DateTime now) {
    final p = _period;
    if (p != null) return EoStats.rangeOf(p, now);
    return DateRange(_from!, DateTime(_to!.year, _to!.month, _to!.day + 1));
  }

  /// What the numbers are compared with. A pill: the phone's rule, the
  /// same stretch of the period before (1–27 Oct against 1–27 Nov). A
  /// custom range: the same number of days just before it.
  DateRange previous(DateTime now) {
    final r = range(now);
    final p = _period;
    if (p != null) return EoStats.previousOf(p, r);
    final days = r.end.difference(r.start).inDays;
    return DateRange(DateTime(r.start.year, r.start.month, r.start.day - days), r.start);
  }

  /// The visits the Overview loads: the period, the comparison, and the
  /// weeks the trend chart (4b) shows, in one date window, so it's one
  /// Firestore listener.
  DateRange window(DateTime now) {
    final r = range(now);
    final prev = previous(now);
    final lastDay = r.end.subtract(const Duration(days: 1));
    final monday = DateTime(lastDay.year, lastDay.month, lastDay.day - (lastDay.weekday - 1));
    final chartStart = DateTime(monday.year, monday.month, monday.day - 7 * (EoStats.chartWeeks - 1));
    // Production KPIs' "month by month" always shows the last 6 months
    // (Ryan, 4 Dec), whatever the period: about 2,000 more visits read at
    // sign-in for a short period, a fraction of a cent.
    final sixMonths = trendStart(now);
    var start = prev.start.isBefore(chartStart) ? prev.start : chartStart;
    if (sixMonths.isBefore(start)) start = sixMonths;
    return DateRange(start, r.end);
  }

  /// The 1st of the month 5 months before the period's last month: the
  /// start of the 6-month trend on Production KPIs.
  DateTime trendStart(DateTime now) {
    final lastDay = range(now).end.subtract(const Duration(days: 1));
    return DateTime(lastDay.year, lastDay.month - 5);
  }

  // ───────────────────────────── words ───────────────────────────────────

  /// "1–27 Nov 2026", "Week 47 · 16–21 Nov 2026": beside the pills.
  String rangeText(DateTime now) {
    final p = _period;
    if (p != null) return EoStats.rangeText(p, now);
    return span(range(now));
  }

  /// "compared with 1–27 Oct 2026".
  String comparedText(DateTime now) => 'compared with ${span(previous(now))}';

  /// Short, for under a number: "in Oct", "last week", "in Q3", "in 2025",
  /// "in the 14 days before".
  String previousName(DateTime now) {
    final p = _period;
    if (p == null) {
      final r = range(now);
      final days = r.end.difference(r.start).inDays;
      return days == 1 ? 'the day before' : 'the $days days before';
    }
    final prev = p.before;
    switch (p.kind) {
      case PeriodKind.week:
        final label = prev.label(now);
        return label.startsWith('Last') || label.startsWith('This') ? label.toLowerCase() : 'in $label';
      case PeriodKind.month:
        final m = _mon[prev.start.month - 1];
        return prev.start.year == p.start.year ? 'in $m' : 'in $m ${prev.start.year}';
      case PeriodKind.quarter:
        final q = 'Q${(prev.start.month - 1) ~/ 3 + 1}';
        return prev.start.year == p.start.year ? 'in $q' : 'in $q ${prev.start.year}';
      case PeriodKind.year:
        return 'in ${prev.start.year}';
    }
  }

  static const _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  /// "1–27 Oct 2026", "28 Oct – 3 Nov 2026", "1 Dec 2025 – 3 Jan 2026"
  /// for a range whose end is exclusive.
  static String span(DateRange r) {
    final a = r.start;
    final b = r.end.subtract(const Duration(days: 1));
    if (a.year == b.year && a.month == b.month) {
      return a.day == b.day ? '${a.day} ${_mon[a.month - 1]} ${a.year}' : '${a.day}–${b.day} ${_mon[b.month - 1]} ${b.year}';
    }
    if (a.year == b.year) return '${a.day} ${_mon[a.month - 1]} – ${b.day} ${_mon[b.month - 1]} ${b.year}';
    return '${a.day} ${_mon[a.month - 1]} ${a.year} – ${b.day} ${_mon[b.month - 1]} ${b.year}';
  }
}