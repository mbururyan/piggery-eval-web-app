import '../core/models/farmer.dart';
import '../core/models/visit.dart';
import '../core/services/analytics.dart';
import 'overview_data.dart';
import 'visit_answers.dart';
import 'visit_facts.dart';

/// The EO performance page's numbers (step 5, 1 Dec). Pure, like the
/// Overview's: the page passes visits and farmers already narrowed by the
/// county / sub-county filters.
///
/// Rules, kept the same as everywhere else:
///  • visits: counting visits (submitted or legacy), by the EO who MADE
///    them (eo_uid);
///  • target: the weekly target per 7 calendar days, Mon–Sun (27 Nov);
///  • average score: legacy and unscored visits left out, never as 0;
///  • questions answered: app visits only, the 7 graded sections;
///  • new farmers: registered in the field (source 'app') by that EO;
///  • farmers, due, never visited: the farmers each EO looks after NOW
///    (assigned_eo_uid), with "Unassigned" as its own row (1 Dec: 3,490
///    legacy farmers have assigned_eo_uid null).

/// One EO's row (or the Unassigned row: [uid] null).
class EoPerfRow {
  EoPerfRow(this.uid, this.name);

  final String? uid;
  final String name;

  int visits = 0;
  int target = 0;
  final Set<String> farmsVisited = {};
  int newFarmers = 0;
  final List<int> _scores = [];
  int answered = 0;
  int asked = 0;

  /// App visits counted in [answered] / [asked] (legacy visits have no
  /// questions).
  int appVisits = 0;

  /// Farmers they look after now, those overdue, those never visited.
  int farmers = 0;
  int due = 0;
  int never = 0;

  /// Visits in each of the weekly grid's weeks, oldest first.
  late List<int> weekVisits;

  bool get isUnassigned => uid == null;

  int? get avgScore => _scores.isEmpty ? null : (_scores.reduce((a, b) => a + b) / _scores.length).round();

  /// Visits as a share of target, 0–∞. Null with no target.
  int? get targetPct => target == 0 ? null : (100 * visits / target).round();

  int? get answeredPct => asked == 0 ? null : (100 * answered / asked).round();

  /// "36/42": questions answered on an average visit, out of the questions
  /// a visit has (Ryan, 4 Dec: the count says more than a %). Per visit,
  /// not a total, so an EO with 30 visits reads the same way as one with 3.
  String? get answeredPerVisit {
    if (appVisits == 0 || asked == 0) return null;
    final perVisit = (asked / appVisits).round();
    return '${(answered / appVisits).round()}/$perVisit';
  }
}

class EoPerformance {
  EoPerformance._(this.rows, this.weeks, this.weeklyTarget);

  /// EOs (most visits first), then Unassigned last when it has farmers.
  final List<EoPerfRow> rows;

  /// The grid's Mondays, oldest first (the phone's 8-week rule: ending
  /// with the week holding the period's last day).
  final List<DateTime> weeks;
  final int weeklyTarget;

  /// [eos]: (uid, name) of the active EOs to list, visits or not.
  /// [visits]: counting visits for the whole Overview window (the period,
  /// its comparison and the weeks before), already filtered by location.
  /// [farmers]: farmers already filtered by location, and by who looks
  /// after them if an EO is picked.
  static EoPerformance compute({
    required List<(String, String)> eos,
    required List<Visit> visits,
    required List<Farmer> farmers,
    required DateRange range,
    required DateTime now,
    required int dueMonths,
    required int weeklyTarget,
    bool includeUnassigned = true,
  }) {
    final rows = <String, EoPerfRow>{for (final (uid, name) in eos) uid: EoPerfRow(uid, name)};
    EoPerfRow rowFor(String uid, String name) => rows.putIfAbsent(uid, () => EoPerfRow(uid, name));

    // Weeks of the grid.
    final anchor = range.end.subtract(const Duration(days: 1));
    final lastMonday = DateTime(anchor.year, anchor.month, anchor.day - (anchor.weekday - 1));
    final weeks = [
      for (var i = EoStats.chartWeeks - 1; i >= 0; i--)
        DateTime(lastMonday.year, lastMonday.month, lastMonday.day - 7 * i),
    ];
    final gridStart = weeks.first;
    final gridEnd = DateTime(lastMonday.year, lastMonday.month, lastMonday.day + 7);

    final weekCounts = <String, List<int>>{};
    for (final v in visits) {
      // Someone not in the list (an admin, a deactivated EO) still gets a
      // row once they've made visits, under the name on the visit.
      final r = rowFor(v.eoUid, v.eoName.isEmpty ? 'Unknown' : v.eoName);
      if (!v.visitDate.isBefore(gridStart) && v.visitDate.isBefore(gridEnd)) {
        final w = v.visitDate.difference(gridStart).inDays ~/ 7;
        (weekCounts[r.uid!] ??= List<int>.filled(weeks.length, 0))[w]++;
      }
      if (!range.contains(v.visitDate)) continue;
      r.visits++;
      r.farmsVisited.add(v.farmerId);
      final s = v.scorePct;
      if (s != null) r._scores.add(s);
      if (!v.isLegacy) {
        final (a, t) = v.questionCount;
        r.answered += a;
        r.asked += t;
        r.appVisits++;
      }
    }

    // Farmers: new (by who registered them), and who looks after whom now.
    final unassigned = EoPerfRow(null, 'Unassigned');
    final cutoff = DateTime(now.year, now.month - dueMonths, now.day);
    for (final f in farmers) {
      if (f.source == 'app' && f.registeredAt != null && range.contains(f.registeredAt!)) {
        rows[f.createdBy]?.newFarmers++;
      }
      // The model reads assigned_eo_uid: null as '' (Unassigned).
      final owner = f.assignedEoUid;
      // Farmers still pointing at someone not listed (a deactivated EO)
      // get that person's row, so stranded farmers show up for reassigning.
      final r = owner.isEmpty ? unassigned : rowFor(owner, f.assignedEoName);
      r.farmers++;
      final last = f.summary?.lastVisitDate;
      if (last == null) {
        r.never++;
      } else if (last.isBefore(cutoff)) {
        r.due++;
      }
    }

    final target = periodTarget(weeklyTarget, range);
    final list = rows.values.toList();
    for (final r in list) {
      r.target = target;
      r.weekVisits = weekCounts[r.uid] ?? List<int>.filled(weeks.length, 0);
    }
    list.sort((a, b) {
      final c = b.visits.compareTo(a.visits);
      return c != 0 ? c : a.name.compareTo(b.name);
    });
    if (includeUnassigned && unassigned.farmers > 0) {
      unassigned.weekVisits = List<int>.filled(weeks.length, 0);
      list.add(unassigned);
    }
    return EoPerformance._(list, weeks, weeklyTarget);
  }

  /// The Overview's rule, so the two pages never disagree on a target.
  static int periodTarget(int weekly, DateRange range) => OverviewData.periodTarget(weekly, range);
}