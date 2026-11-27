import '../core/constants/visit_template.dart';
import '../core/models/visit.dart';
import '../data/visit_answers.dart';
import '../data/visit_facts.dart';
import 'xlsx.dart';

/// The Visits page as an Excel workbook, the visits on screen (same dates,
/// filters, search and order), built for a future analyst (27 Nov):
///
///  1. Visits: one row per visit, herd counts, scores and completeness.
///  2. One sheet per graded section (Production … Housing): one row per
///     visit, a column per question, every answer as the EO gave it.
///  3. All answers: one row per visit × question (the "long" shape that
///     Power BI and pivot tables want).
///  4. About: filters, who exported, what each sheet means.
///
/// Every sheet carries the same "#" (the visit's row on sheet 1) and the
/// Visit ID, so rows can be matched across sheets. Answers are words as on
/// the form (Ryan, 27 Nov: no derived good/bad codes); figures stay numbers.
List<int> buildVisitsWorkbook(
  List<Visit> rows, {
  required DateTime now,
  required String exportedBy,
  required String filters,
  required String search,
}) {
  // Legacy visits have herd counts only: on sheet 1, not on the answer
  // sheets (they'd be rows of nothing but blanks).
  final answered = [
    for (final (i, v) in rows.indexed)
      if (!v.isLegacy) (i + 1, v),
  ];

  return buildWorkbook(
    sheets: [
      _summary(rows),
      for (final s in gradedSections) _sectionSheet(s, answered),
      _allAnswers(answered),
    ],
    notes: _about(rows, now: now, exportedBy: exportedBy, filters: filters, search: search),
  );
}

// ───────────────────────────── shared columns ────────────────────────────

/// Who and where, at the start of every sheet. As recorded ON the visit day.
const _idColumns = <(String, double)>[
  ('#', 6),
  ('Visit date', 13),
  ('Farmer', 28),
  ('PF No.', 11),
  ('County', 14),
  ('Sub-county', 16),
  ('EO', 20),
];

List<XCell> _idCells(int n, Visit v) => [
      XCell.number(n),
      XCell.date(v.visitDate),
      XCell.text(v.farmerName),
      XCell.textOrNa(v.pfNumber),
      XCell.text(v.county),
      XCell.text(v.subcounty),
      XCell.text(v.eoName),
    ];

/// A picked answer as text, a figure as a number, a blank as an empty cell.
XCell _answer(Object? value) => switch (value) {
      num n => XCell.figure(n),
      String t => XCell.text(t),
      _ => XCell.empty,
    };

// ───────────────────────────── 1. Visits ─────────────────────────────────

