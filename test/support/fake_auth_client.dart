import 'dart:async';
import 'package:supabase_flutter/supabase_flutter.dart';

User testUser([String id = 'original-user']) =>
    User.fromJson({
      'id': id,
      'aud': 'authenticated',
      'email': 'owner@example.com',
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{'full_name': 'Original Name'},
      'created_at': '2026-09-09T00:00:00Z',
    })!;
Session testSession([String id = 'original-user']) => Session(
  accessToken: 'test-token',
  tokenType: 'bearer',
  refreshToken: 'test-refresh',
  user: testUser(id),
  expiresIn: 3600,
);

class FakeAuthClient implements GoTrueClient {
  final events = StreamController<AuthState>.broadcast(sync: true);
  @override
  Session? currentSession;
  @override
  User? get currentUser => currentSession?.user;
  @override
  Stream<AuthState> get onAuthStateChange => events.stream;
  Object? error;
  Object? logoutError;
  int passwordLogins = 0;
  int googleLogins = 0;
  int signups = 0;
  int resets = 0;
  int resends = 0;
  int updates = 0;
  int callbacks = 0;
  String? sentEmail;
  String? sentPassword;
  Map<String, dynamic>? sentMetadata;
  Completer<AuthResponse>? pendingLogin;
  AuthResponse? signupResponse;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
  void emit(AuthChangeEvent event) =>
      events.add(AuthState(event, currentSession));
  @override
  Future<AuthResponse> signInWithPassword({
    String? email,
    String? phone,
    required String password,
    String? captchaToken,
  }) async {
    passwordLogins++;
    sentEmail = email;
    sentPassword = password;
    if (error != null) throw error!;
    if (pendingLogin != null) return pendingLogin!.future;
    currentSession = testSession();
    emit(AuthChangeEvent.signedIn);
    return AuthResponse(session: currentSession, user: currentUser);
  }

  @override
  Future<AuthResponse> signUp({
    String? email,
    String? phone,
    required String password,
    String? emailRedirectTo,
    Map<String, dynamic>? data,
    String? captchaToken,
    OtpChannel channel = OtpChannel.sms,
  }) async {
    signups++;
    sentEmail = email;
    sentPassword = password;
    sentMetadata = data;
    if (error != null) throw error!;
    return signupResponse ?? AuthResponse(user: testUser());
  }

  @override
  Future<AuthResponse> signInWithIdToken({
    required OAuthProvider provider,
    required String idToken,
    String? accessToken,
    String? nonce,
    String? captchaToken,
  }) async {
    googleLogins++;
    if (error != null) throw error!;
    currentSession = testSession();
    emit(AuthChangeEvent.signedIn);
    return AuthResponse(session: currentSession, user: currentUser);
  }

  @override
  Future<void> resetPasswordForEmail(
    String email, {
    String? redirectTo,
    String? captchaToken,
  }) async {
    resets++;
    sentEmail = email;
    if (error != null) throw error!;
  }

  @override
  Future<ResendResponse> resend({
    String? email,
    String? phone,
    required OtpType type,
    String? emailRedirectTo,
    String? captchaToken,
  }) async {
    resends++;
    sentEmail = email;
    if (error != null) throw error!;
    return ResendResponse();
  }

  @override
  Future<UserResponse> updateUser(
    UserAttributes attributes, {
    String? emailRedirectTo,
  }) async {
    updates++;
    sentPassword = attributes.password;
    if (error != null) throw error!;
    emit(AuthChangeEvent.userUpdated);
    return UserResponse.fromJson({'user': currentUser!.toJson()});
  }

  @override
  Future<void> signOut({SignOutScope scope = SignOutScope.local}) async {
    currentSession = null;
    emit(AuthChangeEvent.signedOut);
    if (logoutError != null) throw logoutError!;
  }

  @override
  Future<AuthSessionUrlResponse> getSessionFromUrl(
    Uri uri, {
    bool storeSession = true,
  }) async {
    callbacks++;
    if (error != null) throw error!;
    currentSession = testSession();
    emit(AuthChangeEvent.passwordRecovery);
    return AuthSessionUrlResponse(
      session: currentSession!,
      redirectType: 'recovery',
    );
  }
}
