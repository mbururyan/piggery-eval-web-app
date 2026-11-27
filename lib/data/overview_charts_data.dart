import '../core/constants/visit_template.dart';
import '../core/models/farmer.dart';
import '../core/models/visit.dart';
import '../core/services/analytics.dart';
import '../core/utils/formatters.dart';
import 'visit_answers.dart';
import 'visit_facts.dart';

/// The numbers behind the Overview's charts (step 4b: Activity and
/// Quality). Pure, like OverviewStats; the rules that the phone also has
/// (weekly bars, ratings, section scores, weak questions) are written out
/// the same way, and test/overview_stats_test.dart checks they match.

/// One week on the trend chart.
class WeekBar {
  const WeekBar({required this.start, required this.visits, required this.avgScore, required this.inPeriod});

  /// The Monday.
  final DateTime start;
  final int visits;

  /// Mean score of the week's scored visits, or null.
  final int? avgScore;

  /// Overlaps the selected period: drawn darker (the phone's rule).
  final bool inPeriod;

  int get isoWeek => Formatters.isoWeek(start);
}

/// A question often answered badly (the phone's WeakQuestion, but the
/// web shows more of them).
class WeakRow {
  const WeakRow(this.label, this.section, this.bad, this.answered);
  final String label;
  final VisitSection section;
  final int bad;
  final int answered;
  int get pct => (100 * bad / answered).round();
}

class OverviewCharts {
  const OverviewCharts._({
    required this.weeks,
    required this.weekdays,
    required this.ratings,
    required this.sections,
    required this.weak,
    required this.fill,
    required this.followUp,
    required this.bands,
    required this.stock,
    required this.herdFarms,
    required this.sizes,
    required this.breeds,
  });

  /// The last [EoStats.chartWeeks] weeks up to the period's last day,
  /// oldest first. Not narrowed to the period: the trend is always there.
  final List<WeekBar> weeks;

  /// Visits in the period by day, Monday first (7 numbers).
  final List<int> weekdays;

  /// Scored visits in the period per rating band.
  final Map<Rating, int> ratings;

  /// Each scored section's combined score in the period, weakest first.
  final List<(VisitSection, Score)> sections;

  /// Questions most often answered badly, worst first (up to [weakTake]).
  final List<WeakRow> weak;

  /// Graded sections of the period's app visits: filled / part / skipped.
  final Map<SectionFill, int> fill;

  /// Last visit's recommendations as reviewed on the next visit, in the
  /// period: 'done' / 'partly' / 'not_done' → how many.
  final Map<String, int> followUp;

  // ── Herd (4c): each farm counted once, from its LATEST visit in the
  // period (the phone's rule for "average pigs per farm").

  /// Pigs per age band, in PopulationTemplate.bands order (0–1 … 7+).
  final List<int> bands;

  /// Sows, gilts, boars, in PopulationTemplate.stock order.
  final List<int> stock;

  /// Farms whose latest visit in the period has a Population section.
  final int herdFarms;

  /// Farms by herd size, in [sizeBands] order.
  final List<int> sizes;

  /// Main breed per farm, most common first ("Other" breeds by the name
  /// the EO typed are folded into "Other").
  final List<(String, int)> breeds;

  /// Herd-size groups (27 Nov, a starting point): smallholders up to 20
  /// pigs, then 21–50, 51–100, over 100. One place to change.
  static const sizeBands = <(String label, int max)>[
    ('No pigs', 0),
    ('1–20 pigs', 20),
    ('21–50 pigs', 50),
    ('51–100 pigs', 100),
    ('Over 100 pigs', 1 << 30),
  ];

  static const weakTake = 8;

