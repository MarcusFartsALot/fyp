/// Shared form rules. Passwords are never trimmed or otherwise rewritten.
abstract final class AuthValidation {
  static String normalizeEmail(String value) => value.trim().toLowerCase();

  static String? email(String? value) {
    final email = normalizeEmail(value ?? '');
    if (email.isEmpty) return 'Email is required';
    final parts = email.split('@');
    if (email.length > 254 || parts.length != 2) {
      return 'Enter a valid email address';
    }
    final local = parts.first;
    final domain = parts.last;
    if (local.isEmpty ||
        local.length > 64 ||
        local.startsWith('.') ||
        local.endsWith('.') ||
        local.contains('..') ||
        !RegExp(r"^[a-z0-9.!#$%&'*+/=?^_`{|}~-]+$").hasMatch(local) ||
        !domain.contains('.') ||
        domain
            .split('.')
            .any(
              (label) =>
                  label.isEmpty ||
                  label.length > 63 ||
                  !RegExp(r'^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$').hasMatch(label),
            )) {
      return 'Enter a valid email address';
    }
    return null;
  }

  static String? name(String? value) {
    final name = value?.trim() ?? '';
    if (name.isEmpty) return 'Full name is required';
    if (name.runes.length > 100) return 'Use 100 characters or fewer';
    if (RegExp(r'[\x00-\x1F\x7F]').hasMatch(name)) return 'Enter a valid name';
    return null;
  }

  static String? loginPassword(String? value) =>
      value == null || value.isEmpty ? 'Password is required' : null;

  static String? newPassword(String? value) {
    if (value == null || value.isEmpty) return 'Password is required';
    if (value.length < 8) return 'Use at least 8 characters';
    if (value.length > 128) return 'Use 128 characters or fewer';
    if (!RegExp(r'[A-Z]').hasMatch(value)) return 'Include an uppercase letter';
    if (!RegExp(r'[a-z]').hasMatch(value)) return 'Include a lowercase letter';
    if (!RegExp(r'[0-9]').hasMatch(value)) return 'Include a number';
    if (!RegExp(r'[^a-zA-Z0-9\s]').hasMatch(value)) {
      return 'Include a special character';
    }
    return null;
  }

  static String? confirmPassword(String? value, String password) =>
      value == null || value.isEmpty
          ? 'Confirm your password'
          : value != password
          ? 'Passwords do not match'
          : null;
}
