import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:jm_notes/services/google_account_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

User account({
  bool linked = false,
  bool hasEmail = true,
  String id = 'original-user',
  String googleEmail = 'different@gmail.com',
}) =>
    User.fromJson({
      'id': id,
      'aud': 'authenticated',
      'email': 'original@example.com',
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
      'created_at': '2026-09-09T00:00:00Z',
      'identities': [
        if (hasEmail)
          {
            'id': id,
            'identity_id': 'email-identity',
            'user_id': id,
            'provider': 'email',
            'created_at': '2026-09-09T00:00:00Z',
            'identity_data': {'email': 'original@example.com'},
          },
        if (linked)
          {
            'id': 'google-sub',
            'identity_id': 'google-identity',
            'user_id': id,
            'provider': 'google',
            'created_at': '2026-09-09T00:00:00Z',
            'identity_data': {'email': googleEmail},
          },
      ],
    })!;

class FakeAuth implements GoTrueClient {
  @override
  User? currentUser = account();
  int links = 0;
  int unlinks = 0;
  Object? error;
  Object? identitiesError;
  bool commitBeforeError = false;
  AuthResponse? linkResponse;
  User? linkedUser;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<List<UserIdentity>> getUserIdentities() async {
    if (identitiesError != null) throw identitiesError!;
    return currentUser!.identities!;
  }

  @override
  Future<void> unlinkIdentity(UserIdentity identity) async {
    unlinks++;
    expect(identity.provider, 'google');
    expect(identity.identityId, 'google-identity');
    if (commitBeforeError) currentUser = account();
    if (error != null) throw error!;
    currentUser = account();
  }

  @override
  Future<AuthResponse> linkIdentityWithIdToken({
    required OAuthProvider provider,
    required String idToken,
    String? accessToken,
    String? nonce,
    String? captchaToken,
  }) async {
    links++;
    expect(provider, OAuthProvider.google);
    expect(idToken, 'test-id-token');
    if (commitBeforeError) currentUser = linkedUser ?? account(linked: true);
    if (error != null) throw error!;
    currentUser = linkedUser ?? account(linked: true);
    return linkResponse ?? AuthResponse(user: currentUser);
  }
}

