import 'dart:async';
import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'auth_service.dart';

/// Start after AuthService subscribes, so cold-start recovery events are kept.
class AuthLinkHandler {
  AuthLinkHandler(this.service);
  final AuthService service;
  StreamSubscription<Uri>? _subscription;
  String? _lastUri;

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
    final hasResult =
        uri.queryParameters.containsKey('code') ||
        uri.queryParameters.containsKey('error') ||
        uri.fragment.contains('error=');
    if (!hasResult || _lastUri == uri.toString()) return;
    _lastUri = uri.toString();
    try {
      await service.auth.getSessionFromUrl(uri);
    } catch (error) {
      service.reportCallbackError(error);
    }
  }

  void dispose() {
    unawaited(_subscription?.cancel());
  }
}
