import 'package:flutter/foundation.dart';

import '../constants/visit_template.dart';
import '../models/farmer.dart';
import '../models/visit.dart';
import '../utils/formatters.dart';

/// The four kinds of period, one dropdown each (Ryan, 26 Nov).
enum PeriodKind {
  week('Week'),
  month('Month'),
  quarter('Quarter'),
  year('Year');

  const PeriodKind(this.label);
  final String label;
}

/// One choice from a dropdown: a calendar week (Mon–Sun), month, quarter
/// or year, named by its first day. The one that contains today runs to
/// the end of today ("this month" on the 26th is 1–26 Nov); any earlier
/// one is the whole period.
@immutable
class Period {
  const Period(this.kind, this.start);

  final PeriodKind kind;

  /// Local midnight on the first day: a Monday, a 1st, 1 Jan/Apr/Jul/Oct.
  final DateTime start;

  /// The day after the period ends, whether or not it's over yet.
  DateTime get fullEnd => switch (kind) {
        PeriodKind.week => DateTime(start.year, start.month, start.day + 7),
        PeriodKind.month => DateTime(start.year, start.month + 1, 1),
        PeriodKind.quarter => DateTime(start.year, start.month + 3, 1),
        PeriodKind.year => DateTime(start.year + 1, 1, 1),
      };

  /// The period that contains [d].
  factory Period.containing(PeriodKind kind, DateTime d) => Period(
        kind,
        switch (kind) {
          PeriodKind.week => DateTime(d.year, d.month, d.day - (d.weekday - 1)),
          PeriodKind.month => DateTime(d.year, d.month, 1),
          PeriodKind.quarter => DateTime(d.year, ((d.month - 1) ~/ 3) * 3 + 1, 1),
          PeriodKind.year => DateTime(d.year, 1, 1),
        },
      );

  /// The one before this, of the same kind.
  Period get before => Period(
        kind,
        switch (kind) {
          PeriodKind.week => DateTime(start.year, start.month, start.day - 7),
          PeriodKind.month => DateTime(start.year, start.month - 1, 1),
          PeriodKind.quarter => DateTime(start.year, start.month - 3, 1),
          PeriodKind.year => DateTime(start.year - 1, 1, 1),
        },
      );

  bool isCurrent(DateTime now) => !now.isBefore(start) && now.isBefore(fullEnd);

  /// What the dropdown shows: "This week", "Last week", "Week 41";
  /// "This month", "October", "December 2025"; "Q4", "Q2 2025"; "2026".
  /// The year is added only when it isn't this year.
  String label(DateTime now) {
    final thisYear = start.year == now.year;
    switch (kind) {
      case PeriodKind.week:
        final current = Period.containing(PeriodKind.week, now);
        if (this == current) return 'This week';
        if (this == current.before) return 'Last week';
        final wk = Formatters.isoWeek(start);
        return Formatters.isoWeekYear(start) == Formatters.isoWeekYear(now)
            ? 'Week $wk'
            : 'Week $wk, ${Formatters.isoWeekYear(start)}';
      case PeriodKind.month:
        if (isCurrent(now)) return 'This month';
        final name = _monthNames[start.month - 1];
        return thisYear ? name : '$name ${start.year}';
      case PeriodKind.quarter:
        final q = 'Q${(start.month - 1) ~/ 3 + 1}';
        return thisYear ? q : '$q ${start.year}';
      case PeriodKind.year:
        return '${start.year}';
    }
  }

  /// The choices in one dropdown, newest first: 52 weeks, 24 months,
  /// 8 quarters, 2 years, which is everything back to the start of last
  /// year (where the admin's data starts) and a bit more for weeks.
  static List<Period> options(PeriodKind kind, DateTime now) {
    final count = switch (kind) {
      PeriodKind.week => 52,
      PeriodKind.month => 24,
      PeriodKind.quarter => 8,
      PeriodKind.year => 2,
    };
    final out = <Period>[Period.containing(kind, now)];
    while (out.length < count) {
      out.add(out.last.before);
    }
    return out;
  }

  @override
  bool operator ==(Object other) =>
      other is Period && other.kind == kind && other.start == start;

  @override
  int get hashCode => Object.hash(kind, start);
}

const _monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// From [start] (inclusive) to [end] (exclusive), both local midnights.
class DateRange {
  const DateRange(this.start, this.end);
  final DateTime start;
  final DateTime end;

