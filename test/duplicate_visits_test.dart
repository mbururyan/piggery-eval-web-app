// Duplicate visits (3 Dec): same EO, same farmer, same Mon–Sun week.
//
// Run: flutter test test/duplicate_visits_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:piggery_web/core/constants/visit_template.dart';
import 'package:piggery_web/core/models/visit.dart';
import 'package:piggery_web/data/duplicate_visits.dart';

int _n = 0;

Visit visit(DateTime day, String farm, String eo, {String status = 'submitted', bool checked = false}) => Visit(
      id: 'v${_n++}',
      farmerId: farm,
      farmerName: 'Farm $farm',
      eoUid: eo,
      eoName: eo,
      visitDate: day,
      status: status,
      targets: defaultTargets,
      data: {if (checked) 'dup_checked': true},
    );

void main() {
  // 23 Nov 2026 is a Monday; 29 Nov the Sunday of that week.
  test('same EO, same farm, same week: one group', () {
    final g = DuplicateVisits.find([
      visit(DateTime(2026, 11, 23), 'a', 'mary'),
      visit(DateTime(2026, 11, 29), 'a', 'mary'), // Sunday: same week
      visit(DateTime(2026, 11, 30), 'a', 'mary'), // next Monday: next week
    ]);
    expect(g.length, 1);
    expect(g.single.visits.length, 2);
    expect(g.single.weekStart, DateTime(2026, 11, 23));
  });

  test('two EOs the same week, or a draft, are not duplicates', () {
    final g = DuplicateVisits.find([
      visit(DateTime(2026, 11, 24), 'a', 'mary'),
      visit(DateTime(2026, 11, 25), 'a', 'dennis'),
      visit(DateTime(2026, 11, 26), 'b', 'mary'),
      visit(DateTime(2026, 11, 27), 'b', 'mary', status: 'draft'),
    ]);
    expect(g, isEmpty);
  });

  test('checked only when every visit is checked', () {
    final both = DuplicateVisits.find([
      visit(DateTime(2026, 11, 24), 'a', 'mary', checked: true),
      visit(DateTime(2026, 11, 25), 'a', 'mary', checked: true),
    ]).single;
    expect(both.checked, isTrue);
    final third = DuplicateVisits.find([
      visit(DateTime(2026, 11, 24), 'a', 'mary', checked: true),
      visit(DateTime(2026, 11, 25), 'a', 'mary', checked: true),
      visit(DateTime(2026, 11, 26), 'a', 'mary'), // a new one flags it again
    ]).single;
    expect(third.checked, isFalse);
  });
}