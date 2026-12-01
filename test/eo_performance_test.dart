// EO performance (step 5, 1 Dec): worked by hand for November 2026.
//
// Run: flutter test test/eo_performance_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:piggery_web/core/constants/visit_template.dart';
import 'package:piggery_web/core/models/farmer.dart';
import 'package:piggery_web/core/models/visit.dart';
import 'package:piggery_web/core/services/analytics.dart';
import 'package:piggery_web/data/eo_performance.dart';

int _n = 0;

Visit visit(DateTime day, String farm, String eo, {bool scored = false, bool legacy = false}) => Visit(
      id: 'v${_n++}',
      farmerId: farm,
      farmerName: 'Farm $farm',
      eoUid: eo,
      eoName: switch (eo) { 'eo1' => 'Mary', 'eo2' => 'Dennis', _ => 'Admin' },
      visitDate: day,
      status: 'submitted',
      targets: defaultTargets,
      data: {
        if (legacy) 'source': 'legacy',
        // Both biosecurity answers "yes": scores 100 %. No answers: unscored.
        if (scored) 'biosecurity': {'foot_bath': true, 'wheel_dip': true},
      },
    );

Farmer farmer(String id, String eo, {String source = 'app', DateTime? registered, DateTime? lastVisit}) => Farmer(
      id: id,
      status: 'active',
      name: id,
      mobile: '0700000000',
      location: const FarmerLocation(county: 'Kiambu', subcounty: 'Ruiru'),
      assignedEoUid: eo, // '' = Unassigned, as the model reads null
      assignedEoName: eo.isEmpty ? 'Unassigned' : eo,
      source: source,
      createdBy: eo.isEmpty ? 'import' : eo,
      registeredAt: registered,
      summary: lastVisit == null ? null : FarmerSummary(lastVisitDate: lastVisit),
    );

void main() {
  final now = DateTime(2026, 12, 1, 9);
  final november = DateRange(DateTime(2026, 11), DateTime(2026, 12));

  final visits = [
    visit(DateTime(2026, 11, 3), 'a', 'eo1', scored: true),
    visit(DateTime(2026, 11, 20), 'a', 'eo1'), // same farm again; unscored
    visit(DateTime(2026, 11, 26), 'b', 'eo1'),
    visit(DateTime(2026, 11, 24), 'c', 'eo1', legacy: true), // no score, not 0
    visit(DateTime(2026, 10, 5), 'a', 'eo1', scored: true), // before the period and the grid
    visit(DateTime(2026, 11, 10), 'x', 'admin1'), // not in the EO list: still gets a row
  ];
  final farmers = [
    farmer('a', 'eo1', registered: DateTime(2026, 11, 2), lastVisit: DateTime(2026, 11, 20)),
    farmer('b', 'eo1', source: 'import', registered: DateTime(2026, 11, 2), lastVisit: DateTime(2026, 5, 1)), // due; imported, not new
    farmer('d', 'eo1'), // never visited
    farmer('e', 'eo2', registered: DateTime(2026, 10, 1)), // never; registered before November
    farmer('u1', ''),
    farmer('u2', '', lastVisit: DateTime(2025, 1, 1)),
  ];

  EoPerformance run({bool unassigned = true}) => EoPerformance.compute(
        eos: const [('eo1', 'Mary'), ('eo2', 'Dennis')],
        visits: visits,
        farmers: farmers,
        range: november,
        now: now,
        dueMonths: 4,
        weeklyTarget: 25,
        includeUnassigned: unassigned,
      );

  test('one row per EO, most visits first, Unassigned last', () {
    final p = run();
    // Admin made a visit but isn't in the EO list: still shown, by the
    // name on the visit. Dennis made none: still listed, with 0.
    expect(p.rows.map((r) => r.name), ['Mary', 'Admin', 'Dennis', 'Unassigned']);
    expect(p.rows[2].visits, 0);
  });

  test('Mary, November', () {
    final m = run().rows.first;
    expect(m.visits, 4);
    expect(m.target, 107); // 25 × 30 / 7
    expect(m.targetPct, 4); // 4 / 107
    expect(m.farmsVisited, {'a', 'b', 'c'});
    expect(m.newFarmers, 1); // a; b was imported
    expect(m.avgScore, 100); // one scored visit; unscored and legacy left out
    expect(m.farmers, 3);
    expect(m.due, 1); // b, last visited in May
    expect(m.never, 1); // d
  });

  test('weekly grid: 8 Mondays ending with the period\'s last week', () {
    final p = run();
    expect(p.weeks.first, DateTime(2026, 10, 12));
    expect(p.weeks.last, DateTime(2026, 11, 30));
    // Mary: 3 Nov (wk of 2 Nov), 20 Nov (16 Nov), 24 + 26 Nov (23 Nov).
    expect(p.rows.first.weekVisits, [0, 0, 0, 1, 0, 1, 2, 0]);
  });

  test('Unassigned row: farmers only', () {
    final u = run().rows.last;
    expect(u.farmers, 2);
    expect(u.never, 1);
    expect(u.due, 1);
    expect(u.visits, 0);
    expect(run(unassigned: false).rows.any((r) => r.isUnassigned), isFalse);
  });
}