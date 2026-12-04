import '../core/constants/visit_template.dart';
import '../core/models/visit.dart';
import '../core/services/analytics.dart';

/// The Farm practices page's per-question numbers (27 Nov).
///
/// Counted per FARM, not per answer: each farm's latest answer to each
/// question in the period. A farm visited three times this month counts
/// once, as it stands now. (Weakest questions, by contrast, counts every
/// answer: the phone's rule, kept so the two can be compared.)

/// One question across the farms: how many answered good, fair (amber)
/// and not good.
class QuestionMix {
  QuestionMix(this.id, this.label, {this.scored = true});

  /// The field name in stored visits ("fcl_feeds", "uses_ai"), so a page
  /// can pick one question out without matching on its wording.
  final String id;
  final String label;

  /// False for the questions that don't count towards the score (30 Nov:
  /// commercial feeds, FCL feeding programme, breed source, AI, sales to
  /// FCL). The heat table shows their answers in grey instead of as
  /// good / fair / poor (4 Dec), so "100% good" never appears for them.
  final bool scored;
  int good = 0;
  int fair = 0;
  int poor = 0;

  /// Farms per answer as worded on the form ("Yes" → 3, "No" → 1), in
  /// the order first seen. For the unscored rows.
  final Map<String, int> answers = {};

  int get farms => good + fair + poor;

  /// Share of farms with the good answer, 0–100; null with no answers.
  int? get goodPct => farms == 0 ? null : (100 * good / farms).round();
}

/// One section: its combined score in the period (every answer, the
/// phone's rule) and every question's farm mix, in the form's order.
class SectionMix {
  SectionMix(this.section, this.score, this.questions);

  final VisitSection section;

  /// Null when nothing in the section was scored in the period.
  final Score? score;
  final List<QuestionMix> questions;

  /// Farms that answered at least one question.
  int farms = 0;

  /// One question by its stored field name.
  QuestionMix question(String id) => questions.firstWhere((q) => q.id == id);
}

/// The six practice sections, in the form's order.
const practiceSections = [
  VisitSection.biosecurity,
  VisitSection.herdHealth,
  VisitSection.records,
  VisitSection.feeds,
  VisitSection.breeding,
  VisitSection.housing,
];

/// [visits]: counting visits, already narrowed by the filters. [range]:
/// the selected period.
List<SectionMix> practiceMix(List<Visit> visits, DateRange range) {
  final inRange = visits.where((v) => range.contains(v.visitDate)).toList()
    ..sort((a, b) => b.visitDate.compareTo(a.visitDate)); // newest first

  return [
    for (final s in practiceSections) _section(s, inRange),
  ];
}

SectionMix _section(VisitSection s, List<Visit> newestFirst) {
  final total = newestFirst.map((v) => v.scoreOf(s)).whereType<Score>().fold(const Score(0, 0), (a, b) => a + b);

  // (id, label, scored?, read one visit's answer as (tone, wording), or
  // null if unanswered)
  final List<(String, String, bool, (Tone, String)? Function(Visit))> rows;
  if (s == VisitSection.breeding) {
    // Yes/No rows only (the breed itself is on the Overview's Herd row).
    // A row that isn't scored has its No as fair (amber), not poor, as on
    // the phone. Which rows: BreedingTemplate.yesNoRows' third value (30
    // Nov: source of breeds and AI unscored, synchronisation scored).
    rows = [
      for (final (id, label, scored) in BreedingTemplate.yesNoRows)
        (
          id,
          label,
          scored,
          (Visit v) => switch (v.section(s)?[id]) {
                true => (Tone.good, 'Yes'),
                false => (scored ? Tone.bad : Tone.warn, 'No'),
                _ => null,
              },
        ),
    ];
  } else {
    final t = VisitTemplates.checklistFor(s)!;
    rows = [
      for (final r in t.rows)
        (
          r.id,
          r.label,
          r.scored,
          (Visit v) => switch (t.optionFor(r, v.section(s)?[r.id])) {
                final o? => (o.tone, o.label),
                null => null,
              },
        ),
    ];
  }

  final mixes = [for (final (id, label, scored, _) in rows) QuestionMix(id, label, scored: scored)];
  final farmsAnswering = <String>{};
  for (final (i, (_, _, _, read)) in rows.indexed) {
    final seen = <String>{};
    for (final v in newestFirst) {
      final answer = read(v);
      // A farm's LATEST answer to this question: the first one found,
      // skipping visits where it was left blank.
      if (answer == null || !seen.add(v.farmerId)) continue;
      farmsAnswering.add(v.farmerId);
      final (tone, wording) = answer;
      mixes[i].answers[wording] = (mixes[i].answers[wording] ?? 0) + 1;
      switch (tone) {
        case Tone.good:
          mixes[i].good++;
        case Tone.warn:
          mixes[i].fair++;
        case Tone.bad:
          mixes[i].poor++;
      }
    }
  }

  return SectionMix(s, total.of == 0 ? null : total, mixes)..farms = farmsAnswering.length;
}