class FakeClient implements SupabaseClient {
  @override
  final FakeAuth auth = FakeAuth();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const credentials = GoogleCredentials(
  idToken: 'test-id-token',
  accessToken: 'test-access-token',
  email: 'different@gmail.com',
  fullName: 'Google Name',
);

void main() {
  for (final shape in ['stale identities', 'missing session']) {
    test(
      'real SDK reconciles a successful link with $shape in its response',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        var committed = false;
        var mutations = 0;
        final payload = base64Url
            .encode(
              utf8.encode(
                jsonEncode({'exp': 4102444800, 'sub': 'original-user'}),
              ),
            )
            .replaceAll('=', '');
        Map<String, dynamic> session(User user) => {
          'access_token': 'eyJhbGciOiJIUzI1NiJ9.$payload.test',
          'refresh_token': 'test-refresh',
          'token_type': 'bearer',
          'expires_in': 3600,
          'user': user.toJson(),
        };
        server.listen((request) async {
          request.response.headers.contentType = ContentType.json;
          if (request.uri.path == '/auth/v1/token') {
            final data = jsonDecode(await utf8.decoder.bind(request).join());
            expect(data['link_identity'], true);
            mutations++;
            committed = true;
            request.response.write(
              jsonEncode(
                shape == 'missing session'
                    ? {'user': account(linked: true).toJson()}
                    : session(account()),
              ),
            );
          } else {
            expect(request.uri.path, '/auth/v1/user');
            request.response.write(
              jsonEncode(account(linked: committed).toJson()),
            );
          }
          await request.response.close();
        });
        final client = SupabaseClient(
          'http://127.0.0.1:${server.port}',
          'synthetic-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        );
        addTearDown(client.dispose);
        await client.auth.setInitialSession(jsonEncode(session(account())));
        final service = GoogleAccountService(
          client,
          authenticate: () async => credentials,
        );
        expect(await service.link(), GoogleLinkResult.linked);
        expect(mutations, 1);
        expect(client.auth.currentUser!.id, 'original-user');
        expect((await service.fetchStatus()).email, credentials.email);
      },
    );
  }

  test(
    'link succeeds when immediate response has stale identities but fresh status confirms it',
    () async {
      final client =
          FakeClient()..auth.linkResponse = AuthResponse(user: account());
      final service = GoogleAccountService(
        client,
        authenticate: () async => credentials,
      );
      expect(await service.link(), GoogleLinkResult.linked);
      expect(client.auth.links, 1);
    },
  );

  test(
    'SDK error after server commits linking is reconciled as success',
    () async {
      final client =
          FakeClient()
            ..auth.commitBeforeError = true
            ..auth.error = const AuthException(
              'An error occurred on token verification.',
            );
      final service = GoogleAccountService(
        client,
        authenticate: () async => credentials,
      );
      expect(await service.link(), GoogleLinkResult.linked);
      expect(client.auth.currentUser!.id, 'original-user');
      expect(client.auth.links, 1);
    },
  );

  test(
    'different Google identity is not mistaken for successful requested link',
    () async {
      final client =
          FakeClient()
            ..auth.commitBeforeError = true
            ..auth.linkedUser = account(
              linked: true,
              googleEmail: 'other@gmail.com',
            )
            ..auth.error = const AuthException(
              'Conflict',
              code: 'identity_already_exists',
            );
      final service = GoogleAccountService(
        client,
        authenticate: () async => credentials,
      );
      await expectLater(service.link(), throwsA(same(client.auth.error)));
    },
  );

  test('account change after mutation cannot report success', () async {
    final client =
        FakeClient()..auth.linkedUser = account(linked: true, id: 'other-user');
    final service = GoogleAccountService(
      client,
      authenticate: () async => credentials,
    );
    await expectLater(service.link(), throwsException);
  });

  test(
    'unavailable confirmation reports uncertain outcome rather than false failure',
    () async {
      final client =
          FakeClient()
            ..auth.error = const AuthException('Response lost')
            ..auth.identitiesError = const AuthException('offline');
      final service = GoogleAccountService(
        client,
        authenticate: () async => credentials,
      );
      await expectLater(
        service.link(),
        throwsA(isA<GoogleLinkUnconfirmedException>()),
      );
    },
  );

  test(
    'authoritative link response survives a failed status refresh',
    () async {
      final client =
          FakeClient()..auth.identitiesError = const AuthException('offline');
      final service = GoogleAccountService(
        client,
        authenticate: () async => credentials,
      );
      expect(await service.link(), GoogleLinkResult.linked);
    },
  );

  test(
    'unlink response lost after commit is confirmed without a second mutation',
    () async {
      final client =
          FakeClient()
            ..auth.currentUser = account(linked: true)
            ..auth.commitBeforeError = true
            ..auth.error = const AuthException('Response lost');
      final service = GoogleAccountService(
        client,
        verifyPassword: (_, _) async => 'original-user',
      );
      await service.unlink(password: 'test', expectedUserId: 'original-user');
      expect(client.auth.unlinks, 1);
      expect((await service.fetchStatus()).isLinked, false);
    },
  );

  for (final cleanupFails in [false, true]) {
    test(
      'real Auth password verification uses an isolated session; cleanup fails=$cleanupFails',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final requests = <String>[];
        final payload = base64Url
            .encode(
              utf8.encode(
                jsonEncode({'exp': 4102444800, 'sub': 'original-user'}),
              ),
            )
            .replaceAll('=', '');
        server.listen((request) async {
          requests.add(request.uri.path);
          request.response.headers.contentType = ContentType.json;
          if (request.uri.path == '/token') {
            final data = jsonDecode(await utf8.decoder.bind(request).join());
            expect(data['email'], 'original@example.com');
            expect(data['password'], 'synthetic-test-password');
            request.response.write(
              jsonEncode({
                'access_token': 'eyJhbGciOiJIUzI1NiJ9.$payload.test',
                'refresh_token': 'synthetic-refresh-token',
                'token_type': 'bearer',
                'expires_in': 3600,
                'user': account(linked: true).toJson(),
              }),
            );
          } else {
            expect(request.uri.path, '/logout');
            expect(request.uri.queryParameters['scope'], 'local');
            request.response.statusCode = cleanupFails ? 503 : 200;
            request.response.write('{}');
          }
          await request.response.close();
        });
        final client = FakeClient()..auth.currentUser = account(linked: true);
        final originalUser = client.auth.currentUser;
        late GoTrueClient verifier;
        final service = GoogleAccountService(
          client,
          verificationAuthFactory: () {
            expect(client.auth.currentUser, same(originalUser));
            return verifier = GoTrueClient(
              url: 'http://127.0.0.1:${server.port}',
              autoRefreshToken: false,
            );
          },
        );
        await service.unlink(
          password: 'synthetic-test-password',
          expectedUserId: 'original-user',
        );
        expect(requests, ['/token', '/logout']);
        expect(verifier.currentSession, isNull);
        expect(client.auth.currentUser!.id, 'original-user');
        expect(client.auth.unlinks, 1);
      },
    );
  }

