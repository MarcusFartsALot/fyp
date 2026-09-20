import 'package:supabase_flutter/supabase_flutter.dart';

/// Google pictures belong to an active Google identity. Stale user metadata
/// after unlinking must not keep displaying a removed account's photograph.
String? googleProfilePhoto(User? user) {
  final google =
      user?.identities
          ?.where((identity) => identity.provider == 'google')
          .firstOrNull;
  if (google == null) return null;
  return googleIdentityPhoto(google, metadata: user?.userMetadata);
}

String? googleIdentityPhoto(
  UserIdentity identity, {
  Map<String, dynamic>? metadata,
}) {
  if (identity.provider != 'google') return null;
  for (final value in [
    identity.identityData?['avatar_url'],
    identity.identityData?['picture'],
    metadata?['avatar_url'],
    metadata?['picture'],
  ]) {
    final uri = value is String ? Uri.tryParse(value.trim()) : null;
    if (uri != null && uri.scheme == 'https' && uri.host.isNotEmpty) {
      return uri.toString();
    }
  }
  return null;
}
