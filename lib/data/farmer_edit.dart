import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/models/farmer.dart';
import '../core/utils/formatters.dart';
import '../core/utils/search_tokens.dart';

/// An admin's edit to one farmer from the web (step 10, 3 Dec).
///
/// Writes the same fields, in the same shapes, as the phone's
/// FarmerService.update and changePf, so a farmer edited here and one
/// edited on a phone can't drift apart:
///  • name also rebuilds name_lower and search_tokens (phone search);
///  • mobile in the one canonical shape (Formatters.normalizePhone);
///  • blanks stored as null, emails lower-case;
///  • a PF change is ONE batch: release the old pf_numbers lock, claim the
///    new one, update the farmer. Claiming a lock someone else holds is
///    refused by the rules, so the whole batch fails and nothing changes.
///
/// Admins may update any farmer field except summary under the rules.
/// Old visits keep the name, PF and place they were made under.
class FarmerEdits {
  FarmerEdits._();

  static final _db = FirebaseFirestore.instance;
  static CollectionReference<Map<String, dynamic>> get _farmers => _db.collection('farmers');

  // ───────────────────────────── PF ──────────────────────────────────────

  /// The phone's rule: "pf 10432", "10432", " PF10432 " → "PF10432".
  static String? normalizePf(String? raw) {
    final t = (raw ?? '').replaceAll(RegExp(r'\s'), '').toUpperCase();
    if (t.isEmpty) return null;
    return RegExp(r'^\d+$').hasMatch(t) ? 'PF$t' : t;
  }

  static bool isValidPf(String pf) => RegExp(r'^PF\d{5}$').hasMatch(pf);

  /// Who holds [pf] now, from the server (never the cache). Null = free,
  /// or held by [exceptFarmerId] (the farmer being edited).
  static Future<String?> pfHeldBy(String pf, {required String exceptFarmerId}) async {
    final lock = await _db.collection('pf_numbers').doc(pf).get(const GetOptions(source: Source.server));
    if (!lock.exists) return null;
    final owner = lock.data()?['farmer_id'] as String?;
    if (owner == null || owner == exceptFarmerId) return null;
    final f = await _farmers.doc(owner).get();
    return (f.data()?['name'] as String?) ?? 'another farmer';
  }

  /// PF review's "Give": claims [pf] for [f] (who has none). One batch:
  /// the lock and the farmer. A lock that already exists makes the rules
  /// refuse the whole batch (that would be an update), so a PF can never
  /// be taken from someone this way.
  static Future<void> givePf(Farmer f, String pf, {required String by}) {
    final batch = _db.batch();
    batch.set(_db.collection('pf_numbers').doc(pf), {'farmer_id': f.id});
    batch.update(_farmers.doc(f.id), {
      'pf_number': pf,
      'status': 'active',
      'pf_reported': FieldValue.delete(),
      'pf_clash': FieldValue.delete(),
      'needs_update': FieldValue.arrayRemove(['pf']),
      'updated_at': FieldValue.serverTimestamp(),
      'admin_edited_at': FieldValue.serverTimestamp(),
      'admin_edited_by': by,
    });
    return batch.commit();
  }

  /// A clash settled in the holder's favour: the reporter goes back to
  /// waiting for a PF (the flag and the clash note go).
  static Future<void> dismissClash(Farmer f, {required String by}) => _farmers.doc(f.id).update({
        'pf_clash': FieldValue.delete(),
        'needs_update': FieldValue.arrayRemove(['pf']),
        'updated_at': FieldValue.serverTimestamp(),
        'admin_edited_at': FieldValue.serverTimestamp(),
        'admin_edited_by': by,
      });

  /// A clash settled the other way: [holder] gives up [pf] (back to
  /// waiting for a PF), then [to] gets it. Two saves, because the rules
  /// won't release a lock and claim it for someone else in one; if the
  /// second fails (someone else grabbed the PF in between), [holder] is
  /// left waiting and the error says so.
  static Future<void> movePf(Farmer holder, Farmer to, String pf, {required String by}) async {
    final release = _db.batch();
    release.delete(_db.collection('pf_numbers').doc(pf));
    release.update(_farmers.doc(holder.id), {
      'pf_number': null,
      'status': 'pending_pf',
      'updated_at': FieldValue.serverTimestamp(),
      'admin_edited_at': FieldValue.serverTimestamp(),
      'admin_edited_by': by,
    });
    await release.commit();
    try {
      await givePf(to, pf, by: by);
    } catch (e) {
      throw StateError('$pf was taken from ${holder.name} but could not be given to ${to.name} ($e). '
          'Give it again from Waiting for a PF.');
    }
  }