  bool contains(DateTime d) => !d.isBefore(start) && d.isBefore(end);
}

/// One bar on the visits chart.
class Bucket {
  const Bucket(this.label, this.count, {this.current = false});
  final String label;
  final int count;

  /// The week overlaps the selected period, so it's drawn darker: the
  /// chart always shows eight weeks, and this marks which of them the
  /// number cards are about.
  final bool current;
}

/// A question that often gets an answer that isn't good.
class WeakQuestion {
  const WeakQuestion(this.label, this.section, this.bad, this.answered);
  final String label;
  final VisitSection section;
  final int bad;
  final int answered;

  double get share => bad / answered;
}

/// One EO's numbers for the admin's "By EO" card (26 Nov).
class EoRow {
  EoRow(this.uid, this.name);
  final String uid;
  final String name;
  int visits = 0;
  final Set<String> farms = {};
  final List<int> scores = [];

  /// The mean of their scored visits; paper visits have no score and are
  /// left out, so they can't drag an EO's average towards 0.
  int? get avgScore =>
      scores.isEmpty ? null : (scores.reduce((a, b) => a + b) / scores.length).round();
}

/// One county or sub-county's herd, for "Herd by area". Mutable only
/// while [EoStats.herdByArea] adds farms into it.
class AreaHerd {
  AreaHerd(this.name);
  final String name;
  int pigs = 0;
  int sows = 0;

  /// Farms with a count, so "312 pigs" can be read as 3 farms or 30.
  int farms = 0;
}

const _mon = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// [d] moved by [n] calendar months, with the day held where it can be:
/// 31 Mar minus a month is 28 Feb, not 3 Mar (what DateTime would do).
DateTime addMonths(DateTime d, int n) {
  final first = DateTime(d.year, d.month + n, 1);
  final lastDay = DateTime(first.year, first.month + 1, 0).day;
  return DateTime(first.year, first.month, d.day > lastDay ? lastDay : d.day);
}

/// The EO's own numbers for one period. Worked out on the phone from the
/// cached visits and farmers, so it works offline and costs no reads
/// beyond what the Visits and Farmers tabs already listen to.
///
/// Pure: no Firestore, no clock. [now] comes in as an argument so the
/// numbers can be checked by hand for any date.
class EoStats {
  EoStats._({
    required this.now,
    required this.period,
    required this.range,
    required this.previous,
    required this.visits,
    required this.previousVisits,
    required this.drafts,
    required this.newFarmers,
    required this.avgPigs,
    required this.pigFarms,
    required this.avgScore,
    required this.buckets,
    required this.ratings,
    required this.subcounties,
    required this.sections,
    required this.weakQuestions,
  });

  /// When these numbers were worked out: "this week" and "last week"
  /// are named relative to it.
  final DateTime now;
  final Period period;
  final DateRange range;

  /// The same stretch of the period before: 1–24 Oct against 1–24 Nov,
  /// so a month that's only three weeks old isn't compared with a full
  /// one and always looks worse.
  final DateRange previous;

  /// Submitted visits dated in [range]. Drafts aren't visits yet.
  final int visits;
  final int previousVisits;

  /// Drafts waiting, any date: a draft from last month still needs
  /// submitting, so this ignores the period.
  final int drafts;

  /// Farmers this EO registered in the field during [range].
  final int newFarmers;

  /// Average pigs per farm (age bands + sows + gilts + boars) over the
  /// farms visited in [range], or null with none. Replaced "Farmers
  /// visited" on 24 Nov (Ryan).
  final int? avgPigs;

  /// How many farms [avgPigs] averages over: different farms, so a farm
  /// visited twice in the month is counted once, from its latest visit.
  final int pigFarms;

  /// The mean of each visit's score, or null with no scored visit.
  final int? avgScore;

  /// One bar per week for the last [chartWeeks] weeks, oldest first.
  /// NOT tied to the period pills (Ryan, 24 Nov): the same eight weeks
  /// whatever's selected, so the trend is always there to glance at.
  final List<Bucket> buckets;

  /// How many visits landed in each rating band.
  final Map<Rating, int> ratings;

  /// Visits per sub-county, most first. The sub-county is the copy saved
  /// on the visit, so a farmer who moves later doesn't rewrite history.
  final List<(String name, int count)> subcounties;

