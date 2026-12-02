import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../providers/providers.dart';
import '../../services/auth_errors.dart';
import '../../services/auth_validation.dart';
import '../../widgets/common/auth_form_widgets.dart';
import '../../widgets/common/jm_button.dart';
import '../../widgets/common/jm_error_banner.dart';
import '../../widgets/common/jm_text_field.dart';

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});
  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _form = GlobalKey<AuthFormState>();
  final _email = TextEditingController();
  bool _busy = false;
  String? _error;
  bool _sent = false;
  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
      _sent = false;
    });
    try {
      await ref.read(authServiceProvider).sendPasswordReset(_email.text);
      if (mounted) setState(() => _sent = true);
    } catch (error) {
      if (mounted) setState(() => _error = authErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AuthFormPage(
    title: 'Reset password',
    subtitle: 'Enter your email to request a password reset link',
    children: [
      JMErrorBanner(
        message: _error,
        onDismiss: () => setState(() => _error = null),
      ),
      if (_sent)
        const Padding(
          padding: EdgeInsets.only(bottom: 20),
          child: Text(
            'If an account is associated with this email address, check your inbox or spam folder. Open the latest reset link on this device.',
          ),
        ),
      AuthForm(
        key: _form,
        child: AbsorbPointer(
          absorbing: _busy,
          child: JMTextField(
            controller: _email,
            label: 'Email',
            prefixIcon: Icons.email_outlined,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.done,
            validator: AuthValidation.email,
            onFieldSubmitted: (_) => _submit(),
            onChanged:
                (_) => setState(() {
                  _error = null;
                  _sent = false;
                }),
          ),
        ),
      ),
      const SizedBox(height: 24),
      JMButton(
        label: 'Send Reset Link',
        isLoading: _busy,
        onPressed: _busy ? null : _submit,
      ),
      const SizedBox(height: 16),
      TextButton(
        onPressed: _busy ? null : () => context.go('/auth/login'),
        child: const Text('Back to Sign In'),
      ),
    ],
  );
}