  test(
    'Supabase rejection reasons are never incorrectly labelled Wi-Fi failures',
    () {
      for (final code in [
        'manual_linking_disabled',
        'email_conflict_identity_not_deletable',
        'single_identity_not_deletable',
        'email_provider_disabled',
        'captcha_failed',
        'insufficient_aal',
      ]) {
        final message = googleUnlinkErrorMessage(
          GoogleUnlinkException(
            GoogleUnlinkStep.removeGoogle,
            AuthException('raw-private-server-message', code: code),
          ),
        );
        expect(message, isNot(contains('connection')));
        expect(message, isNot(contains('raw-private-server-message')));
        expect(message, isNot(contains('Reference:')));
      }
      expect(
        googleUnlinkErrorMessage(
          const GoogleUnlinkException(
            GoogleUnlinkStep.verifyPassword,
            AuthException(
              'private',
              code: 'unexpected_failure',
              statusCode: '400',
            ),
          ),
        ),
        contains('password-unexpected_failure'),
      );
      expect(
        googleUnlinkErrorMessage(
          GoogleUnlinkException(
            GoogleUnlinkStep.removeGoogle,
            StateError('private'),
          ),
        ),
        contains('unlink-app'),
      );
      expect(
        googleUnlinkErrorMessage(
          AuthRetryableFetchException(message: 'private', statusCode: '503'),
        ),
        contains('authentication server'),
      );
      expect(
        googleUnlinkErrorMessage(
          AuthRetryableFetchException(message: 'private'),
        ),
        contains('could not be reached'),
      );
    },
  );

  test(
    'unlink verifies fallback password and preserves the same account',
    () async {
      final client = FakeClient()..auth.currentUser = account(linked: true);
      var verified = false;
      final service = GoogleAccountService(
        client,
        verifyPassword: (email, password) async {
          expect(email, 'original@example.com');
          expect(password, ' exact password ');
          expect(client.auth.unlinks, 0);
          verified = true;
          return 'original-user';
        },
      );
      expect((await service.fetchStatus()).canUnlink, true);
      await service.unlink(
        password: ' exact password ',
        expectedUserId: 'original-user',
      );
      expect(verified, true);
      expect(client.auth.unlinks, 1);
      expect(client.auth.currentUser!.id, 'original-user');
      expect((await service.fetchStatus()).isLinked, false);
    },
  );

  test(
    'Google-only identity is protected before verifying a password',
    () async {
      final client =
          FakeClient()
            ..auth.currentUser = account(linked: true, hasEmail: false);
      final service = GoogleAccountService(
        client,
        verifyPassword: (_, _) async => fail('No email fallback'),
      );
      expect((await service.fetchStatus()).canUnlink, false);
      await expectLater(
        service.unlink(password: 'password', expectedUserId: 'original-user'),
        throwsException,
      );
      expect(client.auth.unlinks, 0);
    },
  );

  for (final scenario in [
    'wrong password',
    'wrong user',
    'switched account',
    'removed fallback',
    'empty password',
    'stale sheet',
    'signed out',
  ]) {
    test('unlink rejects $scenario without deleting an identity', () async {
      final client = FakeClient()..auth.currentUser = account(linked: true);
      final service = GoogleAccountService(
        client,
        verifyPassword: (_, _) async {
          if (scenario == 'wrong password') {
            throw const AuthException('Invalid', code: 'invalid_credentials');
          }
          if (scenario == 'switched account') {
            client.auth.currentUser = account(linked: true, id: 'other-user');
          }
          if (scenario == 'removed fallback') {
            client.auth.currentUser = account(linked: true, hasEmail: false);
          }
          return scenario == 'wrong user' ? 'other-user' : 'original-user';
        },
      );
      if (scenario == 'signed out') client.auth.currentUser = null;
      await expectLater(
        service.unlink(
          password: scenario == 'empty password' ? '' : 'password',
          expectedUserId:
              scenario == 'stale sheet' ? 'other-user' : 'original-user',
        ),
        throwsException,
      );
      expect(client.auth.unlinks, 0);
    });
  }

