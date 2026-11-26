import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'auth_service.dart';

/// Where the session is. The router decides which page to show from this
/// alone.
enum SessionStatus {
  /// Firebase hasn't said yet whether someone is signed in (first moments
  /// after the page loads, while it restores a remembered login).
  starting,
  signedOut,

  /// Signed in AND the profile passed the checks (exists, active, known role).
  ready,
}

/// The signed-in person, as the web app knows them.
class WebUser {
  const WebUser({
    required this.uid,
    required this.fullName,
    required this.username,
    required this.email,
    required this.role,
  });

  final String uid;
  final String fullName;
  final String username;
  final String email;

  /// 'admin' or 'eo', exactly as stored.
  final String role;

  bool get isAdmin => role == 'admin';
  String get roleLabel => isAdmin ? 'Admin' : 'EO';

  /// "Ryan Mburu" → "RM", for the avatar circle.
  String get initials {
    final parts = fullName.trim().split(RegExp(r'\s+'))
      ..removeWhere((p) => p.isEmpty);
    if (parts.isEmpty) return '?';
    final first = parts.first[0];
    final last = parts.length > 1 ? parts.last[0] : '';
    return (first + last).toUpperCase();
  }
}

/// Who is signed in, and whether they may use the web app.
///
/// A ChangeNotifier so the router can listen to it: whenever the status
/// changes (signed in, signed out, deactivated), the router re-runs its
/// redirect and moves the page by itself. No screen ever pushes "go to
/// login" by hand, so no screen can forget to.
class Session extends ChangeNotifier {
  Session._();
  static final instance = Session._();

  final _auth = FirebaseAuth.instance;
  final _db = FirebaseFirestore.instance;

  SessionStatus _status = SessionStatus.starting;
  WebUser? _user;
  String? _refusal;

  StreamSubscription<User?>? _sub;
  Future<void>? _resolving;
  String? _resolvingUid;

  SessionStatus get status => _status;
  WebUser? get user => _user;
  bool get isAdmin => _user?.isAdmin ?? false;

  /// Why the last sign-in was turned away (deactivated, no profile...).
  /// Kept after sign-out so the login page can say it.
  String? get refusal => _refusal;

  /// Call once, in main(), after Firebase.initializeApp.
  void start() {
    _sub ??= _auth.authStateChanges().listen((u) {
      if (u == null) {
        _resolving = null;
        _resolvingUid = null;
        _user = null;
        _set(SessionStatus.signedOut);
      } else {
        _resolve(u);
      }
    });
  }

  /// Signs in and waits for the profile checks. Returns null on success,
  /// or a message for the login page.
  Future<String?> signIn({
    required String username,
    required String password,
    required bool remember,
  }) async {
    _refusal = null;
    try {
      await AuthService.instance.signIn(
          username: username, password: password, remember: remember);
    } on AuthException catch (e) {
      return e.message;
    }
    final u = _auth.currentUser;
    if (u == null) return 'Something went wrong. Try again';
    await _resolve(u);
    return _refusal;
  }

  Future<void> signOut() async {
    _refusal = null;
    await _auth.signOut();
  }

  /// Both signIn() and the authStateChanges listener land here for the
  /// same user, in whichever order Firebase fires them. Remembering the
  /// in-flight Future per uid means the profile is read ONCE and both
  /// callers wait on the same result.
  Future<void> _resolve(User u) {
    if (_resolvingUid == u.uid && _resolving != null) return _resolving!;
    _resolvingUid = u.uid;
    return _resolving = _loadProfile(u);
  }

  Future<void> _loadProfile(User u) async {
    Map<String, dynamic>? d;
    try {
      final doc = await _db.collection('users').doc(u.uid).get();
      d = doc.data();
    } catch (_) {
      return _refuse(
          'Could not load your account. Check your connection and try again');
    }

    // A valid password isn't enough. The phone app never checked these,
    // but the web holds every farmer's phone and ID number, so it does.
    if (d == null) {
      return _refuse(
          'This login has no Piggery Evaluator profile. Ask an admin to set up your account');
    }
    if (d['active'] == false) {
      return _refuse(
          'This account has been deactivated. Ask an admin if this is a mistake');
    }
    final role = d['role'];
    if (role != 'admin' && role != 'eo') {
      return _refuse(
          'Your account has no role yet. Ask an admin to set it');
    }

    _refusal = null;
    _user = WebUser(
      uid: u.uid,
      fullName: d['full_name'] as String? ?? '',
      username: d['username'] as String? ?? '',
      email: d['email'] as String? ?? u.email ?? '',
      role: role as String,
    );
    _set(SessionStatus.ready);
  }

  /// Signs the person straight back out. The listener then flips the
  /// status to signedOut, and the router sends them to the login page,
  /// where [refusal] explains why.
  Future<void> _refuse(String message) async {
    _refusal = message;
    _user = null;
    await _auth.signOut();
  }

  void _set(SessionStatus s) {
    _status = s;
    notifyListeners();
  }
}