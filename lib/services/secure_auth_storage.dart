import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Native session persistence backed by Keychain/Keystore, not plain prefs.
class SecureAuthStorage extends LocalStorage {
  SecureAuthStorage({required this.projectRef, FlutterSecureStorage? storage})
    : storage = storage ?? const FlutterSecureStorage();
  final String projectRef;
  final FlutterSecureStorage storage;
  String get sessionKey => 'sb-$projectRef-auth-token';

  @override
  Future<void> initialize() async {
    final legacy = await SharedPreferences.getInstance();
    final oldSession = legacy.getString(sessionKey);
    if (oldSession != null) {
      if (await storage.read(key: sessionKey) == null) {
        await storage.write(key: sessionKey, value: oldSession);
        if (await storage.read(key: sessionKey) != oldSession) {
          throw StateError('Secure session migration could not be verified.');
        }
      }
      await legacy.remove(sessionKey);
    }
  }

  @override
  Future<bool> hasAccessToken() async => await accessToken() != null;
  @override
  Future<String?> accessToken() => storage.read(key: sessionKey);
  @override
  Future<void> persistSession(String persistSessionString) =>
      storage.write(key: sessionKey, value: persistSessionString);
  @override
  Future<void> removePersistedSession() async {
    await storage.delete(key: sessionKey);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(sessionKey);
  }
}

class SecurePkceStorage extends GotrueAsyncStorage {
  SecurePkceStorage({required this.projectRef, FlutterSecureStorage? storage})
    : storage = storage ?? const FlutterSecureStorage();
  final String projectRef;
  final FlutterSecureStorage storage;
  // Migrate a pending link from the SDK's previous default store at startup.
  Future<void> initialize() async {
    await getItem(key: 'supabase.auth.token-code-verifier');
  }

  String _key(String key) => '$projectRef:$key';
  @override
  Future<String?> getItem({required String key}) async {
    final secure = await storage.read(key: _key(key));
    final legacy = await SharedPreferences.getInstance();
    final old = legacy.getString(key);
    if (old != null) {
      if (secure == null) {
        await storage.write(key: _key(key), value: old);
        if (await storage.read(key: _key(key)) != old) {
          throw StateError(
            'Secure verification storage could not be verified.',
          );
        }
      }
      await legacy.remove(key);
    }
    return secure ?? old;
  }

  @override
  Future<void> setItem({required String key, required String value}) async {
    await storage.write(key: _key(key), value: value);
    final legacy = await SharedPreferences.getInstance();
    await legacy.remove(key);
  }

  @override
  Future<void> removeItem({required String key}) async {
    await storage.delete(key: _key(key));
    final legacy = await SharedPreferences.getInstance();
    await legacy.remove(key);
  }
}
