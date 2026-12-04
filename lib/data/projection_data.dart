import '../core/constants/visit_template.dart';
import '../core/models/farmer.dart';
import '../core/services/projections.dart';

/// How old a farm's latest count is, for colouring the bars and flagging
/// rows. Three groups, so a month's figure can show how much of it rests
/// on recent counts.
enum CountAge {
  /// Counted this calendar month or last.
  recent,

  /// Older than that, but not yet due for a visit.
  earlier,

  /// Last counted more than the "due for a visit" limit ago (Settings,
  /// default 4 months). Still in the numbers (25 Nov), just flagged.
  /// Ryan, 4 Dec: never call this "stale" on screen; say "due for a visit".
  due,
}

/// One counted farm on the Projections pages: its pigs per month across
/// the five months shown, and how old its count is.
class ProjFarm {
  ProjFarm(this.farmer, this.age, this.visitedIndex);

  final Farmer farmer;
  final CountAge age;

  /// The month of the latest count, counted from year 0 (same trick as the
  /// shared rule: "7 months later" is plain addition).
  final int visitedIndex;

  /// Pigs ready in each of the five months (this month first).
  final List<int> perMonth = List.filled(Projections.monthsAhead + 1, 0);

  int get total => perMonth.fold(0, (a, b) => a + b);

  DateTime get countedOn => farmer.summary!.lastVisitDate!;

  bool get isDue => age == CountAge.due;
}

/// One line of the By EO / By location tables.
class ProjRow {
  ProjRow(this.key, this.label);

  /// EO uid ('' = Unassigned), or the county / sub-county as typed
  /// ('' = no location). What a click filters on.
  final String key;
  final String label;
  final List<int> perMonth = List.filled(Projections.monthsAhead + 1, 0);

  /// Counted farms in this group, including ones with no pigs in the
  /// five months (so the column agrees with the coverage line).
  int farms = 0;

  /// Of [total], pigs that come from farms due for a visit.
  int duePigs = 0;

  int get total => perMonth.fold(0, (a, b) => a + b);

  /// Share of this row's pigs resting on counts due for a visit, 0–100.
  int get dueShare => total == 0 ? 0 : (duePigs * 100 / total).round();
}

/// Everything the Projections hub and its screens draw, from one pass over
/// the farmers.
///
/// The numbers themselves come from [Projections.compute] — the rule file
/// copied byte for byte from the phone — so the web and the phone can
/// never disagree on a month's total. This class only regroups them
/// (per farm, by count age, by EO, by place).
class ProjectionData {
  ProjectionData._({
    required this.core,
    required this.farms,
    required this.thisMonthIndex,
    required this.dueMonths,
  });

  final Projections core;

  /// Every counted farm (latest visit has age bands), any pigs or none.
  final List<ProjFarm> farms;

  /// This month, counted from year 0.
  final int thisMonthIndex;

  /// The Settings "due for a visit" limit these figures were grouped by.
  final int dueMonths;

  List<DateTime> get months => [for (final m in core.months) m.month];
  List<int> get totals => [for (final m in core.months) m.pigs];
  int get total => core.totalPigs;
  int get counted => core.countedFarms;
  int get dueFarms => core.staleFarms;
  int get uncounted => core.uncountedFarms;

  /// Pigs per month split by count age: [age][month].
  late final List<List<int>> byAge = () {
    final out = [for (final _ in CountAge.values) List.filled(months.length, 0)];
    for (final f in farms) {
      for (var i = 0; i < months.length; i++) {
        out[f.age.index][i] += f.perMonth[i];
      }
    }
    return out;
  }();

  /// Pigs per month from farms due for a visit, as a share 0–100.
  int dueShare(int month) {
    final t = totals[month];
    return t == 0 ? 0 : (byAge[CountAge.due.index][month] * 100 / t).round();
  }

  static ProjectionData compute(
    List<Farmer> farmers, {
    required DateTime now,
    required int dueMonths,
  }) {
    final core = Projections.compute(farmers, now: now, staleMonths: dueMonths);
    int index(DateTime d) => d.year * 12 + d.month - 1;
    final thisMonth = index(now);
    // Same cut-off as the shared rule's "stale" count, so the farms we
    // flag here are exactly the ones it counts.
    final dueCutoff = DateTime(now.year, now.month - dueMonths, now.day);

    final byId = <String, ProjFarm>{};
    final list = <ProjFarm>[];
    for (final f in farmers) {
      final s = f.summary;
      // The shared rule's own test for "counted".
      if (s == null || s.lastVisitDate == null || s.bands.isEmpty) continue;
      final visited = index(s.lastVisitDate!);
      final age = s.lastVisitDate!.isBefore(dueCutoff)
          ? CountAge.due
          : (thisMonth - visited <= 1 ? CountAge.recent : CountAge.earlier);
      final pf = ProjFarm(f, age, visited);
      byId[f.id] = pf;
      list.add(pf);
    }
    for (final (i, m) in core.months.indexed) {
      for (final (f, pigs) in m.farms) {
        final pf = byId[f.id];
        if (pf != null) pf.perMonth[i] += pigs;
      }
    }
    return ProjectionData._(core: core, farms: list, thisMonthIndex: thisMonth, dueMonths: dueMonths);
  }

  /// Farms with pigs ready in [month], biggest first.
  List<ProjFarm> farmsIn(int month) =>
      [for (final f in farms) if (f.perMonth[month] > 0) f]..sort((a, b) => b.perMonth[month].compareTo(a.perMonth[month]));

  /// Group the counted farms (EO, county, sub-county…), biggest 5-month
  /// total first.
  List<ProjRow> breakdown(String Function(Farmer) keyOf, String Function(Farmer) labelOf) {
    final rows = <String, ProjRow>{};
    for (final pf in farms) {
      final k = keyOf(pf.farmer);
      final r = rows.putIfAbsent(k.toLowerCase(), () => ProjRow(k, labelOf(pf.farmer)));
      r.farms++;
      for (var i = 0; i < months.length; i++) {
        r.perMonth[i] += pf.perMonth[i];
      }
      if (pf.isDue) r.duePigs += pf.total;
    }
    return rows.values.toList()..sort((a, b) => b.total.compareTo(a.total));
  }

  /// The band (index into [PopulationTemplate.bands]) a farm's pigs in
  /// [month] were in at the count: 7 − months between count and ready.
  int bandIn(ProjFarm f, int month) => Projections.readyAge - (thisMonthIndex + month - f.visitedIndex);

  /// The month a band of this farm's count is ready.
  DateTime readyMonth(ProjFarm f, int band) {
    final i = f.visitedIndex + Projections.readyAge - band;
    return DateTime(i ~/ 12, i % 12 + 1);
  }

  /// Where [readyMonth] falls: -1 before the page, 0..4 on it, 5 after.
  int slotOf(ProjFarm f, int band) {
    final d = f.visitedIndex + Projections.readyAge - band - thisMonthIndex;
    return d < 0 ? -1 : (d > Projections.monthsAhead ? months.length : d);
  }

  static String bandLabel(int band) => PopulationTemplate.bands[band].$2;
}