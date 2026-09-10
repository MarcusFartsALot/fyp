import 'package:flutter/material.dart';
import '../../services/google_account_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common/auth_form_widgets.dart';
import '../../widgets/common/jm_surface_card.dart';

class UnlinkGoogleSheet extends StatefulWidget {
  const UnlinkGoogleSheet({
    super.key,
    required this.status,
    required this.service,
  });
  final GoogleAccountStatus status;
  final GoogleAccountService service;
  @override
  State<UnlinkGoogleSheet> createState() => _UnlinkGoogleSheetState();
}

class _UnlinkGoogleSheetState extends State<UnlinkGoogleSheet> {
  final _password = TextEditingController();
  final _form = GlobalKey<AuthFormState>();
  bool _busy = false;
  String? _error;
  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    if (_busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.unlink(
        password: _password.text,
        expectedUserId: widget.status.userId!,
      );
      if (!mounted) return;
      setState(() => _busy = false);
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = googleUnlinkErrorMessage(error);
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          24,
          24,
          24,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: AuthForm(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: JMIconBadge(icon: Icons.link_off_rounded),
              ),
              const SizedBox(height: 16),
              Text(
                'Unlink Google?',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Remove ${widget.status.email ?? 'Google'} as a sign-in method. Your notes and folders stay in this account.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              JMSurfaceCard(
                color: AppColors.subtleSurfaceOf(context),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'You’ll sign in with',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.status.emailSignInEmail!,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text('and your J&M password'),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Confirm your current J&M password to make sure you can still sign in.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.secondaryTextOf(context),
                ),
              ),
              const SizedBox(height: 12),
              AbsorbPointer(
                absorbing: _busy,
                child: AuthPasswordField(
                  controller: _password,
                  label: 'J&M password',
                  validator:
                      (value) =>
                          value == null || value.isEmpty
                              ? 'Enter your current password.'
                              : null,
                  onSubmitted: (_) => _confirm(),
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.error.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _error!,
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: AppColors.error),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _busy ? null : _confirm,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child:
                      _busy
                          ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                          : const Text(
                            'Confirm unlink',
                            textAlign: TextAlign.center,
                          ),
                ),
              ),
              TextButton(
                onPressed:
                    _busy ? null : () => Navigator.of(context).pop(false),
                child: const Text('Keep Google linked'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
