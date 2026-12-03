import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/visit_template.dart';
import '../core/models/visit.dart';
import 'visit_facts.dart';

/// An admin's correction to a visit, or its deletion (step 10, 3 Dec).
///
/// Same shapes as the phone's VisitService:
///  • each section is ONE top-level map, replaced whole, holding only the
///    answers given (a blank question is an absent key, never null) plus
///    'remark';
///  • a section left with nothing in it is removed (FieldValue.delete), so
///    it reads "not filled in", exactly as if the EO had skipped it;
///  • a submitted visit's score_pct and scores_by_section are worked out
///    again from the NEW answers in the same write (the phone's
///    _scoreFields), so the stored score can't disagree with the answers.
///    Drafts and legacy visits have no stored score, as on the phone.
///
/// Recorded as admin_edited_at / admin_edited_by (Ryan, 3 Dec): the EO's
/// own edit_count / edited_at stay about the EO.
///
/// The rules let admins update any visit and (rules v6) delete one. Both
/// fire onVisitWritten, which recalculates the farmer's summary from the
/// visits that are left (a delete included: it reads the "before" side).
class VisitEdits {
  VisitEdits._();

  static DocumentReference<Map<String, dynamic>> _doc(String id) =>
      FirebaseFirestore.instance.collection('visits').doc(id);

  /// True when a section map has no answer and no remark.
  static bool isEmptySection(Map<String, dynamic>? m) =>
      m == null || m.entries.every((e) => e.key == 'remark' && (e.value as String? ?? '').trim().isEmpty);

  /// The visit as it will be after the edit: used for the live score on
  /// the edit page and for the stored scores on save, so the two agree.
  static Visit preview(Visit before, Map<VisitSection, Map<String, dynamic>> sections) => before.withFields({
        for (final e in sections.entries) e.key.key: isEmptySection(e.value) ? null : e.value,
      });

  static Future<void> save({
    required Visit before,
    required DateTime visitDate,
    required Map<VisitSection, Map<String, dynamic>> sections,
    required List<String> recommendations,
    required String by,
  }) {
    final after = preview(before, sections);
    final scored = !before.isDraft && !before.isLegacy;
    final day = DateTime(visitDate.year, visitDate.month, visitDate.day);
    final old = before.visitDate;
    final dateChanged = day != DateTime(old.year, old.month, old.day);

    return _doc(before.id).update({
      // Keeps the time of day it had; only the day changes.
      if (dateChanged)
        'visit_date': Timestamp.fromDate(DateTime(day.year, day.month, day.day, old.hour, old.minute)),
      for (final e in sections.entries)
        if (!isEmptySection(e.value))
          e.key.key: _clean(e.value)
        else if (before.section(e.key) != null)
          e.key.key: FieldValue.delete(),
      // Max 5, blanks dropped: the phone's rule.
      if (!before.isLegacy || recommendations.isNotEmpty)
        'recommendations': recommendations.map((r) => r.trim()).where((r) => r.isNotEmpty).take(5).toList(),
      if (scored) ...{
        'score_pct': after.score.pct,
        'scores_by_section': {
          for (final s in VisitSection.values)
            if (after.scoreOf(s) case final sc?) s.key: sc.toMap(),
        },
      },
      'updated_at': FieldValue.serverTimestamp(),
      'admin_edited_at': FieldValue.serverTimestamp(),
      'admin_edited_by': by,
    });
  }

  /// Blank answers are absent keys, never null (handoff: blank = absent).
  static Map<String, dynamic> _clean(Map<String, dynamic> m) => {
        for (final e in m.entries)
          if (e.value != null && !(e.value is String && e.key != 'remark' && (e.value as String).trim().isEmpty))
            e.key: e.value is String ? (e.value as String).trim() : e.value,
      };

  /// Permanent (Ryan, 3 Dec): no copy is kept.
  static Future<void> delete(String visitId) => _doc(visitId).delete();
}