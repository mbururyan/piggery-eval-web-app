import '../core/constants/visit_template.dart';
import '../core/models/visit.dart';
import '../core/services/analytics.dart';
import 'visit_facts.dart';

/// The Production KPIs page's numbers (4 Dec). Pure: the page passes the
/// visits it already holds (OverviewData, narrowed by the filters).
///
/// Counted per FARM: each farm's latest visit in the period that has any
/// production figure, and that visit's figures and its OWN targets (copied
/// when the visit started), so a farm is judged by the targets of its day.
/// A farm visited twice in a quarter counts once, as it stands now (the
/// Farm practices rule).
///
/// Averages, not medians (Ryan's Power BI convention). A blank figure is
/// left out, never counted as 0.

/// One farm's production figures, from its latest production visit.
class FarmProduction {
  FarmProduction(this.visit);
  final Visit visit;

  String get farmerId => visit.farmerId;
  num? value(Kpi k) => (visit.section(VisitSection.production)?[k.id] as num?);
  num? target(Kpi k) => k.hasTarget ? visit.targets[k.id] : null;
  bool? meets(Kpi k) => k.meets(value(k), target(k));
}

/// One figure across farms.
class KpiFigure {
  KpiFigure(this.kpi, List<FarmProduction> farms)
      : values = [for (final f in farms) if (f.value(kpi) != null) f.value(kpi)!] {
    for (final f in farms) {
      final m = f.meets(kpi);
      if (m == null) continue;
      judged++;
      if (m) met++;
    }
  }

  final Kpi kpi;
  final List<num> values;

  /// Farms with both a figure and a target, and how many of them meet it.
  int judged = 0;
  int met = 0;

  int get farms => values.length;
  double? get average => values.isEmpty ? null : values.fold<num>(0, (a, b) => a + b) / values.length;
  num get total => values.fold<num>(0, (a, b) => a + b);
  int? get meetPct => judged == 0 ? null : (100 * met / judged).round();
}

/// One month of one figure: the month's average and share meeting target.
class MonthFigure {
  MonthFigure(this.month, this.figure);
  final DateTime month; // the 1st
  final KpiFigure figure;
}

/// One EO's farms for one figure (the EO who made each farm's latest visit).
class EoFigure {
  EoFigure(this.name, this.figure);
  final String name;
  final KpiFigure figure;
}

/// The value bands for the "how farms spread" chart, per figure: start,
/// step and how many bars (the first and last take everything beyond).
/// Chosen by hand to fit the figures' real ranges.
const kpiBins = <String, (num start, num step, int count)>{
  'born_alive': (7, 1, 9), //            ≤7 … 15+
  'pre_wean_mortality_pct': (0, 2, 9), // 0–2 … 16+
  'post_wean_mortality_pct': (0, 1, 9), // 0–1 … 8+
  'weaning_age_days': (21, 7, 6), //     ≤21 … 56+
  'weaning_weight_kg': (4, 1, 8), //     ≤4 … 11+
  'slaughter_age_weeks': (16, 2, 8), //  ≤16 … 30+
  'finish_weight_kg': (60, 10, 8), //    ≤60 … 130+
  'pigs_per_sow_year': (10, 2, 9), //    ≤10 … 26+
  'monthly_sales_fcl': (0, 5, 9), //     0–5 … 40+
};

/// One bar of the spread chart.
class Bin {
  Bin(this.label, this.from, this.to, this.farms);
  final String label;

  /// Null at the open ends.
  final num? from;
  final num? to;
  final int farms;
}

class ProductionStats {
  ProductionStats._(this.farms, this.previousFarms, this.months, this.newestFirst);

  /// Each farm's latest production visit in the period / the one before.
  final List<FarmProduction> farms;
  final List<FarmProduction> previousFarms;

  /// The 6 trend months, oldest first (the 1st of each).
  final List<DateTime> months;

  /// Every production visit from the trend's start, newest first.
  final List<Visit> newestFirst;

  static List<FarmProduction> _latestPerFarm(Iterable<Visit> newestFirst) {
    final seen = <String>{};
    return [
      for (final v in newestFirst)
        if (seen.add(v.farmerId)) FarmProduction(v),
    ];
  }

  static bool _hasProduction(Visit v) {
    final p = v.section(VisitSection.production);
    return p != null && ProductionTemplate.kpis.any((k) => p[k.id] is num);
  }

