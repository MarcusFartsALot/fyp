import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common/jm_button.dart';
import '../../widgets/common/jm_text_field.dart';
import '../../widgets/common/jm_logo.dart';
import '../../widgets/common/jm_error_banner.dart';

class UpdatePasswordScreen extends ConsumerStatefulWidget {
  const UpdatePasswordScreen({super.key});

  @override
  ConsumerState<UpdatePasswordScreen> createState() =>
      _UpdatePasswordScreenState();
}

class _UpdatePasswordScreenState extends ConsumerState<UpdatePasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _passwordCtrl = TextEditingController();

  bool _isLoading = false;
  bool _obscurePassword = true;
  String? _errorMessage;

  @override
  void dispose() {
    _passwordCtrl.dispose();
    super.dispose();
  }

  String _parseUpdateError(dynamic error) {
    if (error is AuthException) {
      return error.message;
    }
    return 'Failed to update password. Please try again.';
  }

  Future<void> _handlePasswordUpdate() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await Supabase.instance.client.auth.updateUser(
        UserAttributes(password: _passwordCtrl.text),
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Password updated successfully! Please log in.'),
            backgroundColor: Colors.green,
          ),
        );

        await Supabase.instance.client.auth.signOut();
        context.go('/auth/login');
      }
    } catch (e) {
      setState(() {
        _isLoading = false;
        _errorMessage = _parseUpdateError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 40),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: size.height * 0.05),
                const JMLogoWidget(),
                const SizedBox(height: 32),
                Text(
                  'Create New Password',
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'Please enter a strong new password for your account setup.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 36),
                JMErrorBanner(
                  message: _errorMessage,
                  onDismiss: () => setState(() => _errorMessage = null),
                ),
                AbsorbPointer(
                  absorbing: _isLoading,
                  child: JMTextField(
                    controller: _passwordCtrl,
                    label: 'New Password',
                    hint: 'Min. 8 chars (A-z, 0-9, special char)',
                    obscureText: _obscurePassword,
                    prefixIcon: Icons.lock_outline,
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        color: AppColors.textSecondary,
                      ),
                      onPressed: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                    ),
                    validator: (v) {
                      if (v == null || v.isEmpty) {
                        return 'Password is required';
                      }
                      if (v.length < 8) {
                        return 'Must be at least 8 characters long';
                      }
                      if (!RegExp(r'[A-Z]').hasMatch(v)) {
                        return 'Include at least one uppercase letter';
                      }
                      if (!RegExp(r'[a-z]').hasMatch(v)) {
                        return 'Include at least one lowercase letter';
                      }
                      if (!RegExp(r'[0-9]').hasMatch(v)) {
                        return 'Include at least one number';
                      }
                      if (!RegExp(r'''[!@#\$&*~%^()+=_\-{}|[\]:;"?<>,.]''')
                          .hasMatch(v)) {
                        return 'Include at least one special character';
                      }
                      return null;
                    },
                  ),
                ),
                const SizedBox(height: 28),
                JMButton(
                  label: 'Update Password',
                  onPressed: _isLoading ? null : _handlePasswordUpdate,
                  isLoading: _isLoading,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
