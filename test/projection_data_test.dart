// Projections regrouping (4 Dec): per farm, by count age, by EO; the
// totals always equal the shared rule's.
//
// Run: flutter test test/projection_data_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:piggery_web/core/models/farmer.dart';
import 'package:piggery_web/data/projection_data.dart';

Farmer farm(String id, DateTime? counted, Map<String, int> bands, {String eo = 'eo1', String county = 'Kiambu'}) => Farmer(
      id: id,
      status: 'active',
      name: id,
      mobile: '0700000000',
      location: FarmerLocation(county: county, subcounty: 'Ruiru'),
      assignedEoUid: eo,
      assignedEoName: eo == '' ? 'Unassigned' : 'EO $eo',
      source: 'app',
      createdBy: eo,
      summary: counted == null ? null : FarmerSummary(lastVisitDate: counted, bands: bands, sows: 5),
    );

void main() {
  // "Now" is 4 Dec 2026: months shown Dec, Jan, Feb, Mar, Apr.
  final now = DateTime(2026, 12, 4);
  final farmers = [
    // Counted this month: 7+ ready in Dec, 6–7 ready in Jan.
    farm('recent', DateTime(2026, 12, 2), {'m7p': 10, 'm6_7': 20}),
    // Counted in October: 5–6 ready in Dec (7 − 5 = 2 months later),
    // 7+ ready in Oct (before the page).
    farm('earlier', DateTime(2026, 10, 15), {'m5_6': 30, 'm7p': 8}, eo: 'eo2'),
    // Counted in July: over the 4-month limit, so "due for a visit".
    // 2–3 ready in Dec (5 months later).
    farm('due', DateTime(2026, 7, 10), {'m2_3': 40}, eo: ''),
    // Never visited: not counted.
    farm('never', null, const {}),
  ];
  final d = ProjectionData.compute(farmers, now: now, dueMonths: 4);

  test('totals come from the shared rule', () {
    expect(d.totals, [10 + 30 + 40, 20, 0, 0, 0]);
    expect(d.total, d.core.totalPigs);
    expect(d.core.pastPigs, 8); // October's 7+
    expect(d.counted, 3);
    expect(d.uncounted, 1);
    expect(d.dueFarms, 1);
  });

  test('count age splits each month and adds back up', () {
    expect(d.byAge[CountAge.recent.index][0], 10);
    expect(d.byAge[CountAge.earlier.index][0], 30);
    expect(d.byAge[CountAge.due.index][0], 40);
    for (var i = 0; i < 5; i++) {
      expect(d.byAge.fold<int>(0, (s, a) => s + a[i]), d.totals[i]);
    }
    expect(d.dueShare(0), 50); // 40 of 80
  });

  test('a month\'s farms, biggest first, with the band they came from', () {
    expect(d.farmsIn(0).map((f) => f.farmer.id), ['due', 'earlier', 'recent']);
    final due = d.farmsIn(0).first;
    expect(ProjectionData.bandLabel(d.bandIn(due, 0)), '2–3');
    expect(d.farmsIn(1).map((f) => f.farmer.id), ['recent']);
  });

  test('by EO adds up to the month totals', () {
    final rows = d.breakdown((f) => f.assignedEoUid, (f) => f.assignedEoName);
    expect(rows.map((r) => r.total).fold<int>(0, (a, b) => a + b), d.total);
    final unassigned = rows.firstWhere((r) => r.key.isEmpty);
    expect(unassigned.dueShare, 100);
    expect(rows.fold<int>(0, (a, r) => a + r.farms), d.counted);
  });

  test('a farm\'s path: before, on and after the page', () {
    final early = d.farms.firstWhere((f) => f.farmer.id == 'earlier');
    expect(d.slotOf(early, 7), -1); // 7+ in October: before the page
    expect(d.slotOf(early, 5), 0); // 5–6 → December
    expect(d.slotOf(early, 0), 5); // 0–1 → May: after the page
    expect(d.readyMonth(early, 0), DateTime(2027, 5));
  });
}