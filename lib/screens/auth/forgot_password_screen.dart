import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common/jm_button.dart';
import '../../widgets/common/jm_text_field.dart';
import '../../widgets/common/jm_logo.dart';
import '../../widgets/common/jm_error_banner.dart';

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();

  bool _isLoading = false;
  String? _errorMessage;
  String? _successMessage;

  @override
  void dispose() {
    _emailCtrl.dispose();
    super.dispose();
  }

  void _clearMessages() {
    if (_errorMessage != null) setState(() => _errorMessage = null);
    if (_successMessage != null) setState(() => _successMessage = null);
  }

  String _parseResetError(dynamic error) {
    if (error is AuthException) {
      final msg = error.message.toLowerCase();
      if (msg.contains('user not found')) {
        return 'No account discovered with this email.';
      }
      if (msg.contains('rate limit')) {
        return 'Too many password requests. Please try again shortly.';
      }
    }
    final errStr = error.toString().toLowerCase();
    if (errStr.contains('network') || errStr.contains('connection')) {
      return 'Network connection issue. Check your internet access.';
    }
    return 'Failed to send reset link. Please check your spelling and try again.';
  }

  Future<void> _handlePasswordReset() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _successMessage = null;
    });

    try {
      await ref
          .read(supabaseServiceProvider)
          .sendPasswordReset(_emailCtrl.text.trim());

      if (mounted) {
        setState(() {
          _isLoading = false;
          _successMessage =
              'A secure password recovery link has been dispatched to your email address.';
        });
      }
    } catch (e) {
      setState(() {
        _isLoading = false;
        _errorMessage = _parseResetError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.black87),
          onPressed: _isLoading ? null : () => context.go('/auth/login'),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: size.height * 0.02),
                const JMLogoWidget(),
                const SizedBox(height: 32),
                Text(
                  'Reset Password',
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'Enter your email address and we will forward a link to restore your account layout access.',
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
                if (_successMessage != null) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.green.shade50,
                      borderRadius: BorderRadius.circular(10),
                      border:
                          Border.all(color: Colors.green.shade200, width: 1.2),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.check_circle_outline,
                            color: Colors.green.shade700, size: 22),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            _successMessage!,
                            style: TextStyle(
                                color: Colors.green.shade800,
                                fontSize: 14,
                                height: 1.3),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
                AbsorbPointer(
                  absorbing: _isLoading,
                  child: JMTextField(
                    controller: _emailCtrl,
                    label: 'Email Address',
                    hint: 'test@gmail.com',
                    keyboardType: TextInputType.emailAddress,
                    prefixIcon: Icons.email_outlined,
                    onChanged: (_) => _clearMessages(),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) {
                        return 'Email address is required';
                      }
                      final emailRegExp =
                          RegExp(r'''^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$''');
                      if (!emailRegExp.hasMatch(v.trim())) {
                        return 'Enter a valid email address (e.g., name@domain.com)';
                      }
                      return null;
                    },
                  ),
                ),
                const SizedBox(height: 28),
                JMButton(
                  label: 'Send Reset Link',
                  onPressed: _isLoading ? null : _handlePasswordReset,
                  isLoading: _isLoading,
                ),
                const SizedBox(height: 32),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text("Remember your password? ",
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(color: AppColors.textSecondary)),
                    GestureDetector(
                      onTap:
                          _isLoading ? null : () => context.go('/auth/login'),
                      child: Text('Sign In',
                          style: Theme.of(context)
                              .textTheme
                              .bodyMedium
                              ?.copyWith(
                                  color: AppColors.primary,
                                  fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
