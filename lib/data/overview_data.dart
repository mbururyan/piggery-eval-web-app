import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../core/models/visit.dart';
import '../core/services/analytics.dart';
import '../services/session.dart';
import 'overview_period.dart';

/// The visits behind the Overview: its own listener, for the Overview's
/// own dates ([OverviewPeriod.window]: the period, the comparison and the
/// trend chart's weeks).
///
/// Why not DataStore's visits: those follow the LIST pages' date chip.
/// The Overview compares with the period before and draws eight weeks of
/// trend, so it needs a different (usually wider) stretch of dates.
///
/// Same rules as DataStore: one listener, dates only in the query, EO /
/// county / sub-county applied in the browser; EOs add "eo_uid == me"
/// (the composite index already exists from the Visits page). Reopened
/// only when the window's dates move.
///
/// Also two small one-off reads the headline numbers need: how many
/// drafts are waiting (a count, not the documents) and the "due for a
/// visit" rule from settings.
class OverviewData extends ChangeNotifier {
  OverviewData._();
  static final instance = OverviewData._();

  final _db = FirebaseFirestore.instance;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _sub;
  Timer? _midnight;
  WebUser? _user;
  String? _boundUid;
  String? _windowKey;

  /// Counting visits in the window, newest first (submitted, or imported
  /// legacy: the same rule as everywhere else).
  List<Visit> visits = const [];
  bool loading = true;
  String? error;

  /// Drafts waiting to be submitted, any date (whole team for an admin,
  /// the EO's own otherwise). Null until counted, or if counting failed.
  int? drafts;

  /// "Due for a visit" after this many months without one: the phone's
  /// rule, read from settings/visits.due_after_months (4 if unset).
  int dueMonths = 4;

  /// Visits each EO should make per week, Monday to Sunday (Ryan, 27 Nov:
  /// 25). From settings/visits.weekly_target, so the office can change it
  /// on the Settings page (step 11) without a new release. 25 if unset.
  int weeklyTarget = 25;

  /// The target for one EO over [range]: [weeklyTarget] per 7 calendar
  /// days, so 1–27 Nov expects 25 × 27 ÷ 7 ≈ 96 and a full week 25.
  int targetFor(DateRange range) => periodTarget(weeklyTarget, range);

  /// Pure, for the test: [weekly] per 7 calendar days of [range].
  static int periodTarget(int weekly, DateRange range) =>
      (weekly * range.end.difference(range.start).inDays / 7).round();

  /// Call once from main(), like DataStore.bindTo.
  void bindTo(Session session) {
    void follow() {
      final user = session.status == SessionStatus.ready ? session.user : null;
      if (user?.uid == _boundUid) return;
      _stop();
      if (user != null) _start(user);
    }

    session.addListener(follow);
    follow();
  }

  void _start(WebUser user) {
    _boundUid = user.uid;
    _user = user;
    OverviewPeriod.instance.addListener(_onPeriodChanged);
    _subscribe();
    refreshDrafts();
    _loadSettings();
    _scheduleMidnight();
  }

  /// Office tabs stay open for days. A minute after midnight, move the
  /// period on (OverviewPeriod.newDay); its listeners reopen the window.
  void _scheduleMidnight() {
    _midnight?.cancel();
    final now = DateTime.now();
    final next = DateTime(now.year, now.month, now.day + 1, 0, 1);
    _midnight = Timer(next.difference(now), () {
      OverviewPeriod.instance.newDay(DateTime.now());
      refreshDrafts();
      _scheduleMidnight();
    });
  }

  void _stop() {
    OverviewPeriod.instance.removeListener(_onPeriodChanged);
    _midnight?.cancel();
    _midnight = null;
    _sub?.cancel();
    _sub = null;
    _user = null;
    _boundUid = null;
    _windowKey = null;
    visits = const [];
    loading = true;
    error = null;
    drafts = null;
    // The period belongs to a session: the next person starts on the
    // default, like the filters.
    OverviewPeriod.instance.reset();
    notifyListeners();
  }

  void _onPeriodChanged() {
    final w = OverviewPeriod.instance.window(DateTime.now());
    if (_key(w) != _windowKey) _subscribe();
  }

  static String _key(DateRange w) => '${w.start.toIso8601String()}|${w.end.toIso8601String()}';

  void _subscribe() {
    final user = _user;
    if (user == null) return;
    final w = OverviewPeriod.instance.window(DateTime.now());
    _windowKey = _key(w);

    _sub?.cancel();
    loading = true;
    error = null;
    notifyListeners();

    Query<Map<String, dynamic>> q = _db.collection('visits');
    if (!user.isAdmin) q = q.where('eo_uid', isEqualTo: user.uid);
    q = q
        .where('visit_date', isGreaterThanOrEqualTo: Timestamp.fromDate(w.start))
        .where('visit_date', isLessThan: Timestamp.fromDate(w.end));

    _sub = q.snapshots().listen(
      (snap) {
        visits = [
          for (final d in snap.docs)
            if (d.data()['status'] == 'submitted' || d.data()['source'] == 'legacy') Visit.fromDoc(d),
        ]..sort((a, b) => b.visitDate.compareTo(a.visitDate));
        loading = false;
        error = null;
        notifyListeners();
      },
      onError: (Object e) {
        loading = false;
        // Kept whole: a missing-index error carries the link that fixes it.
        error = "Couldn't load visits for the Overview: $e";
        notifyListeners();
      },
    );
  }

  /// A count query: Firestore charges one read per 1,000 counted, so this
  /// stays cheap however many drafts there are. Re-run when the Overview
  /// opens, so the number is fresh without a standing listener.
  Future<void> refreshDrafts() async {
    final user = _user;
    if (user == null) return;
    try {
      Query<Map<String, dynamic>> q = _db.collection('visits').where('status', isEqualTo: 'draft');
      if (!user.isAdmin) q = q.where('eo_uid', isEqualTo: user.uid);
      final snap = await q.count().get();
      if (_user?.uid != user.uid) return; // signed out meanwhile
      drafts = snap.count;
    } catch (_) {
      drafts = null; // the tile shows "—" rather than a wrong number
    }
    notifyListeners();
  }

  /// settings/visits: the due rule and the weekly target, one read.
  Future<void> _loadSettings() async {
    try {
      final d = (await _db.collection('settings').doc('visits').get()).data();
      final m = (d?['due_after_months'] as num?)?.toInt();
      dueMonths = (m == null || m < 1) ? 4 : m;
      final t = (d?['weekly_target'] as num?)?.toInt();
      weeklyTarget = (t == null || t < 1) ? 25 : t;
    } catch (_) {
      dueMonths = 4; // the phone's default
      weeklyTarget = 25;
    }
    notifyListeners();
  }
}