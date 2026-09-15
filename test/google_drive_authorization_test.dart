import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:jm_notes/services/google_drive_backup.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

User linkedUser({
  String id = 'owner',
  String googleId = 'google-sub',
  String? googleEmail = 'linked@gmail.com',
  bool linked = true,
}) =>
    User.fromJson({
      'id': id,
      'aud': 'authenticated',
      'email': 'app-login@example.com',
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
      'created_at': '2026-09-15T00:00:00Z',
      'identities': [
        if (linked)
          {
            'id': googleId,
            'identity_id': 'identity-id',
            'user_id': id,
            'provider': 'google',
            'created_at': '2026-09-15T00:00:00Z',
            'identity_data': {
              'sub': googleId,
              if (googleEmail != null) 'email': googleEmail,
            },
          },
      ],
    })!;

class LinkedAuth extends Fake implements GoTrueClient {
  @override
  User? currentUser = linkedUser();
  @override
  Future<UserResponse> getUser([String? jwt]) async =>
      UserResponse.fromJson(currentUser?.toJson() ?? <String, dynamic>{});
}

class LinkedClient extends Fake implements SupabaseClient {
  LinkedClient(this.auth);
  @override
  final GoTrueClient auth;
}

class AccountBoundPlatform extends GoogleSignInPlatform {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(
        'Unexpected Google SDK call: ${invocation.memberName}',
      );
  final requests = <AuthorizationRequestDetails>[];
  bool authorized = true;
  void Function(AuthorizationRequestDetails)? onRequest;
  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) async {
    requests.add(params.request);
    onRequest?.call(params.request);
    if (authorized || params.request.promptIfUnauthorized) {
      return const ClientAuthorizationTokenData(accessToken: 'drive-token');
    }
    return null;
  }

  // Authentication/chooser calls throw above, so any reintroduced sign-in
  // flow fails these tests.
}

void main() {
  late LinkedAuth auth;
  late AccountBoundPlatform platform;
  late GoogleDriveBackup drive;
  setUp(() {
    auth = LinkedAuth();
    platform = AccountBoundPlatform();
    drive = GoogleDriveBackup(
      LinkedClient(auth),
      googlePlatform: platform,
      initializeGoogle: () async {},
    );
  });

  test(
    'already-authorized linked account connects without sign-in or consent',
    () async {
      final result = await drive.authorize('owner', interactive: true);
      expect(result.email, 'linked@gmail.com');
      expect(result.token, 'drive-token');
      expect(platform.requests, hasLength(1));
      final request = platform.requests.single;
      expect(request.email, 'linked@gmail.com');
      expect(request.email, isNot('app-login@example.com'));
      expect(request.userId, 'google-sub');
      expect(request.scopes, GoogleDriveBackup.scopes);
      expect(request.promptIfUnauthorized, isFalse);
    },
  );

  test(
    'first connection requests only Drive consent for the same linked account',
    () async {
      platform.authorized = false;
      await drive.authorize('owner', interactive: true);
      expect(platform.requests.map((r) => r.promptIfUnauthorized), [
        false,
        true,
      ]);
      expect(
        platform.requests.every(
          (r) => r.email == 'linked@gmail.com' && r.userId == 'google-sub',
        ),
        isTrue,
      );
    },
  );

  test('automatic backup never prompts when consent is missing', () async {
    platform.authorized = false;
    await expectLater(
      drive.authorize('owner', interactive: false),
      throwsA(isA<BackupException>()),
    );
    expect(platform.requests, hasLength(1));
    expect(platform.requests.single.promptIfUnauthorized, isFalse);
  });

  test(
    'unlinked or incomplete identity cannot fall back to another device account',
    () async {
      for (final user in [
        linkedUser(linked: false),
        linkedUser(googleEmail: null),
      ]) {
        auth.currentUser = user;
        await expectLater(
          drive.authorize('owner', interactive: true),
          throwsA(isA<BackupException>()),
        );
      }
      expect(platform.requests, isEmpty);
    },
  );

  test(
    'account switch after silent lookup stops before permission dialog',
    () async {
      platform.authorized = false;
      platform.onRequest =
          (_) => auth.currentUser = linkedUser(id: 'someone-else');
      await expectLater(
        drive.authorize('owner', interactive: true),
        throwsA(isA<BackupException>()),
      );
      expect(platform.requests, hasLength(1));
    },
  );

  test(
    'changing linked identity while permission is open rejects the token',
    () async {
      platform.authorized = false;
      platform.onRequest = (r) {
        if (r.promptIfUnauthorized) {
          auth.currentUser = linkedUser(
            googleId: 'new-sub',
            googleEmail: 'new@gmail.com',
          );
        }
      };
      await expectLater(
        drive.authorize('owner', interactive: true),
        throwsA(isA<BackupException>()),
      );
      expect(platform.requests, hasLength(2));
    },
  );
}
