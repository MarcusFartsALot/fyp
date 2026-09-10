import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AuthActionException implements Exception {
  const AuthActionException(this.message);
  final String message;
}

String authErrorMessage(Object error) {
  if (error is AuthActionException) return error.message;
  if (error is AuthSessionMissingException) {
    return 'Your session has expired. Please sign in again.';
  }
  if (error is GoogleSignInException) {
    return error.code == GoogleSignInExceptionCode.clientConfigurationError
        ? 'Google sign-in is not configured for this app. Please contact the app administrator.'
        : 'Could not connect to Google. Please try again.';
  }
  if (error is AuthException) {
    switch (error.code) {
      case 'invalid_credentials':
        return 'Invalid email or password. Please try again.';
      case 'email_not_confirmed':
        return 'Verify your email before signing in. You can resend the verification email below.';
      case 'user_already_exists':
      case 'email_exists':
        return 'An account with this email already exists. Sign in or reset your password.';
      case 'email_address_invalid':
      case 'validation_failed':
        return 'Check your email address and try again.';
      case 'weak_password':
        return 'Choose a stronger password with uppercase, lowercase, a number and a special character.';
      case 'same_password':
        return 'Choose a password different from your current password.';
      case 'over_request_rate_limit':
      case 'over_email_send_rate_limit':
      case 'over_sms_send_rate_limit':
        return 'Too many attempts. Please wait a minute and try again.';
      case 'otp_expired':
      case 'flow_state_expired':
      case 'flow_state_not_found':
        return 'This link is invalid or has expired. Please request a new one.';
      case 'signup_disabled':
        return 'New registrations are currently unavailable. Please try again later.';
      case 'provider_disabled':
        return 'This sign-in method is currently unavailable.';
      case 'session_expired':
      case 'session_not_found':
        return 'Your session has expired. Please sign in again.';
    }
    // Older Auth servers may omit structured codes. Never expose raw responses.
    final message = error.message.toLowerCase();
    if (message.contains('invalid login credentials')) {
      return 'Invalid email or password. Please try again.';
    }
    if (message.contains('already registered')) {
      return 'An account with this email already exists. Sign in or reset your password.';
    }
    if (error.statusCode == '429') {
      return 'Too many attempts. Please wait a minute and try again.';
    }
  }
  return 'Unable to connect to the authentication service. Check your connection and try again.';
}
