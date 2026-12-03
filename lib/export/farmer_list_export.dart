import '../core/models/farmer.dart';
import 'xlsx.dart';

/// A farmer list for the EOs to work through (Data quality, 3 Dec): one
/// sheet per EO (Unassigned last), so each EO can be sent their own tab.
/// [title] says what the list is ("No location"); [ask] is the one-line
/// instruction for the EO, printed on the About sheet.
List<int> buildFarmerListWorkbook({
  required String title,
  required String ask,
  required List<Farmer> farmers,
  required DateTime now,
  required String exportedBy,
}) {
  final byEo = <String, List<Farmer>>{};
  for (final f in farmers) {
    final eo = f.assignedEoUid.isEmpty ? 'Unassigned' : (f.assignedEoName.isEmpty ? 'Unknown EO' : f.assignedEoName);
    (byEo[eo] ??= []).add(f);
  }
  final names = byEo.keys.toList()
    ..sort((a, b) {
      if (a == 'Unassigned') return 1;
      if (b == 'Unassigned') return -1;
      return a.toLowerCase().compareTo(b.toLowerCase());
    });

  const columns = <(String, double)>[
    ('Farmer', 28),
    ('PF No.', 11),
    ('ID No.', 13),
    ('Phone', 13),
    ('Email', 24),
    ('County', 14),
    ('Sub-county', 16),
    ('Ward', 14),
    ('Previous EO', 18),
    ('Last visit', 12),
    ('Registered', 12),
  ];
  final used = <String>{'About'};
  final sheets = [
    for (final eo in names)
      XSheet(
        name: _tab('$eo (${byEo[eo]!.length})', used),
        columns: columns,
        rows: [
          for (final f in byEo[eo]!)
            [
              XCell.text(f.name),
              XCell.textOrNa(f.pfNumber),
              XCell.textOrNa(f.idNumber),
              XCell.textOrNa(f.mobile),
              XCell.text(f.email),
              XCell.textOrNa(f.location.county),
              XCell.textOrNa(f.location.subcounty),
              XCell.text(f.location.ward),
              XCell.text(f.previousEoName),
              XCell.date(f.summary?.lastVisitDate),
              XCell.date(f.registeredAt),
            ],
        ],
      ),
  ];

  return buildWorkbook(
    sheets: sheets.isEmpty ? [XSheet(name: 'Farmers', columns: columns, rows: const [])] : sheets,
    notes: XNotes(name: 'About', lines: [
      ('$title: Piggery Evaluator', XStyles.title),
      ('Exported ${exportStamp(now)} by $exportedBy · ${farmers.length} farmers', XStyles.muted),
      ('', null),
      (ask, null),
      ('One sheet per EO, Unassigned last. Orange "NA" = missing.', null),
      ('', null),
      ("This file holds farmers' personal data. Keep it inside FCL and delete copies you no longer need.",
          XStyles.flag),
    ]),
  );
}

/// Excel tab names: 31 characters, none of : \ / ? * [ ], unique.
String _tab(String name, Set<String> used) {
  var base = name.replaceAll(RegExp(r'[:\\/?*\[\]]'), ' ').trim();
  if (base.length > 31) base = base.substring(0, 31);
  var candidate = base;
  for (var n = 2; used.contains(candidate); n++) {
    final suffix = ' $n';
    candidate = '${base.substring(0, (31 - suffix.length).clamp(0, base.length))}$suffix';
  }
  used.add(candidate);
  return candidate;
}