  test(
    'concurrent unlink and link are rejected while password check is pending',
    () async {
      final client = FakeClient()..auth.currentUser = account(linked: true);
      final verification = Completer<String>();
      final service = GoogleAccountService(
        client,
        verifyPassword: (_, _) => verification.future,
      );
      final pending = service.unlink(
        password: 'password',
        expectedUserId: 'original-user',
      );
      await expectLater(
        service.unlink(password: 'password', expectedUserId: 'original-user'),
        throwsException,
      );
      await expectLater(service.link(), throwsException);
      verification.complete('original-user');
      await pending;
      expect(client.auth.unlinks, 1);
      expect(client.auth.links, 0);
    },
  );

  test('backend refusal preserves identity and permits retry', () async {
    final client =
        FakeClient()
          ..auth.currentUser = account(linked: true)
          ..auth.error = const AuthException(
            'Last identity',
            code: 'single_identity',
          );
    final service = GoogleAccountService(
      client,
      verifyPassword: (_, _) async => 'original-user',
    );
    await expectLater(
      service.unlink(password: 'password', expectedUserId: 'original-user'),
      throwsA(
        isA<GoogleUnlinkException>().having(
          (error) => error.step,
          'step',
          GoogleUnlinkStep.removeGoogle,
        ),
      ),
    );
    expect((await service.fetchStatus()).isLinked, true);
    expect(
      googleUnlinkErrorMessage(client.auth.error!),
      contains('only sign-in method'),
    );
    client.auth.error = null;
    await service.unlink(password: 'password', expectedUserId: 'original-user');
    expect((await service.fetchStatus()).isLinked, false);
  });

  test(
    'links a different Google email while keeping the original user ID',
    () async {
      final client = FakeClient();
      final service = GoogleAccountService(
        client,
        authenticate: () async => credentials,
      );
      expect((await service.fetchStatus()).isLinked, false);
      expect(await service.link(), GoogleLinkResult.linked);
      expect(client.auth.currentUser!.id, 'original-user');
      expect(client.auth.currentUser!.email, 'original@example.com');
      final status = await service.fetchStatus();
      expect(status.isLinked, true);
      expect(status.email, 'different@gmail.com');
    },
  );

  test('signed-out users cannot start linking', () async {
    final client = FakeClient()..auth.currentUser = null;
    final service = GoogleAccountService(
      client,
      authenticate: () async => fail('picker must not open'),
    );
    await expectLater(
      service.link(),
      throwsA(isA<AuthSessionMissingException>()),
    );
    expect(client.auth.links, 0);
  });

  test('account switch while picker is open stops the link', () async {
    final client = FakeClient();
    final picker = Completer<GoogleCredentials>();
    final service = GoogleAccountService(
      client,
      authenticate: () => picker.future,
    );
    final result = service.link();
    client.auth.currentUser = account(id: 'another-user');
    final assertion = expectLater(result, throwsA(isA<AuthException>()));
    picker.complete(credentials);
    await assertion;
    expect(client.auth.links, 0);
  });

  test('native cancellation leaves the existing identity unchanged', () async {
    final client = FakeClient();
    final service = GoogleAccountService(
      client,
      authenticate:
          () async =>
              throw const GoogleSignInException(
                code: GoogleSignInExceptionCode.canceled,
              ),
    );
    expect(await service.link(), GoogleLinkResult.cancelled);
    expect(client.auth.links, 0);
    expect(client.auth.currentUser!.id, 'original-user');
  });

  for (final code in ['identity_already_exists', 'manual_linking_disabled']) {
    test('$code preserves account and returns an actionable error', () async {
      final client = FakeClient();
      final error = AuthException('Rejected', code: code);
      client.auth.error = error;
      final service = GoogleAccountService(
        client,
        authenticate: () async => credentials,
      );
      await expectLater(service.link(), throwsA(same(error)));
      expect(client.auth.currentUser!.id, 'original-user');
      expect((await service.fetchStatus()).isLinked, false);
      expect(
        googleLinkErrorMessage(error),
        contains(
          code == 'identity_already_exists'
              ? 'another J&M account'
              : 'not enabled yet',
        ),
      );
    });
  }
}
