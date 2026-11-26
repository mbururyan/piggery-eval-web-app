import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Thrown with a message that's safe to show on screen as-is.
class AuthException implements Exception {
  AuthException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Firebase sign-in for the web. Same username → email lookup as the
/// phone's AuthService, minus signUp: accounts are created by admins
/// (step 9), never by the person signing in.
class AuthService {
  AuthService._();
  static final instance = AuthService._();

  final _auth = FirebaseAuth.instance;
  final _db = FirebaseFirestore.instance;

  Future<void> signIn({
    required String username,
    required String password,
    required bool remember,
  }) async {
    // Lowercased exactly like the phone, so "JKamau" and "jkamau" are the
    // same account on both.
    final uname = username.trim().toLowerCase();

    // A "/" would make doc() treat the name as a sub-path and throw an
    // ArgumentError instead of a clean "wrong username". No real username
    // has one.
    if (uname.isEmpty || uname.contains('/')) {
      throw AuthException('Invalid username or password');
    }

    // Where the browser keeps the login, decided BEFORE signing in:
    //  - LOCAL: survives closing the browser (your own laptop).
    //  - SESSION: gone when the tab closes (a shared office PC).
    // Web-only API. Fine here: this app only ever runs in a browser.
    await _auth.setPersistence(
        remember ? Persistence.LOCAL : Persistence.SESSION);

    DocumentSnapshot<Map<String, dynamic>> doc;
    try {
      doc = await _db.collection('usernames').doc(uname).get();
    } catch (_) {
      throw AuthException('No connection. Check your internet and try again');
    }
    if (!doc.exists) {
      // Same message as a wrong password, on purpose: don't tell a
      // stranger which usernames exist.
      throw AuthException('Invalid username or password');
    }
    final email = doc.data()!['email'] as String;

    try {
      await _auth.signInWithEmailAndPassword(email: email, password: password);
    } on FirebaseAuthException catch (e) {
      throw AuthException(_friendly(e));
    }
  }

  Future<void> signOut() => _auth.signOut();

  String _friendly(FirebaseAuthException e) {
    switch (e.code) {
      case 'wrong-password':
      case 'user-not-found':
      case 'invalid-credential':
      case 'invalid-email':
        return 'Invalid username or password';
      // Not reachable yet. From step 9, deactivating someone also disables
      // their Auth account, and Firebase answers with this code.
      case 'user-disabled':
        return 'This account has been deactivated. Ask an admin if this is a mistake';
      case 'network-request-failed':
        return 'No connection. Check your internet and try again';
      case 'too-many-requests':
        return 'Too many attempts. Wait a moment and try again';
      default:
        return 'Something went wrong (${e.code})';
    }
  }
}