  /// [visits]: counting visits, already narrowed by the filters.
  /// [trendStart]: the 1st of the first of the 6 trend months (Ryan, 4
  /// Dec: always the last 6 months, whatever the period).
  static ProductionStats compute({
    required List<Visit> visits,
    required DateRange range,
    required DateRange previous,
    required DateTime trendStart,
  }) {
    final from = trendStart.isBefore(previous.start) ? trendStart : previous.start;
    final withFigures = [
      for (final v in visits)
        if (!v.isLegacy && _hasProduction(v) && !v.visitDate.isBefore(from) && v.visitDate.isBefore(range.end)) v,
    ]..sort((a, b) => b.visitDate.compareTo(a.visitDate));

    // Six months, empty ones included: the chart leaves them as gaps.
    final months = [for (var i = 0; i < 6; i++) DateTime(trendStart.year, trendStart.month + i)];
    return ProductionStats._(
      _latestPerFarm(withFigures.where((v) => range.contains(v.visitDate))),
      _latestPerFarm(withFigures.where((v) => previous.contains(v.visitDate))),
      months,
      withFigures,
    );
  }

  KpiFigure figure(Kpi k) => KpiFigure(k, farms);
  KpiFigure previousFigure(Kpi k) => KpiFigure(k, previousFarms);

  /// Month by month: each farm's latest figure within each month.
  List<MonthFigure> byMonth(Kpi k) => [
        for (final m in months)
          MonthFigure(
            m,
            KpiFigure(
              k,
              _latestPerFarm(newestFirst.where((v) => v.visitDate.year == m.year && v.visitDate.month == m.month)),
            ),
          ),
      ];

  /// By the EO who made each farm's latest visit, most farms first.
  List<EoFigure> byEo(Kpi k) {
    final groups = <String, List<FarmProduction>>{};
    for (final f in farms) {
      final name = f.visit.eoName.isEmpty ? 'Unknown' : f.visit.eoName;
      (groups[name] ??= []).add(f);
    }
    return [
      for (final e in groups.entries) EoFigure(e.key, KpiFigure(k, e.value)),
    ]
      ..removeWhere((e) => e.figure.farms == 0)
      ..sort((a, b) => b.figure.farms.compareTo(a.figure.farms));
  }

  /// The best [n] farms that meet the target, best first; and the [n]
  /// furthest from it, worst first. "Best" follows the figure: highest
  /// born alive, lowest mortality. With no target (Sales to FCL): the
  /// top and bottom [n] by value.
  (List<FarmProduction>, List<FarmProduction>) bestAndWorst(Kpi k, {int n = 20}) {
    final withValue = [for (final x in farms) if (x.value(k) != null) x];
    num f(FarmProduction x) => x.value(k)!;
    int better(FarmProduction a, FarmProduction b) =>
        k.higherIsBetter ? f(b).compareTo(f(a)) : f(a).compareTo(f(b));
    if (!k.hasTarget) {
      final sorted = [...withValue]..sort(better);
      return (sorted.take(n).toList(), sorted.reversed.take(n).toList());
    }
    final meet = [for (final x in withValue) if (x.meets(k) == true) x]..sort(better);
    final miss = [for (final x in withValue) if (x.meets(k) == false) x]..sort((a, b) => better(b, a));
    return (meet.take(n).toList(), miss.take(n).toList());
  }

  /// The target most farms in the period were judged against (targets
  /// are copied onto each visit, so they can differ after a change in
  /// Settings). Falls back to today's form value.
  num? typicalTarget(Kpi k) {
    if (!k.hasTarget) return null;
    final counts = <num, int>{};
    for (final f in farms) {
      final t = f.target(k);
      if (t != null) counts[t] = (counts[t] ?? 0) + 1;
    }
    if (counts.isEmpty) return defaultTargets[k.id];
    return (counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
  }

  /// The spread chart's bars.
  List<Bin> spread(Kpi k) {
    final (start, step, count) = kpiBins[k.id] ?? (0, 1, 10);
    final counts = List<int>.filled(count, 0);
    for (final v in figure(k).values) {
      final i = ((v - start) / step).floor().clamp(0, count - 1);
      counts[i]++;
    }
    String n(num x) => x == x.roundToDouble() ? '${x.round()}' : '$x';
    return [
      for (var i = 0; i < count; i++)
        Bin(
          i == 0
              ? '<${n(start + step)}'
              : i == count - 1
                  ? '${n(start + step * i)}+'
                  : step == 1
                      ? n(start + step * i)
                      : '${n(start + step * i)}–${n(start + step * (i + 1))}',
          i == 0 ? null : start + step * i,
          i == count - 1 ? null : start + step * (i + 1),
          counts[i],
        ),
    ];
  }
}

/// Does a whole bar meet [target]? For the spread chart's colour: green
/// only when every value in the bar would meet it.
bool binMeets(Kpi k, Bin b, num? target) {
  if (target == null || !k.hasTarget) return false;
  return k.higherIsBetter ? (b.from != null && b.from! >= target) : (b.to != null && b.to! <= target);
}