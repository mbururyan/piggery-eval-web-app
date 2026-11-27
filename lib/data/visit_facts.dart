import '../core/constants/visit_template.dart';
import '../core/models/visit.dart';

/// Web-only read-outs from a visit, used by the Visits table and its
/// export. An extension in the web's own file, so the copied model in
/// lib/core stays identical to the phone's.
extension VisitFacts on Visit {
  /// Imported from the old app / paper (no answers, no score).
  bool get isLegacy => data['source'] == 'legacy';

  String get sourceLabel => isLegacy ? 'Legacy' : 'App';

  /// One population figure on this visit (an age band, sows, gilts or
  /// boars), or null if the section is missing.
  int? count(String key) => (section(VisitSection.population)?[key] as num?)?.toInt();

  /// Every pig counted on this visit: the 8 age bands plus sows, gilts
  /// and boars, the same sum as the phone's "pigs per farm". Null with no
  /// population section at all.
  int? get totalPigs {
    final p = section(VisitSection.population);
    if (p == null) return null;
    return PopulationTemplate.allKeys.fold<int>(0, (n, k) => n + ((p[k] as num?)?.toInt() ?? 0));
  }

  /// The visit's score worked out from its answers (the phone's rule), or
  /// null when nothing was scored. Legacy visits are always null, never 0:
  /// they must not drag averages down.
  int? get scorePct => isLegacy ? null : score.pct;
}