  // ───────────────────────────── duplicates ──────────────────────────────

  /// Other farmers with the same phone or ID number: a warning, not a
  /// block (relatives share phones), like the phone's registration check.
  static Future<List<String>> lookalikes({
    required String mobile,
    String? idNumber,
    required String exceptFarmerId,
  }) async {
    final hits = <String, String>{};
    Future<void> look(String field, String value, String why) async {
      final snap = await _farmers.where(field, isEqualTo: value).limit(5).get();
      for (final d in snap.docs) {
        if (d.id == exceptFarmerId) continue;
        hits.putIfAbsent(d.id, () => '${d.data()['name'] ?? d.id} ($why)');
      }
    }

    final phone = Formatters.normalizePhone(mobile);
    if (phone.isNotEmpty) await look('mobile', phone, 'same phone');
    final id = idNumber?.trim() ?? '';
    if (id.isNotEmpty) await look('id_number', id, 'same ID number');
    return hits.values.toList();
  }

  // ───────────────────────────── needs_update ────────────────────────────

  /// What's still missing after the edit. Stricter than the phone on
  /// purpose: the phone clears "id" when the EO saves even with it blank
  /// (they were asked once), but an admin opening the form to change the
  /// EO hasn't answered anything, so here a tag goes only when the field
  /// is actually filled. "pf" goes when a PF is set.
  static List<String> remainingNeeds(
    List<String> before, {
    required FarmerLocation location,
    required String mobile,
    required String? idNumber,
    required String? pf,
  }) =>
      before.where((n) {
        switch (n) {
          case 'location':
            return location.county.isEmpty || location.subcounty.isEmpty;
          case 'phone':
            return mobile.trim().isEmpty;
          case 'id':
            return (idNumber ?? '').trim().isEmpty;
          case 'pf':
            return pf == null;
          default:
            return true; // unknown tags are left for someone to look at
        }
      }).toList();

  // ───────────────────────────── save ────────────────────────────────────

  /// [pf]: already normalised, or null for none. [eoUid] null = Unassigned.
  static Future<void> save({
    required Farmer existing,
    required String name,
    required String mobile,
    required String? idNumber,
    required String? email,
    required FarmerLocation location,
    required String? pf,
    required String? eoUid,
    required String eoName,
    required String by,
  }) {
    String? blank(String? v) => (v == null || v.trim().isEmpty) ? null : v.trim();
    final pfChanged = pf != existing.pfNumber;
    final eoChanged = (eoUid ?? '') != existing.assignedEoUid;
    final phone = Formatters.normalizePhone(mobile);
    final id = blank(idNumber);

    final batch = _db.batch();
    if (pfChanged) {
      final locks = _db.collection('pf_numbers');
      if (existing.pfNumber != null) batch.delete(locks.doc(existing.pfNumber));
      // set on a lock that exists is an update, which the rules refuse:
      // that's what stops a PF being taken from another farmer.
      if (pf != null) batch.set(locks.doc(pf), {'farmer_id': existing.id});
    }
    batch.update(_farmers.doc(existing.id), {
      'name': name.trim(),
      'name_lower': name.trim().toLowerCase(),
      // Rebuilt on every edit: a corrected name must stay findable.
      'search_tokens': SearchTokens.forName(name),
      'id_number': id,
      'mobile': phone,
      'email': blank(email)?.toLowerCase(),
      'location': location.toMap(),
      'needs_update': remainingNeeds(existing.needsUpdate, location: location, mobile: phone, idNumber: id, pf: pf),
      if (pfChanged) ...{
        'pf_number': pf,
        'status': pf == null ? 'pending_pf' : 'active',
        // A reported or clashing PF is settled by the admin's choice.
        'pf_reported': FieldValue.delete(),
        'pf_clash': FieldValue.delete(),
      },
      if (eoChanged) ...{
        'assigned_eo_uid': eoUid, // null for Unassigned, on purpose
        'assigned_eo_name': eoUid == null ? 'Unassigned' : eoName,
        'assigned_at': FieldValue.serverTimestamp(),
        'assigned_by': by,
      },
      'updated_at': FieldValue.serverTimestamp(),
      'admin_edited_at': FieldValue.serverTimestamp(),
      'admin_edited_by': by,
    });
    return batch.commit();
  }
}