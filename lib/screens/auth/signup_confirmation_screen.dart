import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/providers.dart';
import '../../widgets/common/auth_form_widgets.dart';
import '../../widgets/common/jm_button.dart';

class SignupConfirmationScreen extends ConsumerWidget {
  const SignupConfirmationScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => AuthFormPage(
    title: 'Email confirmed',
    subtitle: 'You can now sign in with the email and password you registered.',
    children: [
      JMButton(
        label: 'Back to Sign In',
        onPressed: () {
          ref.read(authServiceProvider).dismissSignupConfirmation();
          context.go('/auth/login');
        },
      ),
    ],
  );
}