XSheet _summary(List<Visit> rows) {
  final columns = <(String, double)>[
    ..._idColumns,
    ('Visit score (%)', 14),
    ('Rating', 10),
    ('Good answers', 12),
    // Renamed 27 Nov from "Questions answered": this counts SCORED answers
    // only (Breed, parity, AI, sales aren't scored). The full count is the
    // new "Questions answered" further right.
    ('Scored answers', 14),
    // Same band labels as the phone ("0–1 months" … "7+ months").
    for (final (_, label) in PopulationTemplate.bands) ('$label months', 11),
    for (final (_, label) in PopulationTemplate.stock) (label, 8),
    ('Total pigs', 11),
    for (final s in gradedSections) ('${s.label} (%)', 14),
    // Completeness, the same numbers as the visit page's headline strip.
    ('Questions answered', 18),
    ('Questions blank', 15),
    ('Sections skipped', 16),
    ('Sections part-filled', 19),
    ('Skipped sections', 30),
    ('Recommendations', 60),
    ('Source', 9),
    ('Submitted', 13),
    ('Edits after submit', 16),
    ('Visit ID', 22),
  ];

  final bandTotals = List<int>.filled(PopulationTemplate.bands.length, 0);
  final stockTotals = List<int>.filled(PopulationTemplate.stock.length, 0);
  var pigTotal = 0;

  final data = <List<XCell>>[];
  for (final (i, v) in rows.indexed) {
    final pct = v.scorePct;
    final sc = v.isLegacy ? null : v.score;
    final pigs = v.totalPigs;
    for (final (n, (key, _)) in PopulationTemplate.bands.indexed) {
      bandTotals[n] += v.count(key) ?? 0;
    }
    for (final (n, (key, _)) in PopulationTemplate.stock.indexed) {
      stockTotals[n] += v.count(key) ?? 0;
    }
    pigTotal += pigs ?? 0;

    // Legacy visits were never asked these questions: blank, not 0.
    final (int?, int?) q = v.isLegacy ? (null, null) : v.questionCount;
    final (qAnswered, qTotal) = q;
    final skipped = v.isLegacy ? null : v.skippedSections;
    final partFilled =
        v.isLegacy ? null : gradedSections.where((s) => v.fillOf(s) == SectionFill.partFilled).length;

    data.add([
      ..._idCells(i + 1, v),
      // Blank for legacy / unscored visits, never 0.
      XCell.number(pct),
      XCell.text(Rating.of(pct)?.label),
      XCell.number(sc?.good),
      XCell.number(sc?.of),
      for (final (key, _) in PopulationTemplate.bands) XCell.number(v.count(key)),
      for (final (key, _) in PopulationTemplate.stock) XCell.number(v.count(key)),
      XCell.number(pigs),
      // A section left out of the visit stays blank (not 0 %).
      for (final s in gradedSections) XCell.number(v.isLegacy ? null : v.scoreOf(s)?.pct),
      XCell.number(qAnswered),
      XCell.number(qTotal == null || qAnswered == null ? null : qTotal - qAnswered),
      XCell.number(skipped?.length),
      XCell.number(partFilled),
      XCell.text(skipped?.map((s) => s.label).join(', ')),
      XCell.text(v.recommendations.join(' | ')),
      XCell.text(v.sourceLabel),
      XCell.date(v.submittedAt),
      XCell.number(v.editCount == 0 ? null : v.editCount),
      XCell.text(v.id),
    ]);
  }

  // Totals under their columns: herd counts add up; scores don't (an
  // average belongs on the About sheet, not in a "total" row). Found by
  // name, so adding a column earlier can't shift the totals.
  final totals = List<XCell>.filled(columns.length, XCell.empty);
  totals[2] = XCell.bold('Total, ${rows.length} visits');
  final firstBand = columns.indexWhere((c) => c.$1 == '${PopulationTemplate.bands.first.$2} months');
  for (var n = 0; n < bandTotals.length; n++) {
    totals[firstBand + n] = XCell.number(bandTotals[n], bold: true);
  }
  for (var n = 0; n < stockTotals.length; n++) {
    totals[firstBand + bandTotals.length + n] = XCell.number(stockTotals[n], bold: true);
  }
  totals[firstBand + bandTotals.length + stockTotals.length] = XCell.number(pigTotal, bold: true);

  return XSheet(name: 'Visits', columns: columns, rows: data, totals: totals);
}

// ───────────────────────────── 2. Section sheets ─────────────────────────

/// One graded section: a row per (non-legacy) visit, a column per question.
/// A skipped section still gets its row (status "Skipped", answers blank),
/// so every section sheet has the same visits and lines up with sheet 1.
XSheet _sectionSheet(VisitSection s, List<(int, Visit)> visits) {
  // Question headers from an EMPTY section (answersFor with no data), so
  // the columns are the template's and never depend on which visits are
  // exported.
  final questions = [for (final a in answersFor(s, const {})) a.header];

  final columns = <(String, double)>[
    ..._idColumns,
    ('Status', 12),
    ('Answered', 10),
    ('Blank', 8),
    ('Score (%)', 10),
    for (final q in questions) (q, (q.length * 0.9 + 3).clamp(12, 34).toDouble()),
    ('Visit ID', 22),
  ];

  final data = <List<XCell>>[];
  for (final (n, v) in visits) {
    final answers = v.answersIn(s);
    final blank = answers.where((a) => a.isBlank).length;
    data.add([
      ..._idCells(n, v),
      XCell.text(v.fillOf(s).label),
      XCell.number(answers.length - blank),
      XCell.number(blank),
      XCell.number(v.scoreOf(s)?.pct),
      for (final a in answers) _answer(a.value),
      XCell.text(v.id),
    ]);
  }

  return XSheet(name: s.label, columns: columns, rows: data);
}

