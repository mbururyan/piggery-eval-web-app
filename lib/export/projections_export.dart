import '../core/constants/visit_template.dart';
import '../core/services/projections.dart';
import '../data/projection_data.dart';
import 'xlsx.dart';

/// Projections as Excel (4 Dec).
///
/// [buildProjectionsWorkbook] (By month's button) follows Ryan's own
/// AUG-DEC_2026_PIG_PROJECTIONS.xlsx so the two can be laid side by side:
///   Summary · ALL (farm × band, the R script's long table) · one tab per
///   month · About.
///
/// [buildProjectionsByEoWorkbook] (By EO's button): a summary of EOs ×
/// months, then one tab per EO listing their farms × months.

const _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _monthName(DateTime m) => '${_mon[m.month - 1]} ${m.year}';

XCell _due(ProjFarm f) => f.isDue ? XCell.text('Yes') : XCell.empty;

List<int> buildProjectionsWorkbook({
  required ProjectionData data,
  required String filters,
  required DateTime now,
  required String exportedBy,
}) {
  final months = data.months;
  final bands = PopulationTemplate.bands;

  // ── Summary ──────────────────────────────────────────────────────────
  final summary = XSheet(
    name: 'Summary',
    columns: const [
      ('Month', 14),
      ('Pigs ready', 12),
      ('Farms', 9),
      ('Pigs from farms due for a visit', 30),
      ('Share due for a visit', 20),
    ],
    rows: [
      for (var i = 0; i < months.length; i++)
        [
          XCell.text(_monthName(months[i])),
          XCell.number(data.totals[i]),
          XCell.number(data.farmsIn(i).length),
          XCell.number(data.byAge[CountAge.due.index][i]),
          XCell.text('${data.dueShare(i)}%'),
        ],
    ],
    totals: [
      XCell.bold('Total'),
      XCell.number(data.total, bold: true),
      XCell.empty,
      XCell.number(data.byAge[CountAge.due.index].fold<int>(0, (a, b) => a + b), bold: true),
      XCell.empty,
    ],
  );

  // ── ALL: one row per farm × band, like the R script's long table ─────
  final farms = [...data.farms]..sort((a, b) => a.farmer.name.toLowerCase().compareTo(b.farmer.name.toLowerCase()));
  String where(ProjFarm f, int n) => switch (data.slotOf(f, n)) {
        -1 => 'Before this page',
        final s when s == months.length => 'After this page',
        _ => 'On this page',
      };
  final all = XSheet(
    name: 'ALL',
    columns: const [
      ('PF No.', 11),
      ('Farmer', 28),
      ('Phone', 13),
      ('EO', 20),
      ('County', 14),
      ('Sub-county', 16),
      ('Last counted', 13),
      ('Due for a visit', 14),
      ('Age band', 10),
      ('Pigs', 8),
      ('Ready month', 13),
      ('Where', 17),
    ],
    rows: [
      for (final f in farms)
        for (var n = 0; n < bands.length; n++)
          [
            XCell.textOrNa(f.farmer.pfNumber),
            XCell.text(f.farmer.name),
            XCell.textOrNa(f.farmer.mobile),
            XCell.text(f.farmer.assignedEoUid.isEmpty ? 'Unassigned' : f.farmer.assignedEoName),
            XCell.text(f.farmer.location.county),
            XCell.text(f.farmer.location.subcounty),
            XCell.date(f.countedOn),
            _due(f),
            XCell.text(bands[n].$2),
            XCell.number(f.farmer.summary!.bands[bands[n].$1] ?? 0),
            XCell.text(_monthName(data.readyMonth(f, n))),
            XCell.text(where(f, n)),
          ],
    ],
  );

  // ── One tab per month ────────────────────────────────────────────────
  final perMonth = [
    for (var i = 0; i < months.length; i++)
      XSheet(
        name: _monthName(months[i]),
        columns: const [
          ('Farmer', 28),
          ('PF No.', 11),
          ('Phone', 13),
          ('EO', 20),
          ('County', 14),
          ('Sub-county', 16),
          ('Last counted', 13),
          ('Due for a visit', 14),
          ('Age band then', 13),
          ('Sows', 7),
          ('Pigs ready', 11),
        ],
        rows: [
          for (final f in data.farmsIn(i))
            [
              XCell.text(f.farmer.name),
              XCell.textOrNa(f.farmer.pfNumber),
              XCell.textOrNa(f.farmer.mobile),
              XCell.text(f.farmer.assignedEoUid.isEmpty ? 'Unassigned' : f.farmer.assignedEoName),
              XCell.text(f.farmer.location.county),
              XCell.text(f.farmer.location.subcounty),
              XCell.date(f.countedOn),
              _due(f),
              XCell.text(ProjectionData.bandLabel(data.bandIn(f, i))),
              XCell.number(f.farmer.summary?.sows),
              XCell.number(f.perMonth[i]),
            ],
        ],
        totals: [
          XCell.bold('Total'),
          for (var c = 0; c < 9; c++) XCell.empty,
          XCell.number(data.totals[i], bold: true),
        ],
      ),
  ];

  return buildWorkbook(
    sheets: [summary, all, ...perMonth],
    notes: _about(data, filters, now, exportedBy, 'Projections workbook'),
  );
}

