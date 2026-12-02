import 'package:flutter/material.dart';
import '../../services/auth_validation.dart';
import '../../theme/app_theme.dart';
import 'jm_logo.dart';
import 'jm_text_field.dart';

/// Keep unfinished input quiet. After submission, recheck corrections (including
/// dependent fields such as password confirmation) without another button tap.
class AuthForm extends StatefulWidget {
  const AuthForm({super.key, required this.child, this.onChanged});
  final Widget child;
  final VoidCallback? onChanged;

  @override
  State<AuthForm> createState() => AuthFormState();
}

class AuthFormState extends State<AuthForm> {
  final _form = GlobalKey<FormState>();
  bool _submitted = false;

  bool validate() {
    FocusScope.of(context).unfocus();
    if (!_submitted) setState(() => _submitted = true);
    return _form.currentState!.validate();
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    autovalidateMode:
        _submitted
            ? AutovalidateMode.onUserInteraction
            : AutovalidateMode.disabled,
    onChanged: widget.onChanged,
    child: widget.child,
  );
}

class AuthFormPage extends StatelessWidget {
  const AuthFormPage({
    super.key,
    required this.title,
    required this.subtitle,
    required this.children,
  });
  final String title;
  final String subtitle;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const JMLogoWidget(),
                  const SizedBox(height: 28),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AppColors.secondaryTextOf(context),
                    ),
                  ),
                  const SizedBox(height: 28),
                  ...children,
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class AuthPasswordField extends StatefulWidget {
  const AuthPasswordField({
    super.key,
    required this.controller,
    required this.label,
    required this.validator,
    this.newPassword = false,
    this.onChanged,
    this.onSubmitted,
  });
  final TextEditingController controller;
  final String label;
  final FormFieldValidator<String> validator;
  final bool newPassword;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  @override
  State<AuthPasswordField> createState() => _AuthPasswordFieldState();
}

class AuthNewPasswordFields extends StatelessWidget {
  const AuthNewPasswordFields({
    super.key,
    required this.password,
    required this.confirmation,
    required this.onSubmitted,
    this.passwordLabel = 'Password',
  });

  final TextEditingController password;
  final TextEditingController confirmation;
  final VoidCallback onSubmitted;
  final String passwordLabel;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AuthPasswordField(
        controller: password,
        label: passwordLabel,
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
        controller: confirmation,
        label: 'Confirm password',
        newPassword: true,
        validator:
            (value) => AuthValidation.confirmPassword(value, password.text),
        onSubmitted: (_) => onSubmitted(),
      ),
    ],
  );
}

class _AuthPasswordFieldState extends State<AuthPasswordField> {
  bool _hidden = true;
  @override
  Widget build(BuildContext context) => JMTextField(
    controller: widget.controller,
    label: widget.label,
    obscureText: _hidden,
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: [
      widget.newPassword ? AutofillHints.newPassword : AutofillHints.password,
    ],
    textInputAction:
        widget.onSubmitted == null
            ? TextInputAction.next
            : TextInputAction.done,
    onFieldSubmitted: widget.onSubmitted,
    validator: widget.validator,
    onChanged: widget.onChanged,
    prefixIcon: Icons.lock_outline,
    suffixIcon: IconButton(
      tooltip: _hidden ? 'Show password' : 'Hide password',
      onPressed: () => setState(() => _hidden = !_hidden),
      icon: Icon(
        _hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined,
      ),
    ),
  );
}

class GoogleAuthButton extends StatelessWidget {
  const GoogleAuthButton({
    super.key,
    required this.onPressed,
    this.loading = false,
    this.label = 'Continue with Google',
  });
  final VoidCallback? onPressed;
  final bool loading;
  final String label;
  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: loading ? null : onPressed,
    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (loading)
            const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            Image.asset('assets/google_logo.webp', width: 22, height: 22),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              loading ? 'Connecting…' : label,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    ),
  );
}
