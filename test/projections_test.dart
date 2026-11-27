// Projections, checked against numbers worked out by hand. These are the
// figures that go to the GM, so they're pinned down.

import 'package:flutter_test/flutter_test.dart';
import 'package:piggery_web/core/models/farmer.dart';
import 'package:piggery_web/core/services/projections.dart';

Farmer farmer(String name, {DateTime? lastVisit, Map<String, int> bands = const {}, bool summary = true}) =>
    Farmer(
      id: name,
      status: 'active',
      name: name,
      mobile: '',
      location: const FarmerLocation(county: 'Kiambu', subcounty: 'Ruiru'),
      assignedEoUid: 'eo1',
      assignedEoName: 'Test EO',
      source: 'seed',
      createdBy: 'seed',
      summary: summary ? FarmerSummary(lastVisitDate: lastVisit, bands: bands) : null,
    );

void main() {
  group('projections: band N is ready (7 − N) months after the visit month', () {
    final now = DateTime(2026, 11, 27);

    final a = farmer('A', lastVisit: DateTime(2026, 11, 10), bands: {
      'm7p': 5, // 7+ : ready in the visit month, Nov 2026
      'm6_7': 4, // 6–7: Dec 2026
      'm3_4': 2, // 3–4: Mar 2027
      'm0_1': 3, // 0–1: Jun 2027, beyond the five months shown
    });
    final b = farmer('B', lastVisit: DateTime(2026, 6, 15), bands: {
      'm0_1': 10, // June + 7 = Jan 2027
      'm1_2': 6, // June + 6 = Dec 2026
      'm5_6': 7, // June + 2 = Aug 2026: already past
    });
    final noSummary = farmer('C', summary: false);
    final noBands = farmer('D', lastVisit: DateTime(2026, 11, 1));

    final p = Projections.compute([a, b, noSummary, noBands], now: now, staleMonths: 4);

    test('five months, starting this month, rolling into the next year', () {
      expect(p.months.map((m) => m.month).toList(), [
        DateTime(2026, 11, 1),
        DateTime(2026, 12, 1),
        DateTime(2027, 1, 1),
        DateTime(2027, 2, 1),
        DateTime(2027, 3, 1),
      ]);
    });

    test('pigs per month', () {
      expect(p.months.map((m) => m.pigs).toList(), [5, 10, 10, 0, 2]);
      expect(p.totalPigs, 27);
    });

    test('already past and later than the page are counted, not lost', () {
      expect(p.pastPigs, 7);
      expect(p.laterPigs, 3);
    });

    test('farm counts: stale = latest count older than the due limit', () {
      expect(p.countedFarms, 2);
      expect(p.staleFarms, 1); // B, counted in June
      expect(p.uncountedFarms, 2); // C (no summary), D (no bands)
    });

    test("a month's farms are listed biggest first", () {
      final dec = p.months[1].farms.map((e) => (e.$1.name, e.$2)).toList();
      expect(dec, [('B', 6), ('A', 4)]);
    });
  });
}