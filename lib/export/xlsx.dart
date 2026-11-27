import 'package:excel_plus/excel_plus.dart';

/// Building blocks for every web export, following the phone's Excel
/// conventions (lib/services/projection_export.dart on the phone):
///  - header in row 1, FCL red with white text, so Excel's sort and filter
///    work without selecting a range first;
///  - phone, PF and ID numbers as TEXT (a number would drop the leading 0);
///  - "NA" in orange where a PF, ID or phone is missing;
///  - totals one empty row below the table, so sorting the table doesn't
///    drag the total into the middle;
///  - no cell comments (Ryan's workbooks never have them).

/// One cell: a value and an optional style.
class XCell {
  const XCell(this.value, [this.style]);

  final CellValue? value;
  final CellStyle? style;

  static const empty = XCell(null);

  static XCell text(String? v) {
    final t = v?.trim() ?? '';
    return t.isEmpty ? empty : XCell(TextCellValue(t));
  }

  /// Blank becomes "NA" in orange (Ryan, 25 Nov), so gaps in a farmer's
  /// record are obvious on a printout.
  static XCell textOrNa(String? v) {
    final t = v?.trim() ?? '';
    return t.isEmpty ? XCell(TextCellValue('NA'), XStyles.flag) : XCell(TextCellValue(t));
  }

  /// Null stays BLANK, never 0: a farm never scored isn't a 0 % farm.
  static XCell number(int? v, {bool bold = false}) =>
      v == null ? empty : XCell(IntCellValue(v), bold ? XStyles.bold : null);

  /// A figure that may have decimals (4.5 % mortality, 7.2 kg). Whole
  /// numbers stay whole, so "12" doesn't show as "12.0". Null stays blank.
  static XCell figure(num? v) => v == null
      ? empty
      : (v == v.roundToDouble() ? XCell(IntCellValue(v.round())) : XCell(DoubleCellValue(v.toDouble())));

  /// A real Excel date (sorts and filters as a date), shown "27 Nov 2026".
  static XCell date(DateTime? d) => d == null
      ? empty
      : XCell(DateCellValue(year: d.year, month: d.month, day: d.day), XStyles.date);

  static XCell bold(String v) => XCell(TextCellValue(v), XStyles.bold);
}

class XStyles {
  XStyles._();

  // Same colours as the app and the phone's exports.
  static final header = CellStyle(
    bold: true,
    fontColorHex: ExcelColor.fromHexString('#FFFFFF'),
    backgroundColorHex: ExcelColor.fromHexString('#C8102E'),
  );
  static final title = CellStyle(bold: true, fontSize: 14);
  static final bold = CellStyle(bold: true);
  static final muted = CellStyle(fontColorHex: ExcelColor.fromHexString('#6B6B6B'));
  static final flag = CellStyle(bold: true, fontColorHex: ExcelColor.fromHexString('#C2410C'));
  static final date = CellStyle(numberFormat: CustomDateTimeNumFormat(formatCode: 'd mmm yyyy'));
}

/// One table sheet: header row, data rows, then (after a gap) totals.
class XSheet {
  const XSheet({
    required this.name,
    required this.columns,
    required this.rows,
    this.totals,
  });

  /// Tab name. Excel allows 31 characters and no : \ / ? * [ ].
  final String name;

  /// (header, width in characters).
  final List<(String, double)> columns;
  final List<List<XCell>> rows;

  /// Same length as [columns]; XCell.empty where there's no total.
  final List<XCell>? totals;
}

/// A sheet of plain lines: what the export is, when, by whom, filtered
/// how. Goes last, so the file opens on the data.
class XNotes {
  const XNotes({required this.name, required this.lines});

  final String name;

  /// (text, style or null).
  final List<(String, CellStyle?)> lines;
}

/// The workbook as bytes, ready for [downloadBytes].
List<int> buildWorkbook({required List<XSheet> sheets, XNotes? notes}) {
  final excel = Excel.createExcel(); // starts with one sheet, "Sheet1"
  excel.rename('Sheet1', sheets.first.name);

  for (final sheet in sheets) {
    final s = excel[sheet.name];
    for (final (c, col) in sheet.columns.indexed) {
      _put(s, c, 0, TextCellValue(col.$1), XStyles.header);
      s.setColumnWidth(c, col.$2);
    }
    var r = 1;
    for (final row in sheet.rows) {
      for (final (c, cell) in row.indexed) {
        _put(s, c, r, cell.value, cell.style);
      }
      r++;
    }
    if (sheet.totals != null) {
      r++; // the gap row
      for (final (c, cell) in sheet.totals!.indexed) {
        _put(s, c, r, cell.value, cell.style);
      }
    }
  }

  if (notes != null) {
    final s = excel[notes.name];
    for (final (r, line) in notes.lines.indexed) {
      _put(s, 0, r, TextCellValue(line.$1), line.$2);
    }
    s.setColumnWidth(0, 90);
  }

  excel.setDefaultSheet(sheets.first.name); // open on the data
  return excel.encode()!;
}

void _put(Sheet s, int c, int r, CellValue? v, [CellStyle? style]) {
  if (v == null && style == null) return; // leave truly empty cells alone
  final cell = s.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r));
  // Value first, then the style: the package warns that setting a value
  // after a number format can reset the format (same as the phone).
  cell.value = v;
  if (style != null) cell.cellStyle = style;
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "Farmers-2026-11-27.xlsx": the date style of the phone's file names,
/// so a folder of exports sorts by date.
String exportFileName(String what, DateTime now) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '$what-${now.year}-${two(now.month)}-${two(now.day)}.xlsx';
}

/// "27 Nov 2026, 14:05" for the notes sheet.
String exportStamp(DateTime now) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${now.day} ${_months[now.month - 1]} ${now.year}, ${two(now.hour)}:${two(now.minute)}';
}