import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../data/models.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

enum GoogleSignInStatus { newUser, existingUser, cancelled }

class GoogleSignInResult {
  final GoogleSignInStatus status;
  final String email;
  final String fullName;

  const GoogleSignInResult._({
    required this.status,
    this.email = '',
    this.fullName = '',
  });

  static const cancelled =
      GoogleSignInResult._(status: GoogleSignInStatus.cancelled);
  static const existingUser =
      GoogleSignInResult._(status: GoogleSignInStatus.existingUser);

  factory GoogleSignInResult.newUser(
          {required String email, required String fullName}) =>
      GoogleSignInResult._(
          status: GoogleSignInStatus.newUser, email: email, fullName: fullName);

  bool get isCancelled => status == GoogleSignInStatus.cancelled;

  bool get isNewUser => status == GoogleSignInStatus.newUser;

  bool get isExistingUser => status == GoogleSignInStatus.existingUser;
}

class SupabaseService {
  static final SupabaseService _i = SupabaseService._();

  factory SupabaseService() => _i;

  SupabaseService._();

  SupabaseClient get _db => Supabase.instance.client;

  User? get currentUser => _db.auth.currentUser;

  String get uid => currentUser!.id;

  // ── Authentication ─────────────────────────────────────────────────────────

  Future<AuthResponse> signUp({
    required String email,
    required String password,
    required String fullName,
  }) async {
    final existingProfile = await _db
        .from('profiles')
        .select('id')
        .eq('email', email.trim().toLowerCase())
        .maybeSingle();

    if (existingProfile != null) {
      throw const AuthException('An account with this email already exists.');
    }

    final res = await _db.auth.signUp(
      email: email.trim(),
      password: password,
      data: {'full_name': fullName},
    );

    if (res.user != null) {
      try {
        await _db.from('profiles').upsert({
          'id': res.user!.id,
          'full_name': fullName,
          'email': email.trim().toLowerCase(),
        }, onConflict: 'id');
      } catch (e) {
        print(
            '[SupabaseService] Profile registration side-effect exception: $e');
      }
    }
    return res;
  }

  Future<AuthResponse> signIn(
          {required String email, required String password}) =>
      _db.auth.signInWithPassword(email: email.trim(), password: password);

  Future<void> signOut() => _db.auth.signOut();

  Stream<AuthState> get authStateChanges => _db.auth.onAuthStateChange;

  Future<void> sendPasswordReset(String email) async {
    await _db.auth.resetPasswordForEmail(
      email.trim(),
      redirectTo: 'jmnotes://reset-password',
    );
  }

  Future<void> updateUserPassword(String newPassword) async {
    await _db.auth.updateUser(
      UserAttributes(password: newPassword),
    );
  }

  // ── Google Authentication Ecosystem ────────────────────────────────────────

  Future<GoogleSignInResult> signInWithGoogle({required bool isSignUp}) async {
    try {
      if (kIsWeb) {
        await _db.auth.signInWithOAuth(OAuthProvider.google);
        return GoogleSignInResult.existingUser;
      }

      const webClientId =
          '661066219736-3b164j2ke6qh247leqqrhklsiefg7pkf.apps.googleusercontent.com';
      await GoogleSignIn.instance.initialize(serverClientId: webClientId);
      final googleUser = await GoogleSignIn.instance.authenticate();

      if (googleUser == null) return GoogleSignInResult.cancelled;

      final email = googleUser.email.toLowerCase().trim();
      final fullName = googleUser.displayName ?? '';

      final bool userExists = await _db.rpc(
        'check_user_exists',
        params: {'email_to_check': email},
      );

      if (!isSignUp && !userExists) {
        return GoogleSignInResult.newUser(email: email, fullName: fullName);
      }
      if (isSignUp && userExists) {
        return GoogleSignInResult.existingUser;
      }

      final googleAuth = await googleUser.authentication;
      final idToken = googleAuth.idToken;
      final clientAuth = await googleUser.authorizationClient
          .authorizeScopes(['email', 'profile']);

      if (idToken == null) {
        throw const AuthException('Missing Google Identification tokens.');
      }

      final authRes = await _db.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
        accessToken: clientAuth.accessToken,
      );

      if (authRes.user == null) {
        throw const AuthException('Identity assertion failed.');
      }
      final user = authRes.user!;

      final profile = await _db
          .from('profiles')
          .select('id')
          .eq('id', user.id)
          .maybeSingle();
      if (profile == null) {
        await _db.from('profiles').upsert({
          'id': user.id,
          'email': email,
          'full_name': fullName,
        }, onConflict: 'id');
      }

      return isSignUp
          ? GoogleSignInResult.newUser(email: email, fullName: fullName)
          : GoogleSignInResult.existingUser;
    } catch (e) {
      final s = e.toString().toLowerCase();
      if (s.contains('canceled') || s.contains('cancelled')) {
        return GoogleSignInResult.cancelled;
      }
      rethrow;
    }
  }

  Future<void> registerGoogleUser(
      {required String email, required String fullName}) async {
    if (currentUser == null) {
      throw const AuthException('Session authorization state unavailable.');
    }
    await _db.from('profiles').insert({
      'id': currentUser!.id,
      'email': email.toLowerCase().trim(),
      'full_name': fullName,
    });
  }

  // ── Profiles & Assets ──────────────────────────────────────────────────────

  Future<UserProfile?> getProfile() async {
    try {
      final d = await _db.from('profiles').select().eq('id', uid).single();
      return UserProfile.fromMap(d);
    } catch (_) {
      return null;
    }
  }

  Future<void> updateProfile(UserProfile p) async =>
      _db.from('profiles').update(p.toMap()).eq('id', uid);

  /// Patches only locally changed preference columns. Keeping this update
  /// narrow avoids overwriting profile fields that may have changed on a
  /// different device while the app was offline.
  Future<void> updateProfilePreferences(Map<String, dynamic> values) async {
    if (values.isEmpty) return;
    await _db.from('profiles').update({
      ...values,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', uid);
  }
}
