import 'package:supabase_flutter/supabase_flutter.dart';
import 'auth_errors.dart';

class GoogleRegistrationPolicy {
  static Future<void> check(String idToken, {required bool signingUp}) async {
    try {
      final response = await Supabase.instance.client.functions.invoke(
        'google-account-check',
        body: {'id_token': idToken},
      );
      final data = response.data;
      if (data is! Map ||
          data['linked'] is! bool ||
          data['email_account'] is! bool) {
        throw const AuthActionException(
          'Could not verify this Google account. Please try again.',
        );
      }
      validate(
        linked: data['linked'] as bool,
        emailAccount: data['email_account'] as bool,
        signingUp: signingUp,
      );
    } on AuthActionException {
      rethrow;
    } catch (_) {
      // Fail closed: never fall back to auto-registration from the login page.
      throw const AuthActionException(
        'Google account verification is temporarily unavailable. Please try again later.',
      );
    }
  }

  static void validate({
    required bool linked,
    required bool emailAccount,
    required bool signingUp,
  }) {
    if (!signingUp && !linked) {
      throw AuthActionException(
        emailAccount
            ? 'Sign in with your email and password, then link Google in Settings.'
            : 'No J&M account is linked to this Google account. Choose “Create one” to sign up first.',
      );
    }
    if (signingUp && linked) {
      throw const AuthActionException(
        'This Google account is already registered. Go to Sign in to continue.',
      );
    }
    if (signingUp && emailAccount) {
      throw const AuthActionException(
        'An account already uses this email. Sign in with your email and password, then link Google in Settings.',
      );
    }
  }
}
