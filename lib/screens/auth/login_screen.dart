import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../providers/providers.dart';
import '../../services/auth_errors.dart';
import '../../services/auth_service.dart';
import '../../services/auth_validation.dart';
import '../../widgets/common/auth_form_widgets.dart';
import '../../widgets/common/jm_button.dart';
import '../../widgets/common/jm_error_banner.dart';
import '../../widgets/common/jm_text_field.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _form = GlobalKey<AuthFormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _google = false;
  bool _needsVerification = false;
  String? _error;
  String? _message;
  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit({bool google = false}) async {
    if (_busy || (!google && !_form.currentState!.validate())) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _google = google;
      _error = null;
      _message = null;
    });
    try {
      final service = ref.read(authServiceProvider);
      if (google) {
        final result = await service.signInWithGoogle();
        if (result != GoogleAuthResult.authenticated) return;
      } else {
        await service.signIn(email: _email.text, password: _password.text);
      }
      if (mounted && service.hasSession) context.go('/home');
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = authErrorMessage(error);
          _needsVerification =
              error is AuthException && error.code == 'email_not_confirmed';
        });
      }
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
    });
    try {
      await ref.read(authServiceProvider).resendVerification(_email.text);
      if (mounted) {
        setState(
          () =>
              _message =
                  'If verification is pending, a new link has been sent. Check your inbox or spam folder and open the link to confirm your email.',
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = authErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final callbackError = ref.watch(authServiceProvider).callbackError;
    return AuthFormPage(
      title: 'Welcome back',
      subtitle: 'Sign in to continue to J&M Notes',
      children: [
        JMErrorBanner(
          message: _error ?? callbackError,
          onDismiss:
              () => setState(() {
                _error = null;
                ref.read(authServiceProvider).callbackError = null;
              }),
        ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(_message!),
          ),
        AuthForm(
          key: _form,
          child: AbsorbPointer(
            absorbing: _busy,
            child: Column(
              children: [
                JMTextField(
                  controller: _email,
                  label: 'Email',
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [
                    AutofillHints.username,
                    AutofillHints.email,
                  ],
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  prefixIcon: Icons.email_outlined,
                  validator: AuthValidation.email,
                  onChanged:
                      (_) => setState(() {
                        _error = null;
                        _needsVerification = false;
                        _message = null;
                      }),
                ),
                const SizedBox(height: 16),
                AuthPasswordField(
                  controller: _password,
                  label: 'Password',
                  validator: AuthValidation.loginPassword,
                  onChanged: (_) => setState(() => _error = null),
                  onSubmitted: (_) => _submit(),
                ),
              ],
            ),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: _busy ? null : () => context.go('/auth/forgot-password'),
            child: const Text('Forgot password?'),
          ),
        ),
        if (_needsVerification)
          TextButton(
            onPressed: _busy ? null : _resend,
            child: const Text('Resend verification email'),
          ),
        JMButton(
          label: 'Sign In',
          isLoading: _busy && !_google,
          onPressed: _busy ? null : () => _submit(),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 18),
          child: Text('or', textAlign: TextAlign.center),
        ),
        GoogleAuthButton(
          label: 'Sign in with Google',
          loading: _google,
          onPressed: _busy ? null : () => _submit(google: true),
        ),
        const SizedBox(height: 20),
        TextButton(
          onPressed: _busy ? null : () => context.go('/auth/signup'),
          child: const Text(
            "Don't have an account? Create one",
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }
}
