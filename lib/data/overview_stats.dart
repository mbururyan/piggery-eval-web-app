import '../core/models/farmer.dart';
import '../core/models/visit.dart';
import '../core/services/analytics.dart';
import 'visit_answers.dart';
import 'visit_facts.dart';

/// The Overview's headline numbers for one date range (step 4a).
///
/// Why the web has its own instead of calling the phone's EoStats.compute:
/// that one only takes a whole Period, and the Overview also has a custom
/// calendar range. So the SAME rules are written out here for any range,
/// and test/overview_stats_test.dart checks that, for a Period, these
/// numbers equal the phone's exactly. If the phone's rules change, that
/// test fails: change this file to match.
///
/// Pure: no Firestore, no clock. The page passes in visits and farmers
/// already narrowed by the EO / county / sub-county filters.
class OverviewStats {
  const OverviewStats._({
    required this.visits,
    required this.previousVisits,
    required this.farmsVisited,
    required this.previousFarmsVisited,
    required this.previousNewFarmers,
    required this.avgSows,
    required this.previousAvgPigs,
    required this.previousAvgSows,
    required this.farmsRevisited,
    required this.avgScore,
    required this.previousAvgScore,
    required this.avgPigs,
    required this.pigFarms,
    required this.pigsCounted,
    required this.newFarmers,
    required this.questionsAnswered,
    required this.questionsTotal,
    required this.pfFarms,
    required this.overdue,
    required this.neverVisited,
  });

  /// Counting visits dated in the range, and in the comparison range.
  final int visits;
  final int previousVisits;

  /// Different farms visited, and how many of them more than once.
  final int farmsVisited;
  final int farmsRevisited;
  final int previousFarmsVisited;

  /// Mean visit score (legacy and unscored visits left out, never as 0),
  /// this range and the comparison range. Null with nothing scored.
  final int? avgScore;
  final int? previousAvgScore;

  /// The phone's rule: one herd per farm, from its LATEST visit in the
  /// range; average and total over the farms that have a count.
  final int? avgPigs;
  final int pigFarms;
  final int pigsCounted;

  /// The same, for sows (27 Nov: the tile switches Pigs | Sows), and both
  /// for the comparison range.
  final int? avgSows;
  final int? previousAvgPigs;
  final int? previousAvgSows;

  /// Farmers registered in the field (app, not imported) in the range.
  final int newFarmers;
  final int previousNewFarmers;

  /// Questions answered / asked across the 7 graded sections of the
  /// range's app visits (legacy visits were never asked).
  final int questionsAnswered;
  final int questionsTotal;

  /// Of [farmsVisited], how many have a PF number on file.
  final int pfFarms;

  /// Farmers (any date, not the range) whose last visit is older than the
  /// due rule, and farmers never visited at all (kept apart, as on the
  /// phone: until the paper visits are imported that's nearly everyone).
  final int overdue;
  final int neverVisited;

  /// 0–100, or null with no app visit in the range.
  int? get answeredPct => questionsTotal == 0 ? null : (100 * questionsAnswered / questionsTotal).round();

  int? get pfPct => farmsVisited == 0 ? null : (100 * pfFarms / farmsVisited).round();

  /// Up or down on the comparison, as a whole percent. Null when the
  /// comparison had none (a rise "from 0" has no percent).
  static int? changePct(int now, int? before) =>
      before == null || before == 0 ? null : (100 * (now - before) / before).round();

  int? get visitsChangePct => changePct(visits, previousVisits);
  int? get farmsChangePct => changePct(farmsVisited, previousFarmsVisited);
  int? get newFarmersChangePct => changePct(newFarmers, previousNewFarmers);

  /// Average score up or down, in percentage POINTS (71 % vs 68 % = +3).
  int? get scoreChangePts =>
      avgScore == null || previousAvgScore == null ? null : avgScore! - previousAvgScore!;

