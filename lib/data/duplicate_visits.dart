import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../core/models/visit.dart';
import '../services/session.dart';

/// Duplicate visits (3 Dec): the SAME EO visiting the SAME farmer twice or
/// more in one Mon–Sun week (Ryan's rule; two EOs on a joint visit aren't
/// flagged). They inflate visit counts against target, so admins are told
/// (sidebar badge, Visits banner) rather than having to hunt for them.
///
/// A group stops alerting when an admin deletes the extra visit(s), or
/// marks the group "checked" (dup_checked on each of its visits: a genuine
/// second visit). A NEW visit joining a checked group flags it again,
/// because that visit isn't checked.
class DupGroup {
  DupGroup(this.farmerId, this.eoUid, this.weekStart, this.visits);

  final String farmerId;
  final String eoUid;

  /// The Monday the week starts on.
  final DateTime weekStart;

  /// Oldest first.
  final List<Visit> visits;

  String get farmerName => visits.first.farmerName;
  String get eoName => visits.first.eoName;
  String get key => '$farmerId|$eoUid|${weekStart.toIso8601String()}';

  /// Every visit in it has been marked checked.
  bool get checked => visits.every(isChecked);

  static bool isChecked(Visit v) => v.data['dup_checked'] == true;
}

class DuplicateVisits {
  DuplicateVisits._();

  static DateTime mondayOf(DateTime d) => DateTime(d.year, d.month, d.day - (d.weekday - 1));

  /// Pure: the groups in [visits] (counting visits only: submitted or
  /// legacy). Newest week first. Checked groups included; the caller
  /// splits them with [DupGroup.checked].
  static List<DupGroup> find(Iterable<Visit> visits) {
    final byKey = <String, List<Visit>>{};
    for (final v in visits) {
      final counting = v.status == 'submitted' || v.data['source'] == 'legacy';
      if (!counting || v.farmerId.isEmpty) continue;
      final k = '${v.farmerId}|${v.eoUid}|${mondayOf(v.visitDate).toIso8601String()}';
      (byKey[k] ??= []).add(v);
    }
    final groups = [
      for (final list in byKey.values)
        if (list.length > 1)
          DupGroup(
            list.first.farmerId,
            list.first.eoUid,
            mondayOf(list.first.visitDate),
            list..sort((a, b) => a.visitDate.compareTo(b.visitDate)),
          ),
    ]..sort((a, b) {
        final c = b.weekStart.compareTo(a.weekStart);
        return c != 0 ? c : a.farmerName.compareTo(b.farmerName);
      });
    return groups;
  }

  /// "Not a duplicate" (or undo): every visit in the group at once.
  static Future<void> setChecked(DupGroup g, bool checked, {required String by}) {
    final db = FirebaseFirestore.instance;
    final batch = db.batch();
    for (final v in g.visits) {
      batch.update(db.collection('visits').doc(v.id), {
        'dup_checked': checked ? true : FieldValue.delete(),
        'dup_checked_by': checked ? by : FieldValue.delete(),
        'dup_checked_at': checked ? FieldValue.serverTimestamp() : FieldValue.delete(),
      });
    }
    return batch.commit();
  }
}

/// Admins only: keeps the open duplicate groups for the last [weeks] weeks
/// up to date, for the sidebar badge and the Visits banner. About 80
/// visits a week, so ~1,000 reads when an admin signs in, then only
/// changes. Older weeks are checked on demand ("Check all time" on Data
/// quality), once, not live: ~8,000 reads.
class DuplicateWatch extends ChangeNotifier {
  DuplicateWatch._();
  static final instance = DuplicateWatch._();

  static const weeks = 13; // a quarter

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _sub;
  String? _boundUid;

  bool loading = false;
  String? error;
  List<DupGroup> _recent = const [];

  /// Set after "Check all time".
  List<DupGroup>? allTime;
  bool scanning = false;

  List<DupGroup> get recent => _recent;

  /// The badge: groups not yet dealt with, recent weeks.
  int get openCount => _recent.where((g) => !g.checked).length;

  DateTime get since {
    final now = DateTime.now();
    final monday = DuplicateVisits.mondayOf(now);
    return DateTime(monday.year, monday.month, monday.day - 7 * (weeks - 1));
  }

  void bindTo(Session session) {
    void follow() {
      final user = session.status == SessionStatus.ready ? session.user : null;
      final uid = (user != null && user.isAdmin) ? user.uid : null;
      if (uid == _boundUid) return;
      _sub?.cancel();
      _sub = null;
      _boundUid = uid;
      _recent = const [];
      allTime = null;
      if (uid != null) _subscribe();
      notifyListeners();
    }

    session.addListener(follow);
    follow();
  }

  void _subscribe() {
    loading = true;
    error = null;
    _sub = FirebaseFirestore.instance
        .collection('visits')
        .where('visit_date', isGreaterThanOrEqualTo: Timestamp.fromDate(since))
        .snapshots()
        .listen(
      (snap) {
        _recent = DuplicateVisits.find(snap.docs.map(Visit.fromDoc));
        loading = false;
        error = null;
        notifyListeners();
      },
      onError: (Object e) {
        loading = false;
        error = '$e';
        notifyListeners();
      },
    );
  }

  /// After a delete or a check on the all-time list: update it here so it
  /// doesn't need a fresh 8,000-read scan. (The recent list is live.)
  void forgetVisit(String visitId) {
    final list = allTime;
    if (list == null) return;
    allTime = [
      for (final g in list)
        if (g.visits.where((v) => v.id != visitId).length > 1)
          DupGroup(g.farmerId, g.eoUid, g.weekStart, g.visits.where((v) => v.id != visitId).toList()),
    ];
    notifyListeners();
  }

  void markAllTimeGroup(DupGroup g, bool checked) {
    final list = allTime;
    if (list == null) return;
    allTime = [
      for (final x in list)
        if (x.key == g.key)
          DupGroup(x.farmerId, x.eoUid, x.weekStart, [
            for (final v in x.visits)
              v.withFields({'dup_checked': checked ? true : null}),
          ])
        else
          x,
    ];
    notifyListeners();
  }

  /// One read of every visit, for duplicates older than the live window.
  /// Re-run it after dealing with some to refresh the list.
  Future<void> scanAllTime() async {
    scanning = true;
    notifyListeners();
    try {
      final snap = await FirebaseFirestore.instance.collection('visits').get();
      allTime = DuplicateVisits.find(snap.docs.map(Visit.fromDoc));
    } finally {
      scanning = false;
      notifyListeners();
    }
  }
}