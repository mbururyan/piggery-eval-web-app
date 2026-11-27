// The Overview's numbers (lib/data/overview_stats.dart) against the
// PHONE's own (lib/core/services/analytics.dart, EoStats.compute).
//
// The web writes the rules out again because it also needs custom date
// ranges, which the phone's function can't take. This test is the
// guarantee that, for the same period and the same visits, the web and
// the phone show the same numbers. If it fails after copying a new
// analytics.dart from the phone, the phone's rules changed: update
// overview_stats.dart to match, don't edit the test to pass.

import 'package:flutter_test/flutter_test.dart';
import 'package:piggery_web/core/constants/visit_template.dart';
import 'package:piggery_web/core/models/farmer.dart';
import 'package:piggery_web/core/models/visit.dart';
import 'package:piggery_web/core/services/analytics.dart';
import 'package:piggery_web/data/overview_charts_data.dart';
import 'package:piggery_web/data/overview_data.dart';
import 'package:piggery_web/data/overview_stats.dart';
import 'package:piggery_web/data/practices_data.dart';
import 'package:piggery_web/data/visit_answers.dart';

int _n = 0;

/// A submitted visit on [day] to [farm], with a herd and some answers.
Visit visit(DateTime day, String farm, {int sows = 0, int piglets = 0, bool? footBath, bool? wheelDip, String? pf}) =>
    Visit(
      id: 'v${_n++}',
      farmerId: farm,
      farmerName: 'Farm $farm',
      pfNumber: pf,
      eoUid: 'eo1',
      eoName: 'Test EO',
      visitDate: day,
      status: 'submitted',
      targets: defaultTargets,
      data: {
        'population': {
          for (final k in PopulationTemplate.allKeys) k: 0,
          'sows': sows,
          'm0_1': piglets,
        },
        if (footBath != null || wheelDip != null)
          'biosecurity': {
            if (footBath != null) 'foot_bath': footBath,
            if (wheelDip != null) 'wheel_dip': wheelDip,
          },
      },
    );

Farmer farmer(String id, {DateTime? registered, DateTime? lastVisit, String source = 'app', String? pf}) => Farmer(
      id: id,
      pfNumber: pf,
      status: 'active',
      name: 'Farm $id',
      mobile: '0700000000',
      location: const FarmerLocation(county: 'Kiambu', subcounty: 'Ruiru'),
      assignedEoUid: 'eo1',
      assignedEoName: 'Test EO',
      source: source,
      createdBy: 'eo1',
      registeredAt: registered,
      summary: lastVisit == null ? null : FarmerSummary(lastVisitDate: lastVisit),
    );