  /// [visits]: counting visits (any dates; the range picks its own),
  ///   already narrowed by the filters.
  /// [registered]: farmers to count as new, narrowed by the page (EO =
  ///   who registered them, and location).
  /// [farmers]: farmers for "due for a visit" (EO = assigned EO now).
  /// [farmerById]: EVERY farmer the user can see, to look up a visited
  ///   farm's PF even if it has since moved or been reassigned.
  static OverviewStats compute({
    required List<Visit> visits,
    required List<Farmer> registered,
    required List<Farmer> farmers,
    required Map<String, Farmer> farmerById,
    required DateRange range,
    required DateRange previous,
    required DateTime now,
    required int dueMonths,
  }) {
    // Newest first, so "the first one seen" is a farm's latest visit.
    final inRange = visits.where((v) => range.contains(v.visitDate)).toList()
      ..sort((a, b) => b.visitDate.compareTo(a.visitDate));
    final inPrevious = visits.where((v) => previous.contains(v.visitDate)).toList();

    int? mean(List<int> xs) => xs.isEmpty ? null : (xs.reduce((a, b) => a + b) / xs.length).round();

    // Sows from each farm's latest visit (with a Population section).
    // [newestFirst] must be sorted newest first.
    List<int> latestSows(List<Visit> newestFirst) {
      final seen = <String>{};
      final out = <int>[];
      for (final v in newestFirst) {
        if (!seen.add(v.farmerId)) continue;
        if (v.totalPigs == null) continue; // no Population section
        out.add(v.count('sows') ?? 0);
      }
      return out;
    }

    List<int> latestPigs(List<Visit> newestFirst) {
      final seen = <String>{};
      return [
        for (final v in newestFirst)
          if (seen.add(v.farmerId) && v.totalPigs != null) v.totalPigs!,
      ];
    }

    final prevNewestFirst = [...inPrevious]..sort((a, b) => b.visitDate.compareTo(a.visitDate));
    bool isNew(Farmer f, DateRange r) => f.source == 'app' && f.registeredAt != null && r.contains(f.registeredAt!);

    // Farms: visit counts, latest herd, PF.
    final perFarm = <String, int>{};
    final herd = <int>[];
    var pf = 0;
    for (final v in inRange) {
      final first = !perFarm.containsKey(v.farmerId);
      perFarm[v.farmerId] = (perFarm[v.farmerId] ?? 0) + 1;
      if (!first) continue;
      // Same sum as the phone: 8 age bands + sows + gilts + boars, only
      // when the visit has a Population section.
      final pigs = v.totalPigs;
      if (pigs != null) herd.add(pigs);
      // The PF on the farmer's record now (the office may have added it
      // since), else the one copied onto the visit.
      final hasPf = (farmerById[v.farmerId]?.pfNumber ?? v.pfNumber)?.trim().isNotEmpty ?? false;
      if (hasPf) pf++;
    }

    var answered = 0, total = 0;
    for (final v in inRange) {
      if (v.isLegacy) continue;
      final (a, t) = v.questionCount;
      answered += a;
      total += t;
    }

    // Due: the phone's DueVisitsService.split rule, counts only.
    final cutoff = DateTime(now.year, now.month - dueMonths, now.day);
    var overdue = 0, never = 0;
    for (final f in farmers) {
      final last = f.summary?.lastVisitDate;
      if (last == null) {
        never++;
      } else if (last.isBefore(cutoff)) {
        overdue++;
      }
    }

    return OverviewStats._(
      visits: inRange.length,
      previousVisits: inPrevious.length,
      farmsVisited: perFarm.length,
      farmsRevisited: perFarm.values.where((n) => n > 1).length,
      previousFarmsVisited: inPrevious.map((v) => v.farmerId).toSet().length,
      avgScore: mean(inRange.map((v) => v.scorePct).whereType<int>().toList()),
      previousAvgScore: mean(inPrevious.map((v) => v.scorePct).whereType<int>().toList()),
      avgPigs: mean(herd),
      pigFarms: herd.length,
      pigsCounted: herd.fold(0, (a, b) => a + b),
      avgSows: mean(latestSows(inRange)),
      previousAvgPigs: mean(latestPigs(prevNewestFirst)),
      previousAvgSows: mean(latestSows(prevNewestFirst)),
      newFarmers: registered.where((f) => isNew(f, range)).length,
      previousNewFarmers: registered.where((f) => isNew(f, previous)).length,
      questionsAnswered: answered,
      questionsTotal: total,
      pfFarms: pf,
      overdue: overdue,
      neverVisited: never,
    );
  }
}