List<int> buildProjectionsByEoWorkbook({
  required ProjectionData data,
  required List<ProjRow> rows,
  required String filters,
  required DateTime now,
  required String exportedBy,
}) {
  final months = data.months;
  final summary = XSheet(
    name: 'By EO',
    columns: [
      ('EO', 22),
      for (final m in months) (_monthName(m), 11),
      ('5-month total', 14),
      ('Farms', 8),
      ('From older counts', 18),
    ],
    rows: [
      for (final r in rows)
        [
          XCell.text(r.label),
          for (final v in r.perMonth) XCell.number(v),
          XCell.number(r.total, bold: true),
          XCell.number(r.farms),
          XCell.text('${r.dueShare}%'),
        ],
    ],
    totals: [
      XCell.bold('All'),
      for (final v in data.totals) XCell.number(v, bold: true),
      XCell.number(data.total, bold: true),
      XCell.number(data.counted, bold: true),
      XCell.empty,
    ],
  );

  final used = <String>{'by eo', 'about'};
  final tabs = <XSheet>[];
  for (final r in rows) {
    final mine = [
      for (final f in data.farms)
        if (f.farmer.assignedEoUid == r.key && f.total > 0) f,
    ]..sort((a, b) => b.total.compareTo(a.total));
    tabs.add(XSheet(
      name: _sheetName(r.label, used),
      columns: [
        ('Farmer', 28),
        ('PF No.', 11),
        ('Phone', 13),
        ('County', 14),
        ('Sub-county', 16),
        ('Last counted', 13),
        ('Due for a visit', 14),
        ('Sows', 7),
        for (final m in months) (_monthName(m), 11),
        ('Total', 9),
      ],
      rows: [
        for (final f in mine)
          [
            XCell.text(f.farmer.name),
            XCell.textOrNa(f.farmer.pfNumber),
            XCell.textOrNa(f.farmer.mobile),
            XCell.text(f.farmer.location.county),
            XCell.text(f.farmer.location.subcounty),
            XCell.date(f.countedOn),
            _due(f),
            XCell.number(f.farmer.summary?.sows),
            for (final v in f.perMonth) XCell.number(v),
            XCell.number(f.total, bold: true),
          ],
      ],
      totals: [
        XCell.bold('Total'),
        for (var c = 0; c < 7; c++) XCell.empty,
        for (final v in r.perMonth) XCell.number(v, bold: true),
        XCell.number(r.total, bold: true),
      ],
    ));
  }

  return buildWorkbook(
    sheets: [summary, ...tabs],
    notes: _about(data, filters, now, exportedBy, 'Projections by EO'),
  );
}

/// Excel tab names: 31 characters, none of : \ / ? * [ ], and unique
/// (case-insensitive) — two EOs can share a first-and-last name.
String _sheetName(String raw, Set<String> used) {
  var base = raw.replaceAll(RegExp(r'[:\\/?*\[\]]'), ' ').trim();
  if (base.isEmpty) base = 'EO';
  if (base.length > 28) base = base.substring(0, 28);
  var name = base;
  for (var i = 2; used.contains(name.toLowerCase()); i++) {
    name = '$base $i';
  }
  used.add(name.toLowerCase());
  return name;
}

XNotes _about(ProjectionData data, String filters, DateTime now, String by, String title) => XNotes(
      name: 'About',
      lines: [
        ('$title: Piggery Evaluator', XStyles.title),
        ('Exported ${exportStamp(now)} by $by', XStyles.muted),
        ('Filters: $filters', null),
        ('', null),
        ('How the numbers are worked out', XStyles.bold),
        ('Each farm\'s LATEST count is used. A pig in age band N (0–1 … 6–7, 7+) is ready '
            '(${Projections.readyAge} − N) months after the month of that count, so 7+ pigs are ready in the month counted.', null),
        ('Same rule as the phone app and the projections R script.', null),
        ('Later months always look lower: piglets born after a farm\'s last visit aren\'t in any count yet.', null),
        ('It counts pigs reaching 7 months, not pigs FCL will receive.', null),
        ('', null),
        ('Coverage', XStyles.bold),
        ('Farms counted: ${data.counted}', null),
        ('Of them, due for a visit (counted ${data.dueMonths}+ months ago, still included): ${data.dueFarms}', null),
        ('Farms not in projections (never visited, or last visit has no age bands): ${data.uncounted}', null),
        ('Pigs whose ready month has already passed (left out, likely sold): ${data.core.pastPigs}', null),
        ('Pigs ready after the last month shown: ${data.core.laterPigs}', null),
      ],
    );