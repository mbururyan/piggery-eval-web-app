import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/models/farmer.dart';
import '../core/models/visit.dart';
import '../core/services/analytics.dart';
import '../data/eo_performance.dart';
import '../data/visit_answers.dart';
import '../data/visit_facts.dart';
import 'xlsx.dart';

/// The monthly EO KPI report (step 5, 1 Dec): Ryan's per-EO workbook, now
/// from app data. One tab per EO, a row per month of the year (to this
/// month for the current year), plus a Summary tab of visits per EO per
/// month. Slaughter figures (pigs delivered, CDW…) join later, if
/// slaughter data is uploaded (step 13).

/// A year's counting visits, read once for the export (not a listener):
/// about 6,000 documents for a full year at today's size, so a few
/// seconds and ~6,000 reads, only when someone presses the button.
Future<List<Visit>> loadYearVisits(int year) async {
  final snap = await FirebaseFirestore.instance
      .collection('visits')
      .where('visit_date', isGreaterThanOrEqualTo: Timestamp.fromDate(DateTime(year)))
      .where('visit_date', isLessThan: Timestamp.fromDate(DateTime(year + 1)))
      .get();
  return [
    for (final d in snap.docs)
      if (d.data()['status'] == 'submitted' || d.data()['source'] == 'legacy') Visit.fromDoc(d),
  ];
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// One month's figures for one EO.
class _Month {
  int visits = 0;
  int target = 0;
  final Set<String> farms = {};
  int newFarmers = 0;
  final List<int> scores = [];
  int answered = 0, asked = 0;
  int countedFarms = 0, pigs = 0, sows = 0;
}

List<int> buildEoKpiWorkbook({
  required int year,
  required List<Visit> visits,
  required List<Farmer> farmers,
  required List<(String, String)> eos,
  required int weeklyTarget,
  required DateTime now,
  required String exportedBy,
}) {
  // Months to report: the whole year, or up to this month for this year.
  final lastMonth = year == now.year ? now.month : 12;
  DateRange monthRange(int m) {
    final start = DateTime(year, m);
    final end = DateTime(year, m + 1);
    // This month runs to the end of today (the app's rule for a running
    // period), so its target isn't a full month's.
    final today = DateTime(now.year, now.month, now.day + 1);
    return DateRange(start, end.isAfter(today) ? today : end);
  }

  final grid = <String, List<_Month>>{
    for (final (uid, _) in eos) uid: [for (var m = 1; m <= lastMonth; m++) _Month()],
  };

  // Visits, newest first so each farm's latest count in a month is seen
  // first (the phone's herd rule).
  final sorted = [...visits]..sort((a, b) => b.visitDate.compareTo(a.visitDate));
  final counted = <String, Set<String>>{}; // "uid|month" → farms already counted
  for (final v in sorted) {
    if (v.visitDate.year != year || v.visitDate.month > lastMonth) continue;
    final months = grid[v.eoUid];
    if (months == null) continue; // not an EO in the list
    final m = months[v.visitDate.month - 1];
    m.visits++;
    m.farms.add(v.farmerId);
    final s = v.scorePct;
    if (s != null) m.scores.add(s);
    if (!v.isLegacy) {
      final (a, t) = v.questionCount;
      m.answered += a;
      m.asked += t;
    }
    final pigs = v.totalPigs;
    if (pigs != null && (counted['${v.eoUid}|${v.visitDate.month}'] ??= {}).add(v.farmerId)) {
      m.countedFarms++;
      m.pigs += pigs;
      m.sows += v.count('sows') ?? 0;
    }
  }

  for (final f in farmers) {
    final at = f.registeredAt;
    if (f.source != 'app' || at == null || at.year != year || at.month > lastMonth) continue;
    grid[f.createdBy]?[at.month - 1].newFarmers++;
  }
  for (final months in grid.values) {
    for (var i = 0; i < months.length; i++) {
      months[i].target = EoPerformance.periodTarget(weeklyTarget, monthRange(i + 1));
    }
  }

  int? mean(List<int> xs) => xs.isEmpty ? null : (xs.reduce((a, b) => a + b) / xs.length).round();
  int? pct(int a, int b) => b == 0 ? null : (100 * a / b).round();

  // ── Summary: visits per EO per month
  List<XCell> summaryRow(String uid, String name) {
    final months = grid[uid]!;
    final total = months.fold<int>(0, (a, m) => a + m.visits);
    final target = months.fold<int>(0, (a, m) => a + m.target);
    return [
      XCell.text(name),
      for (final m in months) XCell.number(m.visits),
      XCell.number(total, bold: true),
      XCell.number(target),
      XCell.number(pct(total, target)),
    ];
  }

  final summary = XSheet(
    name: 'Summary',
    columns: [
      ('EO', 22),
      for (var m = 1; m <= lastMonth; m++) (_months[m - 1], 8),
      ('Total', 9),
      ('Target', 9),
      ('% of target', 11),
    ],
    rows: [for (final (uid, name) in eos) summaryRow(uid, name)],
  );

  // ── One tab per EO
  const columns = <(String, double)>[
    ('Month', 9),
    ('Visits', 9),
    ('Target', 9),
    ('% of target', 11),
    ('Farms visited', 13),
    ('New farmers', 12),
    ('Avg visit score (%)', 18),
    ('Questions answered (%)', 21),
    ('Farms counted', 13),
    ('Pigs counted', 12),
    ('Sows counted', 12),
  ];
  final tabs = <XSheet>[];
  final used = <String>{'Summary', 'About'};
  for (final (uid, name) in eos) {
    final months = grid[uid]!;
    final rows = [
      for (final (i, m) in months.indexed)
        [
          XCell.text(_months[i]),
          XCell.number(m.visits),
          XCell.number(m.target),
          XCell.number(pct(m.visits, m.target)),
          XCell.number(m.farms.length),
          XCell.number(m.newFarmers),
          XCell.number(mean(m.scores)),
          XCell.number(pct(m.answered, m.asked)),
          XCell.number(m.countedFarms),
          XCell.number(m.pigs),
          XCell.number(m.sows),
        ],
    ];
    final allScores = [for (final m in months) ...m.scores];
    final v = months.fold<int>(0, (a, m) => a + m.visits);
    final t = months.fold<int>(0, (a, m) => a + m.target);
    final totals = [
      XCell.bold('$year'),
      XCell.number(v, bold: true),
      XCell.number(t, bold: true),
      XCell.number(pct(v, t), bold: true),
      // Farms visited over the year: different farms, not a sum of months.
      XCell.number(months.expand((m) => m.farms).toSet().length, bold: true),
      XCell.number(months.fold<int>(0, (a, m) => a + m.newFarmers), bold: true),
      XCell.number(mean(allScores), bold: true),
      XCell.number(
          pct(months.fold<int>(0, (a, m) => a + m.answered), months.fold<int>(0, (a, m) => a + m.asked)),
          bold: true),
      // Herd columns don't add up across months (the same farm counted
      // twice), so the totals row leaves them blank.
      XCell.empty,
      XCell.empty,
      XCell.empty,
    ];
    tabs.add(XSheet(name: _tabName(name, used), columns: columns, rows: rows, totals: totals));
  }

  return buildWorkbook(
    sheets: [summary, ...tabs],
    notes: XNotes(name: 'About', lines: [
      ('EO KPI report $year: Piggery Evaluator', XStyles.title),
      ('Exported ${exportStamp(now)} by $exportedBy', XStyles.muted),
      ('', null),
      ('Summary: visits per EO per month. Then one tab per EO, a row per month.', null),
      ('', null),
      ('How each figure is worked out', XStyles.bold),
      ('• Visits: submitted visits (and old-app visits), by the EO who made them.', null),
      ('• Target: $weeklyTarget visits a week (Mon–Sun), per 7 calendar days of the month; '
          'this month counts only the days so far.', null),
      ('• Farms visited: different farms. New farmers: registered in the field by that EO '
          '(imported farmers are not counted as new).', null),
      ('• Avg visit score: app visits that were scored. Old-app visits have no score and are '
          'left out, never counted as 0.', null),
      ('• Questions answered: share of the 7 graded sections\' questions answered on app visits.', null),
      ("• Pigs and sows counted: each farm's latest count in that month by that EO. They don't "
          "add up across months, so the year row leaves them blank.", null),
      ('• Slaughter figures (pigs delivered, CDW) are not in this report: they need slaughter '
          'data, which the app doesn\'t hold yet.', null),
      ('', null),
      ("This file holds farmers' personal data. Keep it inside FCL and delete "
          'copies you no longer need.', XStyles.flag),
    ]),
  );
}

/// Excel tab names: 31 characters, none of : \ / ? * [ ], and unique.
String _tabName(String name, Set<String> used) {
  var base = name.replaceAll(RegExp(r'[:\\/?*\[\]]'), ' ').trim();
  if (base.isEmpty) base = 'EO';
  if (base.length > 31) base = base.substring(0, 31);
  var candidate = base;
  for (var n = 2; used.contains(candidate); n++) {
    final suffix = ' ($n)';
    candidate = '${base.substring(0, (31 - suffix.length).clamp(0, base.length))}$suffix';
  }
  used.add(candidate);
  return candidate;
}