  /// Each scored section's combined score over [range], weakest first.
  /// Sections nobody answered are left out rather than shown as 0 %.
  final List<(VisitSection section, Score score)> sections;

  /// Up to three questions most often answered badly.
  final List<WeakQuestion> weakQuestions;

  /// "vs Oct", "vs last week", "vs Q3", "vs 2025": what the visits card
  /// compares against. The year is added when it differs from the one
  /// being looked at ("vs Dec 2025" for January).
  String get comparedTo {
    final prev = period.before;
    switch (period.kind) {
      case PeriodKind.week:
        final label = prev.label(now);
        // "vs Last week" reads oddly mid-sentence; lower-case those two.
        return 'vs ${label.startsWith('Last') || label.startsWith('This') ? label.toLowerCase() : label}';
      case PeriodKind.month:
        final m = _mon[prev.start.month - 1];
        return prev.start.year == period.start.year ? 'vs $m' : 'vs $m ${prev.start.year}';
      case PeriodKind.quarter:
        final q = 'Q${(prev.start.month - 1) ~/ 3 + 1}';
        return prev.start.year == period.start.year ? 'vs $q' : 'vs $q ${prev.start.year}';
      case PeriodKind.year:
        return 'vs ${prev.start.year}';
    }
  }

  /// The dates under the dropdowns: "Week 47 · 16–21 Nov 2026" (weeks shown
  /// Mon–Sat, FCL's working week), "1–26 Nov 2026", "1 Oct – 26 Nov 2026".
  String get rangeLabel => rangeText(period, now);

  /// The same text for any period, for the dates under each choice in the
  /// dropdown's list.
  static String rangeText(Period period, DateTime now) {
    final range = rangeOf(period, now);
    final s = range.start;
    if (period.kind == PeriodKind.week) {
      // Saturday, or today if the week isn't that far yet.
      final sat = DateTime(s.year, s.month, s.day + 5);
      final last = range.end.subtract(const Duration(days: 1));
      final e = last.isBefore(sat) ? last : sat;
      final days = s.month == e.month
          ? '${s.day}–${e.day} ${_mon[e.month - 1]}'
          : '${s.day} ${_mon[s.month - 1]} – ${e.day} ${_mon[e.month - 1]}';
      return 'Week ${Formatters.isoWeek(s)} · $days ${e.year}';
    }
    final e = range.end.subtract(const Duration(days: 1));
    final sameMonth = s.month == e.month && s.year == e.year;
    return sameMonth
        ? '${s.day}–${e.day} ${_mon[e.month - 1]} ${e.year}'
        : '${s.day} ${_mon[s.month - 1]} – ${e.day} ${_mon[e.month - 1]} ${e.year}';
  }

  /// How many weeks the visits chart shows (Ryan, 24 Nov: last 8).
  static const chartWeeks = 8;

  /// A question needs this many answers before it can be called weak:
  /// with one visit, a single "No" would top the list at 100 %.
  static const minAnswers = 3;

  /// The current period runs to the end of today; a past one is whole.
  /// (Last week ends Sunday night, so a Sunday visit still counts.)
  static DateRange rangeOf(Period p, DateTime now) {
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final end = p.fullEnd.isAfter(tomorrow) ? tomorrow : p.fullEnd;
    return DateRange(p.start, end);
  }

  /// The period before, cut to the same length: 1–26 Oct against 1–26
  /// Nov while November is running, all of October against all of
  /// November once it's over. Never a part period against a whole one.
  static DateRange previousOf(Period p, DateRange r) {
    final prev = p.before;
    final full = r.end == p.fullEnd;
    if (full) return DateRange(prev.start, prev.fullEnd);
    final DateTime end = switch (p.kind) {
      PeriodKind.week => DateTime(r.end.year, r.end.month, r.end.day - 7),
      PeriodKind.month => addMonths(r.end, -1),
      PeriodKind.quarter => addMonths(r.end, -3),
      PeriodKind.year => addMonths(r.end, -12),
    };
    return DateRange(prev.start, end);
  }

