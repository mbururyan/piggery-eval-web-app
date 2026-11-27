import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../core/models/farmer.dart';
import '../services/session.dart';
import 'filters.dart';

/// One EO in the filter list.
class EoOption {
  const EoOption({required this.uid, required this.name, this.active = true});

  final String uid;
  final String name;

  /// false for deactivated accounts. They stay in the list: their farmers
  /// and old visits still point at them.
  final bool active;
}

/// The web app's live copy of the data every page works from.
///
/// One listener per collection for the whole session, shared by every
/// page, so moving between pages costs NO extra Firestore reads. Firestore
/// charges once for the first load, then only for documents that change
/// (an EO submits a visit, the Cloud Function refreshes a summary).
///
/// Scope follows the role, set once at sign-in:
///  - admin: every farmer, and the list of EOs for the filter;
///  - EO: only farmers assigned to them (read-only pages, no exports).
///
/// Started and stopped by the session (see [bindTo]), so signing out drops
/// every listener and nothing from one person's session leaks into the next.
class DataStore extends ChangeNotifier {
  DataStore._();
  static final instance = DataStore._();

  final _db = FirebaseFirestore.instance;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _farmerSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _userSub;
  String? _boundUid;

  List<Farmer> _farmers = const [];
  List<EoOption> _eoUsers = const [];

  /// True until the first farmers snapshot arrives.
  bool farmersLoading = true;

  /// A message for the page if the farmers listener failed.
  String? farmersError;

  List<Farmer> get farmers => _farmers;

  // ── derived lists for the filter bar, rebuilt when farmers change ────

  List<EoOption> _eos = const [];
  List<String> _counties = const [];
  Map<String, List<String>> _subcountiesByCounty = const {};

  /// Every EO a farmer can belong to, A–Z.
  List<EoOption> get eos => _eos;

  /// Counties that actually appear on farmers, A–Z. "" = no location.
  List<String> get counties => _counties;

  /// Sub-counties for [county] (or for every county when null), A–Z.
  List<String> subcountiesFor(String? county) {
    if (county != null) return _subcountiesByCounty[county.toLowerCase()] ?? const [];
    final all = <String>{for (final l in _subcountiesByCounty.values) ...l}.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return all;
  }

  String? eoName(String uid) {
    for (final e in _eos) {
      if (e.uid == uid) return e.name;
    }
    return null;
  }

  /// Call once from main(). Follows the session from then on.
  void bindTo(Session session) {
    void follow() {
      final user = session.status == SessionStatus.ready ? session.user : null;
      if (user?.uid == _boundUid) return; // nothing changed for us
      _stop();
      if (user != null) _start(user);
    }

    session.addListener(follow);
    follow();
  }

  void _start(WebUser user) {
    _boundUid = user.uid;
    farmersLoading = true;
    farmersError = null;
    notifyListeners();

    Query<Map<String, dynamic>> farmersQuery = _db.collection('farmers');
    if (!user.isAdmin) {
      // Same field the phone's "My farmers" uses. EOs never even download
      // other EOs' farmers on the web.
      farmersQuery = farmersQuery.where('assigned_eo_uid', isEqualTo: user.uid);
    }
    _farmerSub = farmersQuery.snapshots().listen(
      (snap) {
        _farmers = snap.docs.map(Farmer.fromDoc).toList();
        farmersLoading = false;
        farmersError = null;
        _rebuildDerived();
        notifyListeners();
      },
      onError: (Object e) {
        farmersLoading = false;
        farmersError = _friendly(e);
        notifyListeners();
      },
    );

    if (user.isAdmin) {
      // The users list is admin-only under the rules, which is fine: only
      // admins see the EO filter.
      _userSub = _db.collection('users').where('role', isEqualTo: 'eo').snapshots().listen(
        (snap) {
          _eoUsers = [
            for (final d in snap.docs)
              EoOption(
                uid: d.id,
                name: (d.data()['full_name'] as String?)?.trim().isNotEmpty == true
                    ? (d.data()['full_name'] as String).trim()
                    : (d.data()['username'] as String? ?? d.id),
                active: d.data()['active'] != false,
              ),
          ];
          _rebuildDerived();
          notifyListeners();
        },
        // Not fatal: the EO list falls back to names on the farmers.
        onError: (Object _) {},
      );
    } else {
      _eoUsers = [EoOption(uid: user.uid, name: user.fullName)];
    }
  }

  void _stop() {
    _farmerSub?.cancel();
    _userSub?.cancel();
    _farmerSub = null;
    _userSub = null;
    _boundUid = null;
    _farmers = const [];
    _eoUsers = const [];
    _eos = const [];
    _counties = const [];
    _subcountiesByCounty = const {};
    farmersLoading = true;
    farmersError = null;
    // Filters belong to a session: the next person starts clean.
    Filters.instance.clear();
    notifyListeners();
  }

  void _rebuildDerived() {
    // EOs: the user accounts, plus anyone farmers are assigned to who has
    // no account doc (shouldn't happen, but a farmer must never become
    // un-filterable because of it).
    final byUid = {for (final e in _eoUsers) e.uid: e};
    for (final f in _farmers) {
      if (f.assignedEoUid.isNotEmpty && !byUid.containsKey(f.assignedEoUid)) {
        byUid[f.assignedEoUid] = EoOption(
          uid: f.assignedEoUid,
          name: f.assignedEoName.isEmpty ? f.assignedEoUid : f.assignedEoName,
        );
      }
    }
    _eos = byUid.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    // Counties and sub-counties as typed on farmers. Grouped ignoring case
    // and spaces ("kiambu " and "Kiambu" are one), shown as first seen.
    final counties = <String, String>{};
    final subs = <String, Map<String, String>>{};
    for (final f in _farmers) {
      final c = f.location.county.trim();
      counties.putIfAbsent(c.toLowerCase(), () => c);
      final s = f.location.subcounty.trim();
      if (s.isNotEmpty) {
        subs.putIfAbsent(c.toLowerCase(), () => {}).putIfAbsent(s.toLowerCase(), () => s);
      }
    }
    int az(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
    _counties = counties.values.toList()..sort(az);
    _subcountiesByCounty = {
      for (final e in subs.entries) e.key: e.value.values.toList()..sort(az),
    };
  }

  String _friendly(Object e) {
    if (e is FirebaseException) {
      switch (e.code) {
        case 'permission-denied':
          return 'Your account isn\'t allowed to read this data.';
        case 'unavailable':
          return 'No connection to the database. It will retry by itself.';
        // A missing composite index. The message holds the link that
        // creates it, so show it whole.
        case 'failed-precondition':
          return e.message ?? 'The database needs an index for this view.';
      }
      return e.message ?? e.code;
    }
    return e.toString();
  }
}