// ───────────────────────────── 3. All answers ────────────────────────────

/// One row per visit × question, every section including Population, blanks
/// included (an empty Answer), so blanks can be counted per EO, question or
/// month with a plain pivot.
XSheet _allAnswers(List<(int, Visit)> visits) {
  const columns = <(String, double)>[
    ..._idColumns,
    ('Section', 14),
    ('Section status', 14),
    ('Question', 40),
    ('Answer', 18),
    ('Unit', 9),
    ('Visit ID', 22),
  ];

  final sections = [VisitSection.population, ...gradedSections];
  final data = <List<XCell>>[];
  for (final (n, v) in visits) {
    final id = _idCells(n, v);
    for (final s in sections) {
      final status = XCell.text(v.fillOf(s).label);
      for (final a in v.answersIn(s)) {
        data.add([
          ...id,
          XCell.text(s.label),
          status,
          XCell.text(a.question),
          _answer(a.value),
          XCell.text(a.unit),
          XCell.text(v.id),
        ]);
      }
    }
  }
  return XSheet(name: 'All answers', columns: columns, rows: data);
}

// ───────────────────────────── 4. About ──────────────────────────────────

XNotes _about(
  List<Visit> rows, {
  required DateTime now,
  required String exportedBy,
  required String filters,
  required String search,
}) {
  final scores = rows.map((v) => v.scorePct).whereType<int>().toList();
  final avg = scores.isEmpty ? null : (scores.reduce((a, b) => a + b) / scores.length).round();
  final legacy = rows.where((v) => v.isLegacy).length;

  return XNotes(name: 'About', lines: [
    ('Farm visits: Piggery Evaluator', XStyles.title),
    ('Exported ${exportStamp(now)} by $exportedBy', XStyles.muted),
    ('', null),
    ('Filters: $filters', null),
    ('Search: ${search.trim().isEmpty ? 'none' : '"${search.trim()}"'}', null),
    ('Visits: ${rows.length}${legacy > 0 ? ' ($legacy legacy)' : ''}', null),
    ('Average visit score: ${avg == null ? 'n/a' : '$avg %'}'
        '${legacy > 0 ? ' (legacy visits left out: they were never scored)' : ''}', null),
    ('', null),
    ('Sheets', XStyles.bold),
    ('• Visits: one row per visit. Herd counts, scores, and completeness '
        '(questions answered / blank, sections skipped / part-filled).', null),
    ('• Production … Housing: one sheet per section, one row per visit, a column per '
        'question with the answer as the EO gave it.', null),
    ('• All answers: one row per visit and question, every section including Population. '
        'The shape for pivot tables and Power BI.', null),
    ('• "#" and "Visit ID" are the same on every sheet: use them to match rows between sheets.', null),
    ('', null),
    ('Notes', XStyles.bold),
    ('• Visit score = good answers ÷ questions answered, across all sections '
        '(the phone app\'s rule). Ratings: 85+ Excellent, 70–84 Good, 50–69 Fair, under 50 Poor.', null),
    ('• "Scored answers" counts scored questions only; "Questions answered" counts every '
        'question in the 7 graded sections (Population and Recommendations not included).', null),
    ('• Section status: Filled = every question answered; Part-filled = some; '
        'Skipped = nothing entered.', null),
    ('• An empty answer cell means the EO left that question blank. Blank is never 0.', null),
    ('• A section left blank on the visit is blank in its score column, not 0 %.', null),
    ('• Legacy visits (imported from the old app) have herd counts only: they appear on '
        'Visits, not on the section sheets or All answers.', null),
    ('• Farmer, PF, county and sub-county are as recorded ON the visit day.', null),
    ('• Drafts are never included.', null),
    ('', null),
    ("This file holds farmers' personal data. Keep it inside FCL and delete "
        'copies you no longer need.', XStyles.flag),
  ]);
}