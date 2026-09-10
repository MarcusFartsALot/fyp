import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:jm_notes/services/secure_auth_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });
  test(
    'legacy session moves into secure storage and leaves no plaintext copy',
    () async {
      SharedPreferences.setMockInitialValues({
        'sb-project-auth-token': 'old-session',
        'theme': 'dark',
      });
      final store = SecureAuthStorage(projectRef: 'project');
      await store.initialize();
      expect(await store.accessToken(), 'old-session');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('sb-project-auth-token'), isNull);
      expect(prefs.getString('theme'), 'dark');
      await store.removePersistedSession();
      expect(await store.hasAccessToken(), false);
    },
  );
  test('migration does not replace a newer secure session', () async {
    FlutterSecureStorage.setMockInitialValues({
      'sb-project-auth-token': 'new-session',
    });
    SharedPreferences.setMockInitialValues({
      'sb-project-auth-token': 'old-session',
    });
    final store = SecureAuthStorage(projectRef: 'project');
    await store.initialize();
    expect(await store.accessToken(), 'new-session');
  });
  test(
    'PKCE verifier migration, write and deletion use secure storage',
    () async {
      const key = 'supabase.auth.token-code-verifier';
      SharedPreferences.setMockInitialValues({
        key: 'verifier/passwordRecovery',
      });
      final store = SecurePkceStorage(projectRef: 'project');
      expect(await store.getItem(key: key), 'verifier/passwordRecovery');
      expect((await SharedPreferences.getInstance()).getString(key), isNull);
      await store.setItem(key: key, value: 'new-verifier');
      expect(await store.getItem(key: key), 'new-verifier');
      await store.removeItem(key: key);
      expect(await store.getItem(key: key), isNull);
    },
  );
}
