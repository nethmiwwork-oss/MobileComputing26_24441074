import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../data/local_database.dart';
import '../models/app_user.dart';

class SignInException implements Exception {
  const SignInException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Login, registration and the user's profile (name and role).
class AuthService {
  AuthService(this._auth, this._firestore, this._database);

  static const _timeout = Duration(seconds: 15);

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  final LocalDatabase _database;

  /// The user who is still logged in from last time, if any. Works offline
  /// because the profile is also kept in SQLite.
  Future<AppUser?> restore() async {
    final account = await _auth.authStateChanges().first;
    if (account == null) return null;
    final cached = await _database.findUser(account.uid);
    if (cached != null) return cached;
    try {
      return await _loadProfile(account);
    } on SignInException {
      await _auth.signOut();
      return null;
    }
  }

  /// Re-reads the profile, so a role changed by the administrator is noticed.
  /// Returns null when the cloud cannot be reached.
  Future<AppUser?> refreshProfile() async {
    final account = _auth.currentUser;
    if (account == null) return null;
    try {
      return await _loadProfile(account);
    } on SignInException {
      return null;
    }
  }

  Future<AppUser> signIn(String email, String password) =>
      _authenticate(() async {
        final result = await _auth.signInWithEmailAndPassword(
          email: email,
          password: password,
        );
        return _loadProfile(result.user!);
      });

  /// New accounts are always students. An administrator turns an account into a
  /// lecturer in the Firebase console, so nobody can promote themselves.
  Future<AppUser> register(String name, String email, String password) =>
      _authenticate(() async {
        final result = await _auth.createUserWithEmailAndPassword(
          email: email,
          password: password,
        );
        await result.user!.updateDisplayName(name);
        return _loadProfile(result.user!, name: name);
      });

  Future<void> signOut() => _auth.signOut();

  Future<AppUser> _authenticate(Future<AppUser> Function() action) async {
    try {
      return await action();
    } on FirebaseAuthException catch (e) {
      throw SignInException(switch (e.code) {
        'invalid-credential' ||
        'wrong-password' ||
        'user-not-found' => 'Wrong email or password.',
        'email-already-in-use' => 'This email already has an account.',
        'invalid-email' => 'This is not a valid email address.',
        'weak-password' => 'Choose a stronger password.',
        'network-request-failed' =>
          'No internet connection. You need one to log in the first time.',
        'too-many-requests' => 'Too many attempts. Try again in a few minutes.',
        _ => e.message ?? 'Login failed (${e.code}).',
      });
    }
  }

  Future<AppUser> _loadProfile(User account, {String? name}) async {
    final document = _firestore.collection('users').doc(account.uid);
    try {
      var data =
          (await document
                  .get(const GetOptions(source: Source.server))
                  .timeout(_timeout))
              .data();
      if (data == null) {
        // First login, or the last registration stopped half way.
        final email = account.email ?? '';
        final displayName = name ?? account.displayName ?? '';
        final user = AppUser(
          id: account.uid,
          name: displayName.isEmpty ? email.split('@').first : displayName,
          email: email,
          role: UserRole.student,
        );
        data = user.toMap();
        await document.set(data).timeout(_timeout);
      }
      final user = AppUser.fromMap(data);
      await _database.saveUser(user);
      return user;
    } on FirebaseException catch (e) {
      throw SignInException(
        e.code == 'permission-denied'
            ? 'The cloud refused access to your profile. Check that the '
                  'Firestore security rules are deployed.'
            : 'Your profile could not be loaded. Check your connection.',
      );
    } on Exception {
      throw const SignInException(
        'Your profile could not be loaded. Check your connection.',
      );
    }
  }
}
