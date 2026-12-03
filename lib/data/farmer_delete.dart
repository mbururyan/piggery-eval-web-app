import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/models/farmer.dart';

/// Deleting a farmer (3 Dec; admins only, rules v7). For duplicates and
/// test farms. The admin picks one of two ways when the farmer has visits
/// (Ryan: "prompted to merge or straight up delete everything"):
///
///  • MERGE: their visits move to the real farmer [into] (farmer_id, and
///    the farmer name and PF copied onto each visit, so they read as that
///    farmer's), then this farmer is deleted. Nothing is lost. If this
///    farmer had a PF and [into] has none, the PF moves across too.
///  • DELETE EVERYTHING: the farmer and every visit of theirs, for good.
///
/// Either way the farmer's pf_numbers lock is released, so the PF is free
/// again. onVisitWritten recalculates [into]'s summary from the moved
/// visits by itself.
class FarmerDelete {
  FarmerDelete._();

  static final _db = FirebaseFirestore.instance;

  /// Firestore allows 500 writes per batch.
  static const _perBatch = 400;

  static Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _visitsOf(String farmerId) async =>
      (await _db.collection('visits').where('farmer_id', isEqualTo: farmerId).get()).docs;

  /// How many visits (drafts included) point at this farmer.
  static Future<int> visitCount(String farmerId) async => (await _visitsOf(farmerId)).length;

  static Future<void> _inBatches(List<void Function(WriteBatch)> writes) async {
    for (var i = 0; i < writes.length; i += _perBatch) {
      final batch = _db.batch();
      for (final w in writes.skip(i).take(_perBatch)) {
        w(batch);
      }
      await batch.commit();
    }
  }

  /// The farmer, their lock, and every visit of theirs. The farmer goes in
  /// the LAST batch, so if anything fails part-way the farmer is still
  /// there and running it again finishes the job.
  static Future<void> deleteEverything(Farmer f) async {
    final visits = await _visitsOf(f.id);
    await _inBatches([
      for (final d in visits) (b) => b.delete(d.reference),
    ]);
    final last = _db.batch();
    if (f.pfNumber != null) last.delete(_db.collection('pf_numbers').doc(f.pfNumber));
    last.delete(_db.collection('farmers').doc(f.id));
    await last.commit();
  }

  /// Moves every visit to [into], then deletes [f]. Visits first, farmer
  /// last, for the same reason as above.
  static Future<void> mergeInto(Farmer f, Farmer into, {required String by}) async {
    if (f.id == into.id) throw ArgumentError("Can't merge a farmer into themselves.");
    final visits = await _visitsOf(f.id);
    // The PF follows the visits when the real farmer has none.
    final pf = into.pfNumber ?? f.pfNumber;
    await _inBatches([
      for (final d in visits)
        (b) => b.update(d.reference, {
              'farmer_id': into.id,
              'farmer_name': into.name,
              'pf_number': pf,
              'merged_from': f.id,
              'merged_by': by,
              'merged_at': FieldValue.serverTimestamp(),
            }),
    ]);

    final last = _db.batch();
    final locks = _db.collection('pf_numbers');
    if (f.pfNumber != null) last.delete(locks.doc(f.pfNumber));
    last.delete(_db.collection('farmers').doc(f.id));
    await last.commit();

    // Separate from the delete: a lock can't be released and claimed for
    // someone else in one save under the rules (that would be an update).
    if (into.pfNumber == null && f.pfNumber != null) {
      final give = _db.batch();
      give.set(locks.doc(f.pfNumber), {'farmer_id': into.id});
      give.update(_db.collection('farmers').doc(into.id), {
        'pf_number': f.pfNumber,
        'status': 'active',
        'pf_reported': FieldValue.delete(),
        'pf_clash': FieldValue.delete(),
        'needs_update': FieldValue.arrayRemove(['pf']),
        'updated_at': FieldValue.serverTimestamp(),
      });
      await give.commit();
    }
  }
}