import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/providers.dart';
import '../../services/google_account_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common/jm_surface_card.dart';
import '../../widgets/common/account_action_feedback.dart';
import 'unlink_google_sheet.dart';

class GoogleLinkageCard extends ConsumerStatefulWidget {
  const GoogleLinkageCard({super.key});
  @override
  ConsumerState<GoogleLinkageCard> createState() => _GoogleLinkageCardState();
}

class _GoogleLinkageCardState extends ConsumerState<GoogleLinkageCard>
    with WidgetsBindingObserver {
  bool _busy = false;
  AccountFeedbackState? _feedback;
  String _feedbackTitle = '';
  String? _feedbackMessage;

  void _setFeedback(
    AccountFeedbackState? state,
    String title, [
    String? message,
  ]) {
    setState(() {
      _feedback = state;
      _feedbackTitle = title;
      _feedbackMessage = message;
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_busy) {
      ref.invalidate(googleAccountStatusProvider);
    }
  }

  Future<void> _link() async {
    if (_busy) return;
    setState(() => _busy = true);
    _setFeedback(AccountFeedbackState.working, 'Linking Google…');
    try {
      final result = await ref.read(googleAccountServiceProvider).link();
      if (!mounted) return;
      ref.invalidate(googleAccountStatusProvider);
      switch (result) {
        case GoogleLinkResult.linked:
          _setFeedback(
            AccountFeedbackState.success,
            'Google linked',
            'Your Google sign-in is ready. Your notes stay in this account.',
          );
        case GoogleLinkResult.cancelled:
          _setFeedback(null, '');
          break;
        case GoogleLinkResult.redirectStarted:
          _setFeedback(
            AccountFeedbackState.information,
            'Continue with Google',
            'Finish linking in Google, then return here.',
          );
      }
    } catch (error) {
      if (!mounted) return;
      ref.invalidate(googleAccountStatusProvider);
      _setFeedback(
        error is GoogleLinkUnconfirmedException
            ? AccountFeedbackState.information
            : AccountFeedbackState.error,
        error is GoogleLinkUnconfirmedException
            ? 'Check Google connection'
            : 'Could not link Google',
        googleLinkErrorMessage(error),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unlink(GoogleAccountStatus status) async {
    if (_busy || !status.canUnlink || status.userId == null) return;
    setState(() => _busy = true);
    _setFeedback(null, '');
    final service = ref.read(googleAccountServiceProvider);
    try {
      final unlinked = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        isDismissible: false,
        enableDrag: false,
        backgroundColor: AppColors.surfaceOf(context),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (_) => UnlinkGoogleSheet(status: status, service: service),
      );
      if (!mounted) return;
      ref.invalidate(googleAccountStatusProvider);
      if (unlinked == true) {
        _setFeedback(
          AccountFeedbackState.success,
          'Google unlinked',
          'Use your email and J&M password to sign in. Your notes stay in this account.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final statusAsync = ref.watch(googleAccountStatusProvider);
    final status = statusAsync.asData?.value;
    final linked = status?.isLinked == true;
    final loading = statusAsync.isLoading;
    final unavailable = statusAsync.hasError || (!loading && status == null);
    final statusText =
        loading
            ? 'Checking status…'
            : unavailable
            ? 'Status unavailable'
            : linked
            ? 'Linked with Google'
            : 'Not linked';
    final secondary = AppColors.secondaryTextOf(context);
    return JMSurfaceCard(
      margin: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.borderOf(context)),
                ),
                child: Image.asset('assets/google_logo.webp'),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Google linkage',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      statusText,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color:
                            linked && !loading ? AppColors.success : secondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (loading && _feedback != AccountFeedbackState.working) ...[
                const SizedBox(width: 8),
                const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ],
            ],
          ),
          if (!loading) ...[
            const SizedBox(height: 14),
            if (linked && status?.email != null) ...[
              Text(
                status!.email!,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 5),
            ],
            Text(
              unavailable
                  ? 'Check your connection and try again.'
                  : linked
                  ? 'Sign in with Google to access your same notes and folders.'
                  : 'Add Google as another way to sign in. Keep all your existing notes.',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: secondary),
            ),
            const SizedBox(height: 14),
            if (unavailable)
              OutlinedButton.icon(
                onPressed:
                    _busy
                        ? null
                        : () => ref.invalidate(googleAccountStatusProvider),
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Try again'),
              )
            else if (!linked)
              OutlinedButton(
                onPressed: _busy ? null : _link,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    _busy ? 'Linking…' : 'Link Google account',
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            else ...[
              OutlinedButton(
                onPressed:
                    _busy || !status!.canUnlink || status.userId == null
                        ? null
                        : () => _unlink(status),
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Text('Unlink Google', textAlign: TextAlign.center),
                ),
              ),
              if (!status!.canUnlink) ...[
                const SizedBox(height: 8),
                Text(
                  'Google is your only sign-in method. Keep it linked until another sign-in method is available.',
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: secondary),
                ),
              ],
            ],
          ],
          if (_feedback != null) ...[
            const SizedBox(height: 14),
            AccountActionFeedback(
              state: _feedback!,
              title: _feedbackTitle,
              message: _feedbackMessage,
            ),
          ],
        ],
      ),
    );
  }
}