  /// [visits]: the Overview's counting visits for its whole window,
  /// already narrowed by the filters. [range]: the selected period.
  static OverviewCharts compute({required List<Visit> visits, required DateRange range}) {
    final inRange = visits.where((v) => range.contains(v.visitDate)).toList();

    // ── weeks (the phone's _lastWeeks, plus each week's average score)
    final anchor = range.end.subtract(const Duration(days: 1));
    final thisMonday = DateTime(anchor.year, anchor.month, anchor.day - (anchor.weekday - 1));
    final weeks = <WeekBar>[];
    for (var i = EoStats.chartWeeks - 1; i >= 0; i--) {
      final start = DateTime(thisMonday.year, thisMonday.month, thisMonday.day - 7 * i);
      final week = DateRange(start, DateTime(start.year, start.month, start.day + 7));
      final inWeek = visits.where((v) => week.contains(v.visitDate)).toList();
      weeks.add(WeekBar(
        start: start,
        visits: inWeek.length,
        avgScore: _mean(inWeek.map((v) => v.scorePct).whereType<int>()),
        inPeriod: week.start.isBefore(range.end) && range.start.isBefore(week.end),
      ));
    }

    // ── weekdays
    final weekdays = List<int>.filled(7, 0);
    for (final v in inRange) {
      weekdays[v.visitDate.weekday - 1]++;
    }

    // ── ratings (scored visits only; legacy never scored)
    final ratings = {for (final r in Rating.values) r: 0};
    for (final v in inRange) {
      final r = Rating.of(v.scorePct);
      if (r != null) ratings[r] = ratings[r]! + 1;
    }

    // ── sections (the phone's rule: combined score, unanswered left out)
    final sections = <(VisitSection, Score)>[
      for (final s in VisitSection.values)
        if (inRange.map((v) => v.scoreOf(s)).whereType<Score>().fold(const Score(0, 0), (a, b) => a + b)
            case final total when total.of > 0)
          (s, total),
    ]..sort((a, b) => a.$2.pct!.compareTo(b.$2.pct!));

    // ── completeness
    final fill = {for (final f in SectionFill.values) f: 0};
    for (final v in inRange) {
      if (v.isLegacy) continue;
      for (final s in gradedSections) {
        fill[v.fillOf(s)] = fill[v.fillOf(s)]! + 1;
      }
    }

    // ── follow-through on last visit's advice
    final followUp = {'done': 0, 'partly': 0, 'not_done': 0};
    for (final v in inRange) {
      for (final r in v.lastRecsReview) {
        if (followUp.containsKey(r.outcome)) followUp[r.outcome!] = followUp[r.outcome]! + 1;
      }
    }

    // ── herd: latest visit per farm in the period, newest first
    final newestFirst = [...inRange]..sort((a, b) => b.visitDate.compareTo(a.visitDate));
    final seen = <String>{};
    final bands = List<int>.filled(PopulationTemplate.bands.length, 0);
    final stock = List<int>.filled(PopulationTemplate.stock.length, 0);
    final sizes = List<int>.filled(sizeBands.length, 0);
    var herdFarms = 0;
    for (final v in newestFirst) {
      if (!seen.add(v.farmerId)) continue;
      final total = v.totalPigs;
      if (total == null) continue; // latest visit has no Population
      herdFarms++;
      for (final (i, (key, _)) in PopulationTemplate.bands.indexed) {
        bands[i] += v.count(key) ?? 0;
      }
      for (final (i, (key, _)) in PopulationTemplate.stock.indexed) {
        stock[i] += v.count(key) ?? 0;
      }
      sizes[sizeBands.indexWhere((b) => total <= b.$2)]++;
    }

    // Breeds: also the latest visit per farm, but the latest one that HAS
    // a breed (Breeding is optional, so a later visit may have skipped it).
    final breedSeen = <String>{};
    final breedCount = <String, int>{};
    for (final v in newestFirst) {
      final b = v.section(VisitSection.breeding)?['breed'];
      if (b is! String || b.isEmpty || !breedSeen.add(v.farmerId)) continue;
      breedCount[b] = (breedCount[b] ?? 0) + 1;
    }
    final breeds = breedCount.entries.map((e) => (e.key, e.value)).toList()
      ..sort((a, b) => b.$2.compareTo(a.$2));

    return OverviewCharts._(
      bands: bands,
      stock: stock,
      herdFarms: herdFarms,
      sizes: sizes,
      breeds: breeds,
      weeks: weeks,
      weekdays: weekdays,
      ratings: ratings,
      sections: sections,
      weak: weakQuestions(inRange, take: weakTake),
      fill: fill,
      followUp: followUp,
    );
  }

