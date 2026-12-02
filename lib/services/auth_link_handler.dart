import 'dart:async';
import 'dart:convert';
import 'package:app_links/app_links.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'auth_service.dart';

/// Start after AuthService subscribes, so cold-start recovery events are kept.
class AuthLinkHandler {
  AuthLinkHandler(this.service, {this.createLinkClient});
  final AuthService service;
  final GoTrueClient Function()? createLinkClient;
  StreamSubscription<Uri>? _subscription;
  Digest? _lastLink;
  bool _handling = false;

  Future<void> start() async {
    try {
      if (kIsWeb) {
        await handle(Uri.base);
      } else {
        final links = AppLinks();
        _subscription = links.uriLinkStream.listen(
          (uri) => unawaited(handle(uri)),
          onError: (Object error) => service.reportCallbackError(error),
        );
        final initial = await links.getInitialLink();
        if (initial != null) await handle(initial);
      }
    } catch (error) {
      service.reportCallbackError(error);
    }
  }

  Future<void> handle(Uri uri) async {
    final isNativeCallback =
        uri.scheme == 'jmnotes' &&
        (uri.host == 'reset-password' || uri.host == 'auth-callback');
    if (!kIsWeb && !isNativeCallback) return;
    final isSignup = isNativeCallback && uri.host == 'auth-callback';
    final hasResult =
        isNativeCallback ||
        uri.queryParameters.containsKey('code') ||
        uri.queryParameters.containsKey('error') ||
        uri.fragment.contains('error=');
    if (!hasResult || _handling) return;
    final link = sha256.convert(utf8.encode(uri.toString()));
    if (_lastLink == link) return;
    _lastLink = link;
    _handling = true;
    try {
      final fragment = Uri.splitQueryString(uri.fragment);
      if (uri.queryParameters.containsKey('error') ||
          fragment.containsKey('error')) {
        throw const AuthException('Invalid account link');
      }
      if (isSignup) {
        await service.confirmSignup(() => _verifySignup(uri, fragment));
      } else if (isNativeCallback && createLinkClient != null) {
        final code = uri.queryParameters['code'];
        if (code == null || code.isEmpty) {
          throw const AuthException('Missing password reset code');
        }
        await service.openPasswordRecovery(code, createLinkClient!);
      } else {
        await service.auth.getSessionFromUrl(uri);
      }
    } on AuthRetryableFetchException catch (error) {
      _lastLink = null;
      service.reportCallbackError(error, signup: isSignup);
    } catch (error) {
      service.reportCallbackError(error, signup: isSignup);
    } finally {
      _handling = false;
    }
  }

  Future<void> _verifySignup(Uri uri, Map<String, String> fragment) async {
    const invalid = AuthException('Invalid signup link');
    final client = createLinkClient?.call();
    if (client == null) throw invalid;

    // The SDK installs a session when exchanging a PKCE code. Use a separate
    // client so the app remains signed out until the user enters a password.
    String? temporaryToken;
    try {
      final code = uri.queryParameters['code'];
      final User? user;
      if (code != null && code.isNotEmpty) {
        final verified = await client.exchangeCodeForSession(code);
        if (verified.redirectType == AuthChangeEvent.passwordRecovery.name) {
          throw invalid;
        }
        user = verified.session.user;
      } else {
        // Supabase resends can return signup credentials in the URI fragment.
        final token = fragment['access_token'];
        if (token == null ||
            token.isEmpty ||
            !const {'signup', 'email'}.contains(fragment['type'])) {
          throw invalid;
        }
        user = (await client.getUser(token)).user;
        temporaryToken = token;
      }
      if (user?.emailConfirmedAt == null) throw invalid;
    } finally {
      await AuthService.closeLinkClient(client, accessToken: temporaryToken);
    }
  }

  void dispose() {
    unawaited(_subscription?.cancel());
  }
}
