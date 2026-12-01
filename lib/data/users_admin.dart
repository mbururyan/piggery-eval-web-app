import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

/// One account, as the Users page shows it (users/{uid}).
class UserRecord {
  const UserRecord({
    required this.uid,
    required this.fullName,
    required this.username,
    required this.email,
    required this.phone,
    required this.role,
    required this.active,
    this.createdAt,
  });

  factory UserRecord.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? const <String, dynamic>{};
    return UserRecord(
      uid: doc.id,
      fullName: (d['full_name'] as String?)?.trim() ?? '',
      username: (d['username'] as String?) ?? '',
      email: (d['email'] as String?) ?? '',
      // Text on purpose (keeps the leading 0); an old number still shows.
      phone: d['phone']?.toString() ?? '',
      role: (d['role'] as String?) ?? 'eo',
      // Missing means active: only deactivation writes false.
      active: d['active'] != false,
      createdAt: (d['created_at'] as Timestamp?)?.toDate(),
    );
  }

  final String uid;
  final String fullName;
  final String username;
  final String email;
  final String phone;
  final String role;
  final bool active;
  final DateTime? createdAt;

  bool get isAdmin => role == 'admin';
  String get roleLabel => isAdmin ? 'Admin' : 'EO';
  String get displayName => fullName.isEmpty ? username : fullName;
}

/// The checks the Cloud Functions make, run first in the browser so the
/// admin sees the problem under the box instead of after a round trip.
/// functions/users.js has the same rules; the server's word is final.
class UserRules {
  UserRules._();

  /// Ryan, 1 Dec: the admin picks it, it must have a number. Firebase
  /// itself refuses anything under 6 characters.
  static const minPassword = 6;
  static bool passwordLongEnough(String p) => p.length >= minPassword;
  static bool passwordHasNumber(String p) => RegExp(r'[0-9]').hasMatch(p);

  static String? password(String p) {
    if (!passwordLongEnough(p)) return 'At least $minPassword characters';
    if (!passwordHasNumber(p)) return 'Needs at least one number';
    return null;
  }

  static String? username(String u) {
    final s = u.trim().toLowerCase();
    if (s.isEmpty) return 'Needed';
    if (!RegExp(r'^[a-z0-9._]{3,30}$').hasMatch(s)) {
      return '3–30 characters: letters, numbers, dots or underscores';
    }
    return null;
  }

  static String? email(String e) {
    final s = e.trim();
    if (s.isEmpty) return 'Needed: login uses it behind the username';
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(s)) return "Doesn't look like an email";
    return null;
  }

  static String? phone(String p) {
    final s = p.replaceAll(RegExp(r'\s+'), '');
    if (s.isEmpty) return null; // optional
    if (!RegExp(r'^\+?[0-9]{9,13}$').hasMatch(s)) return "Doesn't look like a phone number";
    return null;
  }

  static String? name(String n) => n.trim().isEmpty ? 'Needed' : null;
}

/// Calls to the admin-only Cloud Functions (functions/users.js), in
/// africa-south1 like the rest. Each throws [UserAdminError] with a
/// message fit to show the admin.
class UsersAdmin {
  UsersAdmin._();
  static final instance = UsersAdmin._();

  final _fn = FirebaseFunctions.instanceFor(region: 'africa-south1');

  /// Every account, live: a change made in another tab (or by another
  /// admin) shows straight away. Admins only, under the rules.
  Stream<List<UserRecord>> watch() => FirebaseFirestore.instance
      .collection('users')
      .snapshots()
      .map((s) => [for (final d in s.docs) UserRecord.fromDoc(d)]);

  Future<String> create({
    required String fullName,
    required String username,
    required String email,
    required String phone,
    required String role,
    required String password,
  }) async {
    final r = await _call('adminCreateUser', {
      'fullName': fullName.trim(),
      'username': username.trim().toLowerCase(),
      'email': email.trim(),
      'phone': phone.replaceAll(RegExp(r'\s+'), ''),
      'role': role,
      'password': password,
    });
    return (r as Map)['uid'] as String;
  }

  Future<void> update({
    required String uid,
    required String fullName,
    required String email,
    required String phone,
    required String role,
  }) =>
      _call('adminUpdateUser', {
        'uid': uid,
        'fullName': fullName.trim(),
        'email': email.trim(),
        'phone': phone.replaceAll(RegExp(r'\s+'), ''),
        'role': role,
      });

  Future<void> setPassword(String uid, String password) =>
      _call('adminSetPassword', {'uid': uid, 'password': password});

  Future<void> setActive(String uid, bool active) => _call('adminSetActive', {'uid': uid, 'active': active});

  Future<Object?> _call(String name, Map<String, dynamic> data) async {
    try {
      return (await _fn.httpsCallable(name).call<Object?>(data)).data;
    } on FirebaseFunctionsException catch (e) {
      // The functions word their own messages for the admin.
      throw UserAdminError(e.code == 'not-found' && (e.message ?? '').isEmpty
          ? "The server function isn't deployed yet."
          : (e.message ?? e.code));
    } catch (e) {
      throw UserAdminError('$e');
    }
  }
}

class UserAdminError implements Exception {
  UserAdminError(this.message);
  final String message;
  @override
  String toString() => message;
}