  /// [registeredBy]: whose registrations count as "New farmers": the
  /// EO's own uid, the filtered EO for an admin, or null for an admin
  /// looking at all EOs (anyone's registrations count).
  static EoStats compute({
    required List<Visit> visits,
    required List<Farmer> farmers,
    required String? registeredBy,
    required Period period,
    required DateTime now,
  }) {
    final range = rangeOf(period, now);
    final previous = previousOf(period, range);

    final submitted = visits.where((v) => !v.isDraft).toList();
    final inRange = submitted.where((v) => range.contains(v.visitDate)).toList();

    // Scores: worked out from the answers each time, the same way the
    // visit cards do, so the tab and the cards never disagree.
    final pcts = inRange.map((v) => v.score.pct).whereType<int>().toList();
    final ratings = {for (final r in Rating.values) r: 0};
    for (final p in pcts) {
      ratings[Rating.of(p)!] = ratings[Rating.of(p)!]! + 1;
    }

    // One herd per farm: its latest visit in the period. inRange is
    // newest first (myVisits sorts it), so the first one seen wins.
    final seen = <String>{};
    final herd = <int>[];
    for (final v in inRange) {
      if (!seen.add(v.farmerId)) continue;
      final pop = v.section(VisitSection.population);
      if (pop == null) continue;
      herd.add(PopulationTemplate.allKeys
          .fold<int>(0, (n, k) => n + ((pop[k] as num?)?.toInt() ?? 0)));
    }

    final places = <String, int>{};
    for (final v in inRange) {
      final s = v.subcounty?.trim() ?? '';
      final key = s.isEmpty ? 'Not recorded' : s;
      places[key] = (places[key] ?? 0) + 1;
    }
    final subcounties = places.entries.map((e) => (e.key, e.value)).toList()
      ..sort((a, b) => b.$2.compareTo(a.$2));

    final sections = <(VisitSection, Score)>[
      for (final s in VisitSection.values)
        if (inRange
                .map((v) => v.scoreOf(s))
                .whereType<Score>()
                .fold(const Score(0, 0), (a, b) => a + b)
            case final total when total.of > 0)
          (s, total),
    ]..sort((a, b) => a.$2.pct!.compareTo(b.$2.pct!));

    return EoStats._(
      now: now,
      period: period,
      range: range,
      previous: previous,
      visits: inRange.length,
      previousVisits: submitted.where((v) => previous.contains(v.visitDate)).length,
      drafts: visits.where((v) => v.isDraft).length,
      newFarmers: farmers
          .where((f) =>
              f.source == 'app' &&
              (registeredBy == null || f.createdBy == registeredBy) &&
              f.registeredAt != null &&
              range.contains(f.registeredAt!))
          .length,
      avgPigs: herd.isEmpty ? null : (herd.reduce((a, b) => a + b) / herd.length).round(),
      pigFarms: herd.length,
      avgScore: pcts.isEmpty ? null : (pcts.reduce((a, b) => a + b) / pcts.length).round(),
      // Anchored on the period's last day, not today: pick October and the
      // chart shows the 8 weeks up to the end of October.
      buckets: _lastWeeks(submitted, range.end.subtract(const Duration(days: 1)), range),
      ratings: ratings,
      subcounties: subcounties,
      sections: sections,
      weakQuestions: findWeakQuestions(inRange),
    );
  }

  /// The visits chart: the week containing [anchor] and the seven before
  /// it, Mon–Sun each (a Sunday visit counts in its week). Always eight
  /// bars, so the chart is the same size on day one and after two years.
  static List<Bucket> _lastWeeks(List<Visit> submitted, DateTime anchor, DateRange selected) {
    final thisMonday = DateTime(anchor.year, anchor.month, anchor.day - (anchor.weekday - 1));
    final out = <Bucket>[];
    for (var i = chartWeeks - 1; i >= 0; i--) {
      final start = DateTime(thisMonday.year, thisMonday.month, thisMonday.day - 7 * i);
      final week = DateRange(start, DateTime(start.year, start.month, start.day + 7));
      out.add(Bucket(
        // Number only: eight "Wk 48"s don't fit under narrow bars; the
        // card's caption says they're week numbers.
        '${Formatters.isoWeek(start)}',
        submitted.where((v) => week.contains(v.visitDate)).length,
        current: week.start.isBefore(selected.end) && selected.start.isBefore(week.end),
      ));
    }
    return out;
  }

