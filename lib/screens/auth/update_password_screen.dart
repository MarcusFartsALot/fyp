import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../providers/providers.dart';
import '../../services/auth_errors.dart';
import '../../services/auth_validation.dart';
import '../../widgets/common/auth_form_widgets.dart';
import '../../widgets/common/jm_button.dart';
import '../../widgets/common/jm_error_banner.dart';

class UpdatePasswordScreen extends ConsumerStatefulWidget {
  const UpdatePasswordScreen({super.key});
  @override
  ConsumerState<UpdatePasswordScreen> createState() =>
      _UpdatePasswordScreenState();
}

class _UpdatePasswordScreenState extends ConsumerState<UpdatePasswordScreen> {
  final _form = GlobalKey<AuthFormState>();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  bool _updated = false;
  String? _error;
  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final service = ref.read(authServiceProvider);
      await service.updatePassword(_password.text);
      if (!mounted) return;
      _password.clear();
      _confirm.clear();
      setState(() => _updated = true);
      await service.signOut();
      if (mounted) context.go('/auth/login');
    } catch (error) {
      if (mounted) setState(() => _error = authErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = ref.watch(authServiceProvider);
    final allowed = service.isRecovering && !_updated;
    return AuthFormPage(
      title: _updated ? 'Password updated' : 'Create new password',
      subtitle:
          _updated
              ? 'Your password was updated. Sign in with your new password.'
              : allowed
              ? 'Use 8–128 characters with uppercase, lowercase, a number and a special character.'
              : 'This password reset link is invalid or has expired. Request a new link and open it on this device.',
      children: [
        JMErrorBanner(
          message: _error,
          onDismiss: () => setState(() => _error = null),
        ),
        if (allowed) ...[
          AuthForm(
            key: _form,
            onChanged: () {
              if (_error != null) setState(() => _error = null);
            },
            child: AbsorbPointer(
              absorbing: _busy,
              child: Column(
                children: [
                  AuthPasswordField(
                    controller: _password,
                    label: 'New password',
                    newPassword: true,
                    validator: AuthValidation.newPassword,
                  ),
                  const SizedBox(height: 16),
                  AuthPasswordField(
                    controller: _confirm,
                    label: 'Confirm password',
                    newPassword: true,
                    validator:
                        (value) => AuthValidation.confirmPassword(
                          value,
                          _password.text,
                        ),
                    onSubmitted: (_) => _submit(),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          JMButton(
            label: 'Update Password',
            isLoading: _busy,
            onPressed: _busy ? null : _submit,
          ),
        ] else if (!_updated)
          TextButton(
            onPressed: () => context.go('/auth/forgot-password'),
            child: const Text('Request a new reset link'),
          ),
        TextButton(
          onPressed:
              _busy
                  ? null
                  : () async {
                    try {
                      await service.signOut();
                      if (context.mounted) context.go('/auth/login');
                    } catch (error) {
                      if (mounted) {
                        setState(() => _error = authErrorMessage(error));
                      }
                    }
                  },
          child: const Text('Back to Sign In'),
        ),
      ],
    );
  }
}
