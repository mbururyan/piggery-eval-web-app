import '../core/constants/visit_template.dart';
import '../data/production_data.dart';
import 'xlsx.dart';

/// Production KPIs as Excel (4 Dec): one row per farm, its latest
/// production figures in the period, each with the target that visit was
/// judged against and whether it met it. For the analyst's own pivots.
List<int> buildProductionWorkbook({
  required List<FarmProduction> farms,
  required String period,
  required String filters,
  required DateTime now,
  required String exportedBy,
}) {
  final kpis = ProductionTemplate.kpis;
  final columns = <(String, double)>[
    ('Farmer', 28),
    ('PF No.', 11),
    ('County', 14),
    ('Sub-county', 16),
    ('EO', 20),
    ('Visit date', 12),
    for (final k in kpis) ...[
      ('${k.label} (${k.unit})', 16),
      if (k.hasTarget) ...[('Target', 9), ('Met', 7)],
    ],
  ];
  final sorted = [...farms]..sort((a, b) => a.visit.farmerName.toLowerCase().compareTo(b.visit.farmerName.toLowerCase()));
  return buildWorkbook(
    sheets: [
      XSheet(
        name: 'Production',
        columns: columns,
        rows: [
          for (final f in sorted)
            [
              XCell.text(f.visit.farmerName),
              XCell.textOrNa(f.visit.pfNumber),
              XCell.text(f.visit.county),
              XCell.text(f.visit.subcounty),
              XCell.text(f.visit.eoName),
              XCell.date(f.visit.visitDate),
              for (final k in kpis) ...[
                XCell.figure(f.value(k)),
                if (k.hasTarget) ...[
                  XCell.figure(f.target(k)),
                  switch (f.meets(k)) {
                    true => XCell.text('Yes'),
                    false => XCell.text('No'),
                    null => XCell.empty,
                  },
                ],
              ],
            ],
        ],
      ),
    ],
    notes: XNotes(name: 'About', lines: [
      ('Production KPIs: Piggery Evaluator', XStyles.title),
      ('Exported ${exportStamp(now)} by $exportedBy', XStyles.muted),
      ('Period: $period', null),
      ('Filters: ${filters.isEmpty ? 'none' : filters}', null),
      ('', null),
      ("One row per farm: its latest visit in the period that recorded production figures.", null),
      ('Target = the target copied onto that visit when it started, so later changes in Settings '
          "don't re-judge old visits. Met = Yes / No; blank where the figure or target is missing.", null),
      ('Mortality and ages meet the target when at or BELOW it; the rest when at or above.', null),
      ('', null),
      ("This file holds farmers' personal data. Keep it inside FCL and delete copies you no longer need.",
          XStyles.flag),
    ]),
  );
}