  /// Every scored question, counted across [visits]: how often it was
  /// answered, and how often the answer wasn't the good one. Amber
  /// answers (housing "Fair") count as not good, same as in the score.
  @visibleForTesting
  static List<WeakQuestion> findWeakQuestions(List<Visit> visits) {
    final found = <WeakQuestion>[];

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
        found.add(WeakQuestion(row.label, s, bad, answered));
      }
    }

    // Production: "not good" = missed the target that visit carried.
    for (final k in ProductionTemplate.kpis.where((k) => k.hasTarget)) {
      var answered = 0, bad = 0;
      for (final v in visits) {
        final value = v.section(VisitSection.production)?[k.id];
        final meets = k.meets(value is num ? value : null, v.targets[k.id]);
        if (meets == null) continue;
        answered++;
        if (!meets) bad++;
      }
      found.add(WeakQuestion(k.short, VisitSection.production, bad, answered));
    }

    // Breeding: only the scored yes/no rows; synchronisation and AI are
    // practices, not failings, so they never show as weak.
    for (final (id, label, scored) in BreedingTemplate.yesNoRows) {
      if (!scored) continue;
      var answered = 0, bad = 0;
      for (final v in visits) {
        final value = v.section(VisitSection.breeding)?[id];
        if (value is! bool) continue;
        answered++;
        if (!value) bad++;
      }
      found.add(WeakQuestion(label, VisitSection.breeding, bad, answered));
    }

    final ranked = found.where((q) => q.answered >= minAnswers && q.bad > 0).toList()
      ..sort((a, b) {
        final byShare = b.share.compareTo(a.share);
        return byShare != 0 ? byShare : b.bad.compareTo(a.bad);
      });
    return ranked.take(3).toList();
  }

  /// Pigs and sows added up per county or sub-county, from each farm's
  /// latest count, biggest herd first. Like [topFarms], not tied to the
  /// period. Uses the farmer's location as it is NOW (where the herd is
  /// today), not the copy saved on an old visit.
  ///
  /// Farms with no count yet are left out entirely, so an area full of
  /// never-visited farmers doesn't show as a long row of zeros.
  /// How many areas get a row in "Herd by area" (Ryan, 24 Nov).
  static const subcountyRows = 5;
  static const countyRows = 3;

  static List<AreaHerd> herdByArea(List<Farmer> farmers, {required bool bySubcounty}) {
    final areas = <String, AreaHerd>{};
    for (final f in farmers) {
      final pigs = f.summary?.totalPigs;
      if (pigs == null) continue;
      final raw = (bySubcounty ? f.location.subcounty : f.location.county).trim();
      final name = raw.isEmpty ? 'No location' : raw;
      final a = areas[name] ?? AreaHerd(name);
      a.pigs += pigs;
      a.sows += f.summary?.sows ?? 0;
      a.farms++;
      areas[name] = a;
    }
    return areas.values.toList()..sort((a, b) => b.pigs.compareTo(a.pigs));
  }

  /// Per-EO numbers for [range], most visits first (admins, 26 Nov).
  /// [eos] are everyone who should have a row even with no visits, as
  /// (uid, name): a zero is exactly what a manager needs to see.
  static List<EoRow> byEo(
    List<Visit> visits,
    DateRange range, {
    required List<(String, String)> eos,
  }) {
    final rows = {for (final (uid, name) in eos) uid: EoRow(uid, name)};
    for (final v in visits) {
      if (v.isDraft || !range.contains(v.visitDate)) continue;
      // Someone not in [eos] (an admin, a deactivated EO) still gets a
      // row, named as the visit names them.
      final r = rows.putIfAbsent(v.eoUid, () => EoRow(v.eoUid, v.eoName));
      r.visits++;
      r.farms.add(v.farmerId);
      final pct = v.score.pct;
      if (pct != null) r.scores.add(pct);
    }
    return rows.values.toList()
      ..sort((a, b) {
        final byVisits = b.visits.compareTo(a.visits);
        return byVisits != 0 ? byVisits : a.name.compareTo(b.name);
      });
  }

  /// The biggest farms by their latest count, whoever visited (top 10,
  /// Ryan 24 Nov). Not tied
  /// to the period: a herd is a herd whether it was counted this month
  /// or in July.
  static List<(Farmer, int)> topFarms(List<Farmer> farmers, {required bool bySows, int take = 10}) {
    final rows = [
      for (final f in farmers)
        if ((bySows ? f.summary?.sows : f.summary?.totalPigs) case final n? when n > 0) (f, n),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    return rows.take(take).toList();
  }
}