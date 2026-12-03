import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/models/farmer.dart';

/// Bulk "assign to EO" (handoff 1 Dec §3; admins only).
///
/// Changes only who looks after the farmer now: assigned_eo_uid and
/// assigned_eo_name, plus who did it and when. Visits are NOT touched:
/// each keeps the EO who made it (history doesn't move), exactly like a
/// farmer moving county.
///
/// Unassigned is written as assigned_eo_uid: null / 'Unassigned', never
/// '' (handoff §3: onVisitWritten's claim looks for a falsy uid, and the
/// import wrote null).
///
/// Admins may update any farmer field except summary under the rules, so
/// this runs from the browser. Each write fires onFarmerWritten, which
/// leaves at its first check (nothing about a PF changed).
class FarmerAssign {
  FarmerAssign._();

  /// Firestore allows 500 writes per batch; 400 leaves headroom.
  static const _perBatch = 400;

  /// Moves [farmers] to [eoUid] / [eoName] ([eoUid] null = Unassigned).
  /// Farmers already with that EO are skipped (no pointless writes).
  /// Batches run one after another; [onProgress] gets (done, total) after
  /// each. If a batch fails, the ones before it have already been saved:
  /// the error says how many, and running it again finishes the rest
  /// (those already moved are skipped).
  static Future<int> assign(
    List<Farmer> farmers, {
    required String? eoUid,
    required String eoName,
    required String by,
    void Function(int done, int total)? onProgress,
  }) async {
    final target = eoUid ?? '';
    final todo = [for (final f in farmers) if (f.assignedEoUid != target) f];
    final db = FirebaseFirestore.instance;
    var done = 0;
    onProgress?.call(0, todo.length);
    for (var i = 0; i < todo.length; i += _perBatch) {
      final chunk = todo.skip(i).take(_perBatch);
      final batch = db.batch();
      for (final f in chunk) {
        batch.update(db.collection('farmers').doc(f.id), {
          'assigned_eo_uid': eoUid, // null for Unassigned, on purpose
          'assigned_eo_name': eoUid == null ? 'Unassigned' : eoName,
          'assigned_at': FieldValue.serverTimestamp(),
          'assigned_by': by,
        });
      }
      try {
        await batch.commit();
      } catch (e) {
        throw AssignError(done, todo.length, '$e');
      }
      done += chunk.length;
      onProgress?.call(done, todo.length);
    }
    return done;
  }
}

class AssignError implements Exception {
  AssignError(this.done, this.total, this.cause);
  final int done;
  final int total;
  final String cause;

  @override
  String toString() => done == 0
      ? "Nothing was moved: $cause"
      : 'Moved $done of $total before an error ($cause). Run it again to move the rest.';
}