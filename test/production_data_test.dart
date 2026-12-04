// Production KPIs (4 Dec): latest figures per farm, targets per visit.
//
// Run: flutter test test/production_data_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:piggery_web/core/constants/visit_template.dart';
import 'package:piggery_web/core/models/visit.dart';
import 'package:piggery_web/core/services/analytics.dart';
import 'package:piggery_web/data/production_data.dart';

int _n = 0;

Visit visit(DateTime day, String farm, Map<String, num> production, {Map<String, num>? targets}) => Visit(
      id: 'v${_n++}',
      farmerId: farm,
      farmerName: farm,
      eoUid: 'eo1',
      eoName: 'Mary',
      visitDate: day,
      status: 'submitted',
      targets: targets ?? defaultTargets,
      data: {'production': production},
    );

void main() {
  final bornAlive = ProductionTemplate.kpis.firstWhere((k) => k.id == 'born_alive');
  final mortality = ProductionTemplate.kpis.firstWhere((k) => k.id == 'pre_wean_mortality_pct');
  final nov = DateRange(DateTime(2026, 11), DateTime(2026, 12));
  final oct = DateRange(DateTime(2026, 10), DateTime(2026, 11));

  final stats = ProductionStats.compute(
    visits: [
      visit(DateTime(2026, 11, 3), 'a', {'born_alive': 10}),
      visit(DateTime(2026, 11, 20), 'a', {'born_alive': 14, 'pre_wean_mortality_pct': 4}), // a's latest
      visit(DateTime(2026, 11, 10), 'b', {'born_alive': 12, 'pre_wean_mortality_pct': 9}),
      // c was judged against an older, lower target: it meets ITS target.
      visit(DateTime(2026, 11, 12), 'c', {'born_alive': 12}, targets: {...defaultTargets, 'born_alive': 11}),
      visit(DateTime(2026, 10, 5), 'a', {'born_alive': 9}), // the period before
    ],
    range: nov,
    previous: oct,
    trendStart: DateTime(2026, 6), // Jun–Nov
  );

  test('each farm once, its latest figures', () {
    expect(stats.farms.length, 3);
    final f = stats.figure(bornAlive);
    expect(f.farms, 3);
    expect(f.average, closeTo((14 + 12 + 12) / 3, 1e-9));
  });

  test('judged against the target on each visit', () {
    final f = stats.figure(bornAlive); // default target 13
    expect(f.judged, 3);
    expect(f.met, 2); // a (14 ≥ 13) and c (12 ≥ its 11); not b (12 < 13)
  });

  test('lower is better for mortality, blanks left out', () {
    final f = stats.figure(mortality); // default ≤ 5
    expect(f.farms, 2);
    expect(f.met, 1); // a (4), not b (9)
  });

  test('period before and months', () {
    expect(stats.previousFigure(bornAlive).average, 9);
    expect(stats.months.length, 6);
    expect(stats.months.first, DateTime(2026, 6));
    expect(stats.byMonth(bornAlive).last.figure.farms, 3); // Nov
    expect(stats.byMonth(bornAlive).first.figure.farms, 0); // Jun: an empty month, kept
  });

  test('best meeting / furthest from the target', () {
    final (best, worst) = stats.bestAndWorst(bornAlive);
    expect(best.map((f) => f.farmerId), ['a', 'c']); // 14, then 12 (c meets its own 11)
    expect(worst.map((f) => f.farmerId), ['b']);
  });
}