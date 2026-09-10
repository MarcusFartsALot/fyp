import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../providers/providers.dart';
import '../../services/auth_errors.dart';
import '../../services/auth_service.dart';
import '../../services/auth_validation.dart';
import '../../widgets/common/auth_form_widgets.dart';
import '../../widgets/common/jm_button.dart';
import '../../widgets/common/jm_error_banner.dart';
import '../../widgets/common/jm_text_field.dart';

class SignUpScreen extends ConsumerStatefulWidget {
  const SignUpScreen({super.key});
  @override
  ConsumerState<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends ConsumerState<SignUpScreen> {
  final _form = GlobalKey<AuthFormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  bool _google = false;
  String? _error;
  String? _confirmationEmail;
  String? _message;
  @override
  void dispose() {
    for (final c in [_name, _email, _password, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit({bool google = false}) async {
    if (_busy || (!google && !_form.currentState!.validate())) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _google = google;
      _error = null;
    });
    try {
      final service = ref.read(authServiceProvider);
      if (google) {
        final result = await service.signUpWithGoogle();
        if (result == GoogleAuthResult.authenticated && mounted) {
          context.go('/home');
        }
      } else {
        final response = await service.signUp(
          email: _email.text,
          password: _password.text,
          fullName: _name.text,
        );
        if (!mounted) return;
        _password.clear();
        _confirm.clear();
        if (response.session != null) {
          context.go('/home');
        } else {
          setState(
            () =>
                _confirmationEmail = AuthValidation.normalizeEmail(_email.text),
          );
        }
      }
    } catch (error) {
      if (mounted) setState(() => _error = authErrorMessage(error));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _google = false;
        });
      }
    }
  }

  Future<void> _resend() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      await ref
          .read(authServiceProvider)
          .resendVerification(_confirmationEmail!);
      if (mounted) {
        setState(
          () =>
              _message =
                  'If verification is pending, a new link has been sent.',
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = authErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AuthFormPage(
    title:
        _confirmationEmail == null ? 'Create your account' : 'Check your email',
    subtitle:
        _confirmationEmail == null
            ? 'Your notes, all in one place'
            : 'Check $_confirmationEmail for your verification link. Open it to verify your email, then return to sign in. If you don’t see it, check your spam folder.',
    children: [
      JMErrorBanner(
        message: _error,
        onDismiss: () => setState(() => _error = null),
      ),
      if (_confirmationEmail != null) ...[
        if (_message != null) Text(_message!),
        TextButton(
          onPressed: _busy ? null : _resend,
          child: const Text('Resend verification email'),
        ),
      ] else ...[
        AuthForm(
          key: _form,
          onChanged: () {
            if (_error != null) setState(() => _error = null);
          },
          child: AbsorbPointer(
            absorbing: _busy,
            child: Column(
              children: [
                JMTextField(
                  controller: _name,
                  label: 'Full name',
                  prefixIcon: Icons.person_outline,
                  autofillHints: const [AutofillHints.name],
                  textInputAction: TextInputAction.next,
                  textCapitalization: TextCapitalization.words,
                  validator: AuthValidation.name,
                ),
                const SizedBox(height: 16),
                JMTextField(
                  controller: _email,
                  label: 'Email',
                  prefixIcon: Icons.email_outlined,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  autofillHints: const [AutofillHints.email],
                  textInputAction: TextInputAction.next,
                  validator: AuthValidation.email,
                ),
                const SizedBox(height: 16),
                AuthPasswordField(
                  controller: _password,
                  label: 'Password',
                  newPassword: true,
                  validator: AuthValidation.newPassword,
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    'Use 8–128 characters with uppercase, lowercase, a number and a special character.',
                  ),
                ),
                AuthPasswordField(
                  controller: _confirm,
                  label: 'Confirm password',
                  newPassword: true,
                  validator:
                      (value) =>
                          AuthValidation.confirmPassword(value, _password.text),
                  onSubmitted: (_) => _submit(),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        JMButton(
          label: 'Create Account',
          isLoading: _busy && !_google,
          onPressed: _busy ? null : () => _submit(),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 18),
          child: Text('or', textAlign: TextAlign.center),
        ),
        GoogleAuthButton(
          label: 'Sign up with Google',
          loading: _google,
          onPressed: _busy ? null : () => _submit(google: true),
        ),
      ],
      const SizedBox(height: 20),
      TextButton(
        onPressed: _busy ? null : () => context.go('/auth/login'),
        child: Text(
          _confirmationEmail == null
              ? 'Already have an account? Sign in'
              : 'Back to Sign In',
          textAlign: TextAlign.center,
        ),
      ),
    ],
  );
}
