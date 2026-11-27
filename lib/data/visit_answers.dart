import '../core/constants/visit_template.dart';
import '../core/models/visit.dart';

/// Every question of a visit with the EO's answer, in the form's order,
/// worked out from the same templates the phone uses. ONE place that
/// decides what a question is and when it's blank, so the visit page's
/// "3 left blank" and the Excel export can never disagree.
///
/// Web-only (an extension, like visit_facts.dart), so the copied model in
/// lib/core stays identical to the phone's.

/// One question and its answer as the EO gave it.
class VisitAnswer {
  const VisitAnswer(this.question, this.value, {this.unit});

  /// As on the form: "Piglets", "Average born alive", "0–1 months".
  final String question;

  /// A String for picked answers ("Needs attention", "Yes", "Large
  /// White"), a num for figures (12, 4.5), null when left blank.
  final Object? value;

  /// For figures: "kg", "%", "piglets". Null otherwise.
  final String? unit;

  bool get isBlank => value == null;

  /// "Finish weight (kg)": the column name in exports.
  String get header => unit == null ? question : '$question ($unit)';
}

/// How much of a section the EO filled in.
enum SectionFill {
  filled('Filled'),
  partFilled('Part-filled'),
  skipped('Skipped');

  const SectionFill(this.label);
  final String label;
}

/// The seven graded sections, in the form's order. Population is required
/// (always full on a submitted visit) and Recommendations aren't
/// questions, so completeness is counted on these only.
const gradedSections = [
  VisitSection.production,
  VisitSection.biosecurity,
  VisitSection.herdHealth,
  VisitSection.records,
  VisitSection.feeds,
  VisitSection.breeding,
  VisitSection.housing,
];

/// Every question of section [s] with its answer from the stored section
/// map [d]. Pass an empty map for the bare question list (the export's
/// column headers). Empty for Recommendations (a list, not questions).
List<VisitAnswer> answersFor(VisitSection s, Map<String, dynamic> d) {
  switch (s) {
    case VisitSection.closeOut:
      return const [];

    case VisitSection.population:
      return [
        for (final (k, label) in PopulationTemplate.stock) VisitAnswer(label, d[k] as num?),
        for (final (k, label) in PopulationTemplate.bands) VisitAnswer('$label months', d[k] as num?),
      ];

    case VisitSection.production:
      return [
        for (final k in ProductionTemplate.kpis) VisitAnswer(k.label, d[k.id] as num?, unit: k.unit),
      ];

    case VisitSection.breeding:
      final breed = d['breed'] as String?;
      final other = (d['breed_other'] as String?)?.trim() ?? '';
      return [
        // "Other" shows the breed the EO typed; "Other" with nothing
        // typed counts as blank (the phone's rule).
        VisitAnswer(
          'Breed',
          breed == null || breed.isEmpty
              ? null
              : breed == 'Other'
                  ? (other.isEmpty ? null : other)
                  : breed,
        ),
        VisitAnswer('Highest parity', d['highest_parity'] as num?),
        for (final (id, label, _) in BreedingTemplate.yesNoRows)
          VisitAnswer(label, d[id] is bool ? (d[id] == true ? 'Yes' : 'No') : null),
      ];

    default:
      final t = VisitTemplates.checklistFor(s)!;
      return [for (final r in t.rows) VisitAnswer(r.label, t.optionFor(r, d[r.id])?.label)];
  }
}

extension VisitAnswers on Visit {
  /// Every question of section [s] on this visit, answered or not.
  List<VisitAnswer> answersIn(VisitSection s) => answersFor(s, section(s) ?? const {});

  /// The blank questions of [s] by name, and how many questions it has.
  (List<String> blank, int total) blanksIn(VisitSection s) {
    final all = answersIn(s);
    return ([for (final a in all) if (a.isBlank) a.question], all.length);
  }

  /// Skipped = nothing at all saved; filled = every question answered;
  /// anything between is part-filled (a remark alone counts as started,
  /// as on the phone).
  SectionFill fillOf(VisitSection s) => switch (stateOf(s)) {
        SectionState.notStarted => SectionFill.skipped,
        SectionState.done => SectionFill.filled,
        SectionState.inProgress => SectionFill.partFilled,
      };

  /// Questions answered and asked across the seven graded sections.
  (int answered, int total) get questionCount {
    var answered = 0, total = 0;
    for (final s in gradedSections) {
      final all = answersIn(s);
      total += all.length;
      answered += all.where((a) => !a.isBlank).length;
    }
    return (answered, total);
  }

  /// Graded sections left out entirely.
  List<VisitSection> get skippedSections =>
      [for (final s in gradedSections) if (fillOf(s) == SectionFill.skipped) s];
}