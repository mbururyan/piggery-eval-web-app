import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../core/models/farmer.dart';
import '../core/models/visit.dart';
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

/// The web app's live copy of the data every page works from: farmers
/// (all of them, or the EO's own) and visits (for the chosen dates).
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
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _visitSub;
  String? _boundUid;
  WebUser? _user;

  /// The date range the visits listener was opened for, as text, so a
  /// filter change that doesn't move the dates (an EO or a county) doesn't
  /// reopen it and re-read every visit.
  String? _visitRangeKey;

  List<Farmer> _farmers = const [];
  List<EoOption> _eoUsers = const [];

  /// PF clashes the Cloud Function flagged (farmer id → the PF they
  /// reported and the farmer who holds it). Read from the same farmer
  /// snapshot, so no extra reads; kept here because the copied Farmer
  /// model (identical to the phone's) has no field for it.
  Map<String, ({String pf, String heldBy})> _pfClashes = const {};
  Map<String, ({String pf, String heldBy})> get pfClashes => _pfClashes;

  /// One farmer by id, or null (for "held by" names and merge targets).
  Farmer? farmerById(String id) => _byId[id];
  Map<String, Farmer> _byId = const {};

  /// True until the first farmers snapshot arrives.
  bool farmersLoading = true;

  /// A message for the page if the farmers listener failed.
  String? farmersError;

  List<Farmer> get farmers => _farmers;

  List<Visit> _visits = const [];

  /// True until the first visits snapshot for the current dates arrives.
  bool visitsLoading = true;
  String? visitsError;

  /// Counting visits in the chosen date range, newest first: submitted
  /// ones and imported legacy ones. Drafts never count (handoff §4).
  List<Visit> get visits => _visits;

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
    // The filter's "Unassigned" choice: named here so the top bar, the
    // filter chip and export "About" sheets all say it the same way.
    if (uid == Filters.unassigned) return 'Unassigned';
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
    _user = user;
    Filters.instance.addListener(_onFiltersChanged);
    _subscribeVisits();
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
        _byId = {for (final f in _farmers) f.id: f};
        _pfClashes = {
          for (final d in snap.docs)
            if (d.data()['pf_clash'] case {'pf': final String pf, 'held_by': final String heldBy})
              d.id: (pf: pf, heldBy: heldBy),
        };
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
    Filters.instance.removeListener(_onFiltersChanged);
    _farmerSub?.cancel();
    _userSub?.cancel();
    _visitSub?.cancel();
    _farmerSub = null;
    _userSub = null;
    _visitSub = null;
    _boundUid = null;
    _user = null;
    _visits = const [];
    _visitRangeKey = null;
    visitsLoading = true;
    visitsError = null;
    _farmers = const [];
    _byId = const {};
    _pfClashes = const {};
    _eoUsers = const [];
    _eos = const [];
    _counties = const [];
    _subcountiesByCounty = const {};
    farmersLoading = true;
    farmersError = null;
    // Filters belong to a session: the next person starts clean.
    Filters.instance.resetAll();
    notifyListeners();
  }

  void _onFiltersChanged() {
    final r = Filters.instance.visitRange();
    final key = r == null ? 'all' : '${r.start.toIso8601String()}|${r.end.toIso8601String()}';
    if (key != _visitRangeKey) _subscribeVisits();
  }

  /// (Re)opens the visits listener for the chosen dates.
  ///
  /// Only the dates go to Firestore; EO, county and sub-county are applied
  /// in the browser (Filters.visit). That keeps it to ONE listener and,
  /// for admins, no composite index. EOs add "eo_uid == me", which needs
  /// one composite index (eo_uid + visit_date): if it's missing, the error
  /// on the page carries Firestore's link that creates it in one click.
  void _subscribeVisits() {
    final user = _user;
    if (user == null) return;
    final range = Filters.instance.visitRange();
    _visitRangeKey =
        range == null ? 'all' : '${range.start.toIso8601String()}|${range.end.toIso8601String()}';

    _visitSub?.cancel();
    visitsLoading = true;
    visitsError = null;
    notifyListeners();

    Query<Map<String, dynamic>> q = _db.collection('visits');
    if (!user.isAdmin) q = q.where('eo_uid', isEqualTo: user.uid);
    if (range != null) {
      q = q
          .where('visit_date', isGreaterThanOrEqualTo: Timestamp.fromDate(range.start))
          .where('visit_date', isLessThan: Timestamp.fromDate(range.end));
    }
    _visitSub = q.snapshots().listen(
      (snap) {
        _visits = [
          for (final d in snap.docs)
            // The "counting" rule: submitted, or imported legacy (which may
            // carry no status at all). Drafts are an EO's unfinished work.
            if (d.data()['status'] == 'submitted' || d.data()['source'] == 'legacy')
              Visit.fromDoc(d),
        ]..sort((a, b) => b.visitDate.compareTo(a.visitDate));
        visitsLoading = false;
        visitsError = null;
        notifyListeners();
      },
      onError: (Object e) {
        visitsLoading = false;
        visitsError = _friendly(e);
        notifyListeners();
      },
    );
  }

  void _rebuildDerived() {
    Filters.instance.unassignedFarmerIds = {
      for (final f in _farmers)
        if (f.assignedEoUid.isEmpty) f.id,
    };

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