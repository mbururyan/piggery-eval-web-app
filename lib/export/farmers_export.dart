import '../core/models/farmer.dart';
import 'xlsx.dart';

/// The Farmers page as an Excel workbook: exactly the rows on screen
/// (same filters, same search, same order), then an "About" sheet saying
/// what it is.
///
/// Column names match the page and the phone's exports.
List<int> buildFarmersWorkbook(
  List<Farmer> rows, {
  required DateTime now,
  required String exportedBy,
  required String filters,
  required String search,
  required String sortedBy,
}) {
  const columns = <(String, double)>[
    ('#', 6),
    ('Farmer', 30),
    ('PF No.', 11),
    ('ID No.', 13),
    ('Phone', 14),
    ('Email', 28),
    ('County', 14),
    ('Sub-county', 16),
    ('Ward', 14),
    ('EO', 20),
    ('Last visit', 13),
    ('Visits', 8),
    ('Farm score (%)', 14),
    ('Sows', 8),
    ('Total population', 16),
    ('Registered', 13),
    ('Source', 10),
  ];

  var sows = 0, pigs = 0, visits = 0;
  final data = <List<XCell>>[];
  for (final (i, f) in rows.indexed) {
    final s = f.summary;
    sows += s?.sows ?? 0;
    pigs += s?.totalPigs ?? 0;
    visits += s?.visitCount ?? 0;
    data.add([
      XCell.number(i + 1),
      XCell.text(f.name),
      XCell.textOrNa(f.pfNumber),
      XCell.textOrNa(f.idNumber),
      // Text, not a number: a number would drop the leading 0 (0712…).
      XCell.textOrNa(f.mobile),
      XCell.text(f.email),
      XCell.text(f.location.county),
      XCell.text(f.location.subcounty),
      XCell.text(f.location.ward),
      XCell.text(f.assignedEoName),
      XCell.date(s?.lastVisitDate),
      XCell.number(s?.visitCount ?? 0),
      // Blank, not 0, for farms never scored (legacy visits only).
      XCell.number(s?.scorePct),
      XCell.number(s?.sows),
      XCell.number(s?.totalPigs),
      XCell.date(f.registeredAt),
      XCell.text(f.source == 'seed' ? 'Imported' : 'App'),
    ]);
  }

  // Totals under the columns they belong to; the rest left empty.
  final totals = List<XCell>.filled(columns.length, XCell.empty);
  totals[1] = XCell.bold('Total, ${rows.length} farmers');
  totals[11] = XCell.number(visits, bold: true);
  totals[13] = XCell.number(sows, bold: true);
  totals[14] = XCell.number(pigs, bold: true);

  return buildWorkbook(
    sheets: [XSheet(name: 'Farmers', columns: columns, rows: data, totals: totals)],
    notes: XNotes(name: 'About', lines: [
      ('Farmers: Piggery Evaluator', XStyles.title),
      ('Exported ${exportStamp(now)} by $exportedBy', XStyles.muted),
      ('', null),
      ('Filters: $filters', null),
      ('Search: ${search.trim().isEmpty ? 'none' : '"${search.trim()}"'}', null),
      ('Sorted by: $sortedBy', null),
      ('Rows: ${rows.length}', null),
      ('', null),
      ('Notes', XStyles.bold),
      ('• NA (orange) = missing PF number, ID number or phone.', null),
      ('• Last visit, Visits, Farm score, Sows and Total population come from each '
          "farmer's latest visit on record.", null),
      ('• Farm score is blank for farms never scored (paper / legacy visits).', null),
      ('', null),
      // Kenya Data Protection Act: say it in the file itself.
      ("This file holds farmers' personal data (phone numbers, ID numbers, emails). "
          'Keep it inside FCL and delete copies you no longer need.', XStyles.flag),
    ]),
  );
}