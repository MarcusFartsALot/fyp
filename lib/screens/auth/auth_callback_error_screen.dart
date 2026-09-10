import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../providers/providers.dart';
import '../../widgets/common/auth_form_widgets.dart';

class AuthCallbackErrorScreen extends ConsumerWidget {
  const AuthCallbackErrorScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(authServiceProvider);
    return AuthFormPage(
      title: 'Could not open account link',
      subtitle:
          service.callbackError ??
          'Please request a new verification or password reset email.',
      children: [
        TextButton(
          onPressed: () {
            service.clearCallbackError();
            context.go(service.hasSession ? '/home' : '/auth/login');
          },
          child: Text(
            service.hasSession ? 'Back to my notes' : 'Back to Sign In',
          ),
        ),
      ],
    );
  }
}
