import 'package:supabase_flutter/supabase_flutter.dart';
import '../data/models.dart';

/// Profile persistence. Authentication flows live in AuthService.
class SupabaseService {
  static final SupabaseService _instance = SupabaseService._();
  factory SupabaseService() => _instance;
  SupabaseService._() : _client = null;
  SupabaseService.withClient(SupabaseClient client) : _client = client;
  final SupabaseClient? _client;

  SupabaseClient get _db => _client ?? Supabase.instance.client;
  User? get currentUser => _db.auth.currentUser;
  String get uid => currentUser!.id;
  Stream<AuthState> get authStateChanges => _db.auth.onAuthStateChange;

  Future<UserProfile?> getProfile() async {
    final user = currentUser;
    if (user == null) return null;
    try {
      var data =
          await _db.from('profiles').select().eq('id', user.id).maybeSingle();
      if (data == null) {
        if (currentUser?.id != user.id) return null;
        // Only an authenticated user may initialize their profile. A trigger
        // or another device can win this race; never overwrite existing data.
        await _db
            .from('profiles')
            .upsert(
              {
                'id': user.id,
                'email': user.email ?? '',
                'full_name':
                    user.userMetadata?['full_name'] ??
                    user.userMetadata?['name'] ??
                    '',
              },
              onConflict: 'id',
              ignoreDuplicates: true,
            );
        data = await _db.from('profiles').select().eq('id', user.id).single();
      }
      if (currentUser?.id != user.id) return null;
      return UserProfile.fromMap(data);
    } catch (_) {
      // Authentication remains valid during an offline/profile-service error.
      // The profile provider retries on the next authentication refresh.
      return null;
    }
  }

  Future<void> updateProfile(UserProfile profile) async =>
      _db.from('profiles').update(_cloudValues(profile.toMap())).eq('id', uid);

  Map<String, dynamic> _cloudValues(Map<String, dynamic> values) =>
      Map<String, dynamic>.of(values)
        ..remove('theme_mode')
        ..remove('ui_text_scale');

  Future<void> _preferenceWrite = Future<void>.value();

  Future<void> updateProfilePreferences(
    Map<String, dynamic> values, {
    required String userId,
  }) {
    final patch = {
      for (final key in ['theme_mode', 'ui_text_scale', 'sync_status'])
        if (values.containsKey(key)) key: values[key],
    };
    if (patch.isEmpty) return Future<void>.value();
    // Serialize fast successive choices so an older request cannot finish last.
    final write = _preferenceWrite.then((_) async {
      if (currentUser?.id != userId) {
        throw StateError('Account changed before preferences could be saved.');
      }
      await _db
          .from('profiles')
          .update({
            ...patch,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', userId)
          .select('id')
          .single();
    });
    _preferenceWrite = write.then<void>((_) {}, onError: (Object _) {});
    return write;
  }
}
