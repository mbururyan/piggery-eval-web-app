// Visit scoring, worked out by hand from the rules in the handoff (§5).
// If one of these fails after a change, the phone and web would show a
// different score from the one EOs have been seeing: stop and check.

import 'package:flutter_test/flutter_test.dart';
import 'package:piggery_web/core/constants/visit_template.dart';
import 'package:piggery_web/core/models/visit.dart';

/// A submitted visit holding only [data]. Everything else is filler.
Visit visitWith(Map<String, dynamic> data, {Map<String, num> targets = defaultTargets}) => Visit(
      id: 'v1',
      farmerId: 'f1',
      farmerName: 'Test Farm',
      eoUid: 'eo1',
      eoName: 'Test EO',
      visitDate: DateTime(2026, 11, 20),
      status: 'submitted',
      targets: targets,
      data: data,
    );

void main() {
  group('rating bands', () {
    test('85+ Excellent, 70–84 Good, 50–69 Fair, under 50 Poor', () {
      expect(Rating.of(100), Rating.excellent);
      expect(Rating.of(85), Rating.excellent);
      expect(Rating.of(84), Rating.good);
      expect(Rating.of(70), Rating.good);
      expect(Rating.of(69), Rating.fair);
      expect(Rating.of(50), Rating.fair);
      expect(Rating.of(49), Rating.poor);
      expect(Rating.of(0), Rating.poor);
      expect(Rating.of(null), isNull);
    });

    test('section colours: green from 80, amber from 50, orange below', () {
      expect(const Score(4, 5).tone, Tone.good); // 80 %
      expect(const Score(79, 100).tone, Tone.warn);
      expect(const Score(1, 2).tone, Tone.warn); // 50 %
      expect(const Score(49, 100).tone, Tone.bad);
    });
  });

  group('checklist sections', () {
    test('only ANSWERED questions count: skipped ones are not a fail', () {
      final v = visitWith({
        'biosecurity': {'wheel_dip': true, 'foot_bath': false},
      });
      final s = v.scoreOf(VisitSection.biosecurity)!;
      expect((s.good, s.of), (1, 2));
      expect(s.pct, 50);
    });

    test('swill: YES is the bad answer (ASF risk)', () {
      expect(visitWith({'feeds': {'swill': true}}).scoreOf(VisitSection.feeds)!.good, 0);
      expect(visitWith({'feeds': {'swill': false}}).scoreOf(VisitSection.feeds)!.good, 1);
    });

    test('housing: "fair" is shown amber but earns nothing', () {
      final s = visitWith({
        'housing': {'structures': 'good', 'creep_area': 'fair', 'ventilation': 'poor'},
      }).scoreOf(VisitSection.housing)!;
      expect((s.good, s.of), (1, 3));
    });

    test('herd health: okay is good, needs_attention is not', () {
      final s = visitWith({
        'herd_health': {'piglets': 'okay', 'weaners': 'needs_attention', 'growers': 'okay'},
      }).scoreOf(VisitSection.herdHealth)!;
      expect((s.good, s.of), (2, 3));
    });
  });

  group('production', () {
    test('equal meets the target; lower is better for mortality and ages', () {
      final s = visitWith({
        'production': {
          'born_alive': 13, // target 13, higher better: equal MEETS
          'pre_wean_mortality_pct': 5, // target 5, lower better: equal MEETS
          'post_wean_mortality_pct': 3, // target 2: above, fails
          'weaning_age_days': 40, // target 35, lower better: fails
          'monthly_sales_fcl': 20, // no target: never scored
        },
      }).scoreOf(VisitSection.production)!;
      expect((s.good, s.of), (2, 4));
    });

    test('a KPI with no target in the VISIT\'s copy is not scored', () {
      final targets = Map<String, num>.of(defaultTargets)..remove('finish_weight_kg');
      final s = visitWith({'production': {'finish_weight_kg': 110}}, targets: targets)
          .scoreOf(VisitSection.production)!;
      expect((s.good, s.of), (0, 0));
    });
  });

  test('breeding: only source_fcl and replacement_program are scored', () {
    final s = visitWith({
      'breeding': {
        'breed': 'Landrace',
        'source_fcl': true,
        'replacement_program': false,
        'synchronization': false, // recorded, not scored
        'uses_ai': true, // recorded, not scored
      },
    }).scoreOf(VisitSection.breeding)!;
    expect((s.good, s.of), (1, 2));
  });

  test('population and recommendations are never scored', () {
    final v = visitWith({
      'population': {'m0_1': 10, 'sows': 4},
      'recommendations': ['Fix the foot bath'],
    });
    expect(v.scoreOf(VisitSection.population), isNull);
    expect(v.scoreOf(VisitSection.closeOut), isNull);
  });

  test('visit score = good ÷ answered, summed over all sections', () {
    final v = visitWith({
      'biosecurity': {'wheel_dip': true, 'foot_bath': true, 'shower_area': true, 'ppe': false}, // 3/4
      'feeds': {'swill': true, 'water_24_7': true}, // 1/2
      'housing': {'structures': 'fair'}, // 0/1
      'production': {'born_alive': 14}, // 1/1
      'population': {'m7p': 20}, // not scored
    });
    expect((v.score.good, v.score.of), (5, 8));
    // 62.5 % rounds to 63, which is Fair.
    expect(v.score.pct, 63);
    expect(Rating.of(v.score.pct), Rating.fair);
  });

  test('a visit with nothing scored has no score and no rating', () {
    final v = visitWith({'population': {'sows': 3}});
    expect(v.score.pct, isNull);
    expect(Rating.of(v.score.pct), isNull);
  });
}