  static int? _mean(Iterable<int> xs) {
    final l = xs.toList();
    return l.isEmpty ? null : (l.reduce((a, b) => a + b) / l.length).round();
  }

  /// The phone's findWeakQuestions, written out so the web can show more
  /// than three. Same counting: an amber answer isn't good; production
  /// "bad" = missed the target that visit carried; only scored breeding
  /// rows; at least [EoStats.minAnswers] answers to qualify.
  static List<WeakRow> weakQuestions(List<Visit> visits, {required int take}) {
    final found = <WeakRow>[];

    for (final s in VisitSection.values) {
      final t = VisitTemplates.checklistFor(s);
      if (t == null) continue;
      for (final row in t.rows) {
        var answered = 0, bad = 0;
        for (final v in visits) {
          final o = t.optionFor(row, v.section(s)?[row.id]);
          if (o == null) continue;
          answered++;
          if (o.tone != Tone.good) bad++;
        }
        found.add(WeakRow(row.label, s, bad, answered));
      }
    }

    for (final k in ProductionTemplate.kpis.where((k) => k.hasTarget)) {
      var answered = 0, bad = 0;
      for (final v in visits) {
        final value = v.section(VisitSection.production)?[k.id];
        final meets = k.meets(value is num ? value : null, v.targets[k.id]);
        if (meets == null) continue;
        answered++;
        if (!meets) bad++;
      }
      found.add(WeakRow(k.short, VisitSection.production, bad, answered));
    }

    for (final (id, label, scored) in BreedingTemplate.yesNoRows) {
      if (!scored) continue;
      var answered = 0, bad = 0;
      for (final v in visits) {
        final value = v.section(VisitSection.breeding)?[id];
        if (value is! bool) continue;
        answered++;
        if (!value) bad++;
      }
      found.add(WeakRow(label, VisitSection.breeding, bad, answered));
    }

    final ranked = found.where((q) => q.answered >= EoStats.minAnswers && q.bad > 0).toList()
      ..sort((a, b) {
        final byShare = (b.bad / b.answered).compareTo(a.bad / a.answered);
        return byShare != 0 ? byShare : b.bad.compareTo(a.bad);
      });
    return ranked.take(take).toList();
  }
}

/// Pigs and sows per EO, from each farm's latest count (any date), like
/// the phone's herdByArea but grouped by the farmer's CURRENT assigned EO
/// (whose farms these are now). Unassigned farmers are a row of their own.
/// Biggest herd first by [bySows] ? sows : pigs.
List<AreaHerd> herdByEo(List<Farmer> farmers, {required bool bySows}) {
  final rows = <String, AreaHerd>{};
  for (final f in farmers) {
    final pigs = f.summary?.totalPigs;
    if (pigs == null) continue; // never counted: not a row of zeros
    final name = f.assignedEoName.trim().isEmpty ? 'Unassigned' : f.assignedEoName.trim();
    final r = rows.putIfAbsent(name, () => AreaHerd(name));
    r.pigs += pigs;
    r.sows += f.summary?.sows ?? 0;
    r.farms++;
  }
  return sortHerd(rows.values.toList(), bySows: bySows);
}

/// Biggest first, by sows or pigs; ties by name so the order is stable.
List<AreaHerd> sortHerd(List<AreaHerd> rows, {required bool bySows}) => rows
  ..sort((a, b) {
    final c = bySows ? b.sows.compareTo(a.sows) : b.pigs.compareTo(a.pigs);
    return c != 0 ? c : a.name.compareTo(b.name);
  });