void main() {
  final now = DateTime(2026, 11, 27, 10);

  // October and November, several farms, one visited twice, mixed scores.
  final visits = [
    visit(DateTime(2026, 11, 3), 'a', sows: 10, piglets: 20, footBath: true, wheelDip: true, pf: 'PF1'),
    visit(DateTime(2026, 11, 20), 'a', sows: 12, piglets: 30, footBath: true, wheelDip: false), // latest for a
    visit(DateTime(2026, 11, 10), 'b', sows: 4, piglets: 8, footBath: false, wheelDip: false),
    visit(DateTime(2026, 11, 26), 'c', sows: 6, piglets: 0), // no answers: unscored
    visit(DateTime(2026, 10, 5), 'a', sows: 9, piglets: 15, footBath: true, wheelDip: true),
    visit(DateTime(2026, 10, 20), 'd', sows: 3, piglets: 5, footBath: false, wheelDip: true),
    visit(DateTime(2026, 10, 28), 'e', sows: 2, piglets: 2), // after the 27th: outside the "same stretch"
  ];
  final farmers = [
    farmer('a', registered: DateTime(2026, 11, 2), lastVisit: DateTime(2026, 11, 20), pf: 'PF1'),
    farmer('b', registered: DateTime(2026, 10, 2), lastVisit: DateTime(2026, 11, 10)),
    farmer('c', registered: DateTime(2026, 11, 25), lastVisit: DateTime(2026, 11, 26)),
    farmer('d', lastVisit: DateTime(2026, 5, 1)), // overdue (over 4 months)
    farmer('e', source: 'legacy', registered: DateTime(2026, 11, 5)), // imported: not "new", never visited
  ];

  OverviewStats web(Period p) {
    final range = EoStats.rangeOf(p, now);
    return OverviewStats.compute(
      visits: visits,
      registered: farmers,
      farmers: farmers,
      farmerById: {for (final f in farmers) f.id: f},
      range: range,
      previous: EoStats.previousOf(p, range),
      now: now,
      dueMonths: 4,
    );
  }

  EoStats phone(Period p) => EoStats.compute(
        visits: visits,
        farmers: farmers,
        registeredBy: null,
        period: p,
        now: now,
      );

  for (final kind in PeriodKind.values) {
    for (final p in [Period.containing(kind, now), Period.containing(kind, now).before]) {
      test('same numbers as the phone: ${kind.label} starting ${p.start.toIso8601String().substring(0, 10)}', () {
        final w = web(p);
        final ph = phone(p);
        expect(w.visits, ph.visits, reason: 'visits');
        expect(w.previousVisits, ph.previousVisits, reason: 'visits in the comparison');
        expect(w.avgScore, ph.avgScore, reason: 'average score');
        expect(w.avgPigs, ph.avgPigs, reason: 'average pigs per farm');
        expect(w.pigFarms, ph.pigFarms, reason: 'farms with a herd count');
        expect(w.newFarmers, ph.newFarmers, reason: 'new farmers');

        // 4b charts: the phone's weekly bars, rating bands, section scores
        // and top-3 weak questions.
        final c = OverviewCharts.compute(visits: visits, range: EoStats.rangeOf(p, now));
        expect([for (final wk in c.weeks) wk.visits], [for (final b in ph.buckets) b.count], reason: 'weekly bars');
        expect([for (final wk in c.weeks) wk.inPeriod], [for (final b in ph.buckets) b.current], reason: 'darker weeks');
        expect(c.ratings, ph.ratings, reason: 'rating bands');
        expect([for (final (s, sc) in c.sections) '${s.key} $sc'], [for (final (s, sc) in ph.sections) '${s.key} $sc'],
            reason: 'section scores');
        expect([for (final q in c.weak.take(3)) '${q.label} ${q.bad}/${q.answered}'],
            [for (final q in ph.weakQuestions) '${q.label} ${q.bad}/${q.answered}'],
            reason: 'weak questions');
      });
    }
  }

  test('this month, worked out by hand', () {
    final s = web(Period.containing(PeriodKind.month, now));
    expect(s.visits, 4); // a twice, b, c
    expect(s.previousVisits, 2); // 5 Oct and 20 Oct; 28 Oct is past the 27th
    expect(s.farmsVisited, 3);
    expect(s.farmsRevisited, 1); // a
    // Herds from each farm's LATEST visit: a 42 (20 Nov), b 12, c 6.
    expect(s.pigsCounted, 60);
    expect(s.avgPigs, 20);
    // Scores: a 3 Nov 2/2 = 100, a 20 Nov 1/2 = 50, b 0/2 = 0, c unscored.
    expect(s.avgScore, 50);
    expect(s.newFarmers, 2); // a and c; e is legacy, b is October
    expect(s.pfFarms, 1); // only a has a PF
    expect(s.overdue, 1); // d
    expect(s.neverVisited, 1); // e
    // The four tiles' extras (27 Nov): sows per farm, and the comparison
    // (1–27 Oct: a on 5 Oct, d on 20 Oct; b registered 2 Oct).
    expect(s.avgSows, 7); // (12 + 4 + 6) / 3
    expect(s.previousFarmsVisited, 2);
    expect(s.previousAvgPigs, 16); // (24 + 8) / 2
    expect(s.previousAvgSows, 6); // (9 + 3) / 2
    expect(s.previousNewFarmers, 1);
    expect(s.farmsChangePct, 50); // 3 vs 2
    expect(s.newFarmersChangePct, 100); // 2 vs 1
  });

  test('charts for this month, worked out by hand', () {
    final c = OverviewCharts.compute(visits: visits, range: EoStats.rangeOf(Period.containing(PeriodKind.month, now), now));
    // Tue 3, Tue 10, Fri 20, Thu 26 Nov.
    expect(c.weekdays, [0, 2, 0, 1, 1, 0, 0]);
    // Scores 100, 50, 0: one Excellent, one Fair, one Poor.
    expect(c.ratings[Rating.excellent], 1);
    expect(c.ratings[Rating.fair], 1);
    expect(c.ratings[Rating.poor], 1);
    // 4 visits x 7 graded sections: biosecurity part-filled 3 times
    // (2 of 4 questions), everything else skipped.
    expect(c.fill[SectionFill.partFilled], 3);
    expect(c.fill[SectionFill.skipped], 25);
    expect(c.fill[SectionFill.filled], 0);
    // Herd (4c), latest visit per farm: a 20 Nov (30 piglets, 12 sows),
    // b (8, 4), c (0, 6).
    expect(c.herdFarms, 3);
    expect(c.bands.first, 38); // 0–1 months
    expect(c.stock.first, 22); // sows
    // Sizes: b 12 and c 6 are 1–20, a 42 is 21–50.
    expect(c.sizes, [0, 2, 1, 0, 0]);
    expect(c.breeds, isEmpty); // no Breeding answered
  });

  test('population by EO: latest count, current EO, unassigned apart', () {
    Farmer f(String id, String eo, {int? sows, int? growing}) => Farmer(
          id: id,
          status: 'active',
          name: id,
          mobile: '0700000000',
          location: const FarmerLocation(county: 'Kiambu', subcounty: 'Ruiru'),
          assignedEoUid: eo,
          assignedEoName: eo,
          source: 'app',
          createdBy: eo,
          summary: sows == null && growing == null ? null : FarmerSummary(sows: sows, growing: growing),
        );
    final rows = herdByEo([
      f('1', 'Mary', sows: 10, growing: 40), // 50 pigs
      f('2', 'Mary', sows: 2, growing: 8), // 10
      f('3', 'Dennis', sows: 20, growing: 10), // 30
      f('4', '', sows: 1, growing: 4), // unassigned, 5
      f('5', 'Dennis'), // never counted: not in the numbers
    ], bySows: false);
    expect([for (final r in rows) '${r.name} ${r.pigs}/${r.sows}/${r.farms}'],
        ['Mary 60/12/2', 'Dennis 30/20/1', 'Unassigned 5/1/1']);
    // By sows, Dennis comes first.
    expect(sortHerd(rows, bySows: true).first.name, 'Dennis');
  });

  test('farm practices: each farm once, its latest answer', () {
    final mix = practiceMix(visits, EoStats.rangeOf(Period.containing(PeriodKind.month, now), now));
    final bio = mix.firstWhere((m) => m.section == VisitSection.biosecurity);
    // Farm a answered twice (3 and 20 Nov): only 20 Nov counts.
    final foot = bio.questions.firstWhere((q) => q.label == 'Foot bath');
    expect([foot.good, foot.fair, foot.poor], [1, 0, 1]); // a Yes, b No
    final wheel = bio.questions.firstWhere((q) => q.label == 'Wheel dip');
    expect([wheel.good, wheel.poor], [0, 2]); // a No on 20 Nov, b No
    expect(bio.farms, 2); // c answered nothing
    // Picked out by stored field name (the Overview's feeds / breeding
    // cards do this).
    expect(bio.question('foot_bath').good, 1);
    // The section score still counts EVERY answer: 2 + 1 + 0 of 6.
    expect(bio.score.toString(), '3/6');
    // Nobody answered housing: no score, no farms.
    final housing = mix.firstWhere((m) => m.section == VisitSection.housing);
    expect(housing.score, isNull);
    expect(housing.farms, 0);
  });

  test('EO target: 25 a week, per 7 calendar days (Mon–Sun)', () {
    DateRange r(DateTime a, DateTime b) => DateRange(a, b);
    // A full week (Mon 23 – Sun 29 Nov, end exclusive 30th).
    expect(OverviewData.periodTarget(25, r(DateTime(2026, 11, 23), DateTime(2026, 11, 30))), 25);
    // 1–27 Nov: 27 days → 96.4 → 96.
    expect(OverviewData.periodTarget(25, r(DateTime(2026, 11, 1), DateTime(2026, 11, 28))), 96);
    // All of October: 31 days → 110.7 → 111.
    expect(OverviewData.periodTarget(25, r(DateTime(2026, 10, 1), DateTime(2026, 11, 1))), 111);
  });

  test('custom range compares with the same number of days just before', () {
    final range = DateRange(DateTime(2026, 11, 10), DateTime(2026, 11, 21)); // 10–20 Nov, 11 days
    final previous = DateRange(DateTime(2026, 10, 30), DateTime(2026, 11, 10));
    final s = OverviewStats.compute(
      visits: visits,
      registered: farmers,
      farmers: farmers,
      farmerById: {for (final f in farmers) f.id: f},
      range: range,
      previous: previous,
      now: now,
      dueMonths: 4,
    );
    expect(s.visits, 2); // b 10 Nov, a 20 Nov
    expect(s.previousVisits, 1); // a 3 Nov
    expect(s.visitsChangePct, 100);
  });
}