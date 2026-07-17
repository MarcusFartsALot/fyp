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

class SignUpScreen extends ConsumerStatefulWidget {
  const SignUpScreen({super.key});

  @override
  ConsumerState<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends ConsumerState<SignUpScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  bool _isEmailLoading = false;
  bool _isGoogleLoading = false;
  bool _obscurePass = true;
  bool _obscureConfirmPass = true;
  String? _errorMessage;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  void _clearError() {
    if (_errorMessage != null) setState(() => _errorMessage = null);
  }

  String _friendlyAuthError(String message) {
    final m = message.toLowerCase();

    if (m.contains('already registered') ||
        m.contains('already been registered') ||
        m.contains('user already exists') ||
        m.contains('already exists')) {
      return 'An account with this email already exists. Please sign in instead.';
    }
    if (m.contains('invalid email')) {
      return 'Please enter a valid email address.';
    }
    if (m.contains('password')) {
      return 'Password does not meet the security requirements.';
    }
    if (m.contains('rate limit') || m.contains('too many')) {
      return 'Too many attempts. Please try again shortly.';
    }
    if (m.contains('network') || m.contains('connection')) {
      return 'Network error. Please check your internet connection.';
    }
    return message;
  }

  Future<void> _signUp() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isEmailLoading = true;
      _errorMessage = null;
    });

    try {
      final bool emailExists = await Supabase.instance.client.rpc(
        'check_if_email_exists',
        params: {'email_to_check': _emailCtrl.text.trim()},
      );

      if (emailExists) {
        setState(() {
          _isEmailLoading = false;
          _errorMessage =
              'An account with this email already exists. Please sign in instead.';
        });
        return;
      }

      final res = await ref.read(supabaseServiceProvider).signUp(
            email: _emailCtrl.text.trim(),
            password: _passwordCtrl.text,
            fullName: _nameCtrl.text.trim(),
          );

      if (!mounted) return;

      if (res.session != null) {
        context.go('/home');
      } else if (res.user != null) {
        setState(() => _isEmailLoading = false);
        _showEmailConfirmationDialog();
      } else {
        setState(() {
          _isEmailLoading = false;
          _errorMessage = 'Sign up failed. Please try again.';
        });
      }
    } on AuthException catch (e) {
      setState(() {
        _isEmailLoading = false;
        _errorMessage = _friendlyAuthError(e.message);
      });
    } catch (e) {
      setState(() {
        _isEmailLoading = false;
        _errorMessage = _friendlyAuthError(e.toString());
      });
    }
  }

  Future<void> _signUpWithGoogle() async {
    setState(() {
      _isGoogleLoading = true;
      _errorMessage = null;
    });
    try {
      final result = await ref
          .read(supabaseServiceProvider)
          .signInWithGoogle(isSignUp: true);

      if (!mounted) return;

      if (result.isCancelled) {
        setState(() => _isGoogleLoading = false);
        return;
      }

      if (result.isExistingUser) {
        setState(() {
          _isGoogleLoading = false;
          _errorMessage =
              'This Google account is already registered. Please sign in instead.';
        });
        return;
      }

      context.go('/home');
    } catch (e) {
      if (mounted) {
        setState(() {
          _isGoogleLoading = false;
          _errorMessage = 'Google Sign-Up failed. Please try again.';
        });
      }
    }
  }

  void _showEmailConfirmationDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        title: const Text('Check your email'),
        content: Text(
            'We sent a confirmation link to ${_emailCtrl.text.trim()}.\n\nClick the link in the email, then come back and sign in.'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              context.go('/auth/login');
            },
            child: const Text('Go to Sign In'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAnyLoading = _isEmailLoading || _isGoogleLoading;

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 12),
                const JMLogoWidget(),
                const SizedBox(height: 24),
                Text(
                  'Create your account',
                  style: Theme.of(context)
                      .textTheme
                      .headlineMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'Start capturing smart notes today',
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(color: AppColors.textSecondary),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 32),
                JMErrorBanner(
                  message: _errorMessage,
                  onDismiss: () => setState(() => _errorMessage = null),
                ),
                AbsorbPointer(
                  absorbing: isAnyLoading,
                  child: Column(
                    children: [
                      JMTextField(
                        controller: _nameCtrl,
                        label: 'Full Name',
                        hint: 'Jun Quan',
                        prefixIcon: Icons.person_outline,
                        textCapitalization: TextCapitalization.words,
                        onChanged: (_) => _clearError(),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) {
                            return 'Full name is required';
                          }
                          final trimmed = v.trim();
                          if (trimmed.length < 2) {
                            return 'Name must be at least 2 characters';
                          }
                          if (!RegExp(r"^[a-zA-Z\s'\-]+$").hasMatch(trimmed)) {
                            return 'Only contain letters, spaces, hyphens, or apostrophes';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 14),

                      JMTextField(
                        controller: _emailCtrl,
                        label: 'Email',
                        hint: 'test@gmail.com',
                        keyboardType: TextInputType.emailAddress,
                        prefixIcon: Icons.email_outlined,
                        onChanged: (_) => _clearError(),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) {
                            return 'Email is required';
                          }
                          final emailRegExp =
                              RegExp(r'''^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$''');
                          if (!emailRegExp.hasMatch(v.trim())) {
                            return 'Enter a valid email address (e.g., test@gmail.com)';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 14),
                      JMTextField(
                        controller: _passwordCtrl,
                        label: 'Password',
                        hint: 'Min. 8 chars (A-z, 0-9, special char)',
                        obscureText: _obscurePass,
                        prefixIcon: Icons.lock_outline,
                        onChanged: (_) => _clearError(),
                        suffixIcon: IconButton(
                          icon: Icon(
                              _obscurePass
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              color: AppColors.textSecondary),
                          onPressed: () =>
                              setState(() => _obscurePass = !_obscurePass),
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
                      const SizedBox(height: 14),

                      // ── Enhanced Confirm Password Field ──
                      JMTextField(
                        controller: _confirmCtrl,
                        label: 'Confirm Password',
                        hint: 'Re-enter your password',
                        obscureText: _obscureConfirmPass,
                        prefixIcon: Icons.lock_outline,
                        onChanged: (_) => _clearError(),
                        suffixIcon: IconButton(
                          icon: Icon(
                              _obscureConfirmPass
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              color: AppColors.textSecondary),
                          onPressed: () => setState(
                              () => _obscureConfirmPass = !_obscureConfirmPass),
                        ),
                        validator: (v) {
                          if (v == null || v.isEmpty) {
                            return 'Please confirm your password';
                          }
                          if (v != _passwordCtrl.text) {
                            return 'Passwords do not match';
                          }
                          return null;
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                JMButton(
                  label: 'Create Account',
                  onPressed: isAnyLoading ? null : _signUp,
                  isLoading: _isEmailLoading,
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                        child:
                            Divider(color: Colors.grey.shade300, thickness: 1)),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text('or',
                          style: TextStyle(
                              color: Colors.grey.shade500, fontSize: 14)),
                    ),
                    Expanded(
                        child:
                            Divider(color: Colors.grey.shade300, thickness: 1)),
                  ],
                ),
                const SizedBox(height: 20),
                OutlinedButton(
                  onPressed: isAnyLoading ? null : _signUpWithGoogle,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 50),
                    side: BorderSide(color: Colors.grey.shade300, width: 1.2),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black87,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _isGoogleLoading
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                    Colors.black54),
                              ),
                            )
                          : Image.asset('assets/google_logo.webp',
                              height: 22, width: 22),
                      const SizedBox(width: 12),
                      Text(
                          _isGoogleLoading
                              ? 'Connecting...'
                              : 'Sign up with Google',
                          style: const TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 15)),
                    ],
                  ),
                ),
                const SizedBox(height: 32),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('Already have an account? ',
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(color: AppColors.textSecondary)),
                    GestureDetector(
                      onTap:
                          isAnyLoading ? null : () => context.go('/auth/login'),
                      child: Text('Sign in',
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
