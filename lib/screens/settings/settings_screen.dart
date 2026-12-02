// lib/screens/settings/settings_screen.dart
import '../../widgets/notebook/notebook_tool_sheets.dart';
import 'manual_sync_sheet.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../data/models.dart';
import '../../providers/providers.dart';
import '../../services/manual_sync_selection.dart';
import '../../services/sync_coordinator.dart';
import '../../services/sync_preference_service.dart';
import 'google_linkage_card.dart';
import 'appearance_sheets.dart';
import 'notification_settings_tile.dart';
import 'settings_tile.dart';
import '../../widgets/common/account_avatar.dart';
import '../../services/account_presentation.dart';
import 'cloud_backup_sheet.dart';
import '../../services/auth_errors.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final cachedProfile = ref.watch(profileProvider).valueOrNull;
    final profile = cachedProfile?.id == user?.id ? cachedProfile : null;
    final google = ref.watch(googleAccountDisplayProvider);
    final avatar =
        google?.isLinked == true
            ? google?.photoUrl ?? googleProfilePhoto(user)
            : null;
    final themeMode = ref.watch(appThemeModeProvider);
    final uiTextScale = ref.watch(uiTextScaleProvider);
    final syncEnabled = ref.watch(syncEnabledProvider);
    final syncInProgress = ref.watch(manualSyncInProgressProvider);
    final userId = user?.id;
    final colors = Theme.of(context).colorScheme;
    final fullName =
        profile?.fullName ??
        (user?.userMetadata?['full_name'] as String?) ??
        'Your account';
    final email = profile?.email ?? user?.email ?? '';

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                20,
                20,
                20,
                24 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                Text(
                  'Settings',
                  style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 24),
                if (user != null) ...[
                  Row(
                    children: [
                      AccountAvatar(photoUrl: avatar, size: 64),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              fullName.isEmpty ? 'Your account' : fullName,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              email,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: colors.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                ],
                const _SectionHeader(title: 'Account & security'),
                const GoogleLinkageCard(),
                const _SectionHeader(title: 'Appearance'),
                SettingsTile(
                  icon: Icons.contrast_rounded,
                  title: 'Theme',
                  subtitle: themeMode.label,
                  onTap: () => _showThemePicker(context, ref, themeMode),
                ),
                const _RowDivider(),
                SettingsTile(
                  icon: Icons.text_fields_rounded,
                  title: 'Text size',
                  subtitle: uiTextScale.label,
                  onTap:
                      () => _showUiTextScalePicker(context, ref, uiTextScale),
                ),
                if (userId != null) ...[
                  const _SectionHeader(title: 'Sync & backup'),
                  SettingsTile(
                    icon: Icons.cloud_outlined,
                    title: 'Cloud & backup',
                    subtitle: 'Manage your Google Drive backup',
                    onTap: () => showCloudBackupStatus(context),
                  ),
                  const _RowDivider(),
                  SettingsTile(
                    icon:
                        syncEnabled
                            ? Icons.sync_rounded
                            : Icons.sync_disabled_rounded,
                    title: 'Automatic sync',
                    subtitle:
                        syncEnabled
                            ? 'On · Keep your notes up to date'
                            : 'Off · Notes save on this device',
                    onTap:
                        syncInProgress
                            ? null
                            : () => _setSyncEnabled(
                              context,
                              ref,
                              userId,
                              !syncEnabled,
                            ),
                    trailing: Switch(
                      key: const ValueKey('settings_auto_sync'),
                      value: syncEnabled,
                      thumbIcon: WidgetStateProperty.resolveWith(
                        (states) => Icon(
                          states.contains(WidgetState.selected)
                              ? Icons.check_rounded
                              : Icons.close_rounded,
                          size: 16,
                        ),
                      ),
                      onChanged:
                          syncInProgress
                              ? null
                              : (value) =>
                                  _setSyncEnabled(context, ref, userId, value),
                    ),
                  ),
                  const _RowDivider(),
                  SettingsTile(
                    icon: Icons.cloud_sync_outlined,
                    title: syncInProgress ? 'Synchronizing…' : 'Sync now',
                    subtitle:
                        syncEnabled
                            ? 'Sync your latest changes'
                            : 'Choose which notes and folders to sync',
                    trailing:
                        syncInProgress
                            ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                            : null,
                    onTap:
                        syncInProgress
                            ? null
                            : () =>
                                syncEnabled
                                    ? _synchronizeNow(context, ref, userId)
                                    : _chooseManualSyncScope(
                                      context,
                                      ref,
                                      userId,
                                    ),
                  ),
                ],
                if (userId != null) ...[
                  const _SectionHeader(title: 'Notifications'),
                  const NotificationSettingsTile(),
                ],
                const _SectionHeader(title: 'About'),
                const SettingsTile(
                  icon: Icons.info_outline_rounded,
                  title: 'Version',
                  trailing: Text('1.0.0'),
                ),
                const _RowDivider(),
                SettingsTile(
                  icon: Icons.description_outlined,
                  title: 'Licenses',
                  onTap: () => showLicensePage(context: context),
                ),
                const SizedBox(height: 24),
                SettingsTile(
                  icon: Icons.logout_rounded,
                  title: 'Sign Out',
                  color: colors.error,
                  onTap: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    try {
                      messenger.clearSnackBars();
                      await ref.read(authServiceProvider).signOut();
                      if (context.mounted) context.go('/auth/login');
                    } catch (error) {
                      if (messenger.mounted) {
                        messenger.showSnackBar(
                          SnackBar(content: Text(authErrorMessage(error))),
                        );
                      }
                    }
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showThemePicker(
    BuildContext context,
    WidgetRef ref,
    AppThemeMode current,
  ) async {
    final choice = await showAppearanceSheet<AppThemeMode>(
      context,
      ThemePickerSheet(current: current),
    );
    if (choice == null || choice == current || !context.mounted) return;
    await SyncPreferenceService.instance.setThemeModeByUser(choice);
    if (!context.mounted) return;
    ref.read(appThemeModeProvider.notifier).state = choice;
    unawaited(_pushPendingProfilePreferences(ref));
  }

  Future<void> _showUiTextScalePicker(
    BuildContext context,
    WidgetRef ref,
    UiTextScale current,
  ) async {
    final choice = await showAppearanceSheet<UiTextScale>(
      context,
      TextSizePickerSheet(current: current),
    );
    if (choice == null || choice == current || !context.mounted) return;
    await SyncPreferenceService.instance.setUiTextScaleByUser(choice);
    if (!context.mounted) return;
    ref.read(uiTextScaleProvider.notifier).state = choice;
    unawaited(_pushPendingProfilePreferences(ref));
  }

  Future<void> _setSyncEnabled(
    BuildContext context,
    WidgetRef ref,
    String userId,
    bool enabled,
  ) async {
    final preference = SyncPreferenceService.instance;
    await preference.setByUser(enabled);
    ref.read(syncEnabledProvider.notifier).state = enabled;
    unawaited(_pushPendingProfilePreferences(ref));

    if (!context.mounted) return;
    if (!enabled) {
      _showMessage(
        context,
        'Automatic sync is off. Use Sync now to choose folders and documents.',
      );
      return;
    }

    await _synchronizeNow(context, ref, userId, enabledFromToggle: true);
  }

  Future<void> _synchronizeNow(
    BuildContext context,
    WidgetRef ref,
    String userId, {
    bool enabledFromToggle = false,
    ManualSyncSelection? selection,
  }) async {
    final progress = ref.read(manualSyncInProgressProvider.notifier);
    if (ref.read(manualSyncInProgressProvider)) {
      _showMessage(context, 'Synchronization is already in progress');
      return;
    }

    progress.state = true;
    try {
      final result = await ref
          .read(syncCoordinatorProvider)
          .synchronizeNow(userId, selection: selection);
      if (!context.mounted) return;
      final message = switch (result) {
        ManualSyncResult.completed =>
          enabledFromToggle
              ? 'Automatic sync is on and synchronization completed'
              : 'Synchronization completed successfully',
        ManualSyncResult.offline =>
          enabledFromToggle
              ? 'Automatic sync is on; Changes will sync when you are online'
              : 'No internet connection; your changes remain pending',
        ManualSyncResult.alreadyRunning =>
          'Synchronization is already in progress',
        ManualSyncResult.failed =>
          'Some items could not be synchronized; please try again',
      };
      _showMessage(context, message);
    } finally {
      progress.state = false;
    }
  }

  Future<void> _pushPendingProfilePreferences(WidgetRef ref) async {
    final preference = SyncPreferenceService.instance;
    final userId = preference.activeUserId;
    final values = preference.pendingRemoteValues;
    if (userId == null || values.isEmpty) return;
    try {
      await ref
          .read(supabaseServiceProvider)
          .updateProfilePreferences(values, userId: userId);
      await preference.markPendingRemoteValuesComplete(values, userId: userId);
      if (ref.context.mounted) ref.invalidate(profileProvider);
    } catch (_) {
      // SharedPreferences remains authoritative. profileProvider retries the
      // same narrow patch when the app reconnects.
    }
  }

  Future<void> _chooseManualSyncScope(
    BuildContext context,
    WidgetRef ref,
    String userId,
  ) async {
    final selectionService = ManualSyncSelectionService.instance;
    final initial = await selectionService.load(userId);
    if (!context.mounted || ref.read(currentUserProvider)?.id != userId) return;
    final selection = await showNotebookSheet<ManualSyncSelection>(
      context,
      ManualSyncSheet(userId: userId, initial: initial),
      useRootNavigator: true,
    );
    if (selection == null ||
        !context.mounted ||
        ref.read(currentUserProvider)?.id != userId) {
      return;
    }
    await selectionService.save(userId, selection);
    if (!context.mounted || ref.read(currentUserProvider)?.id != userId) return;
    await _synchronizeNow(context, ref, userId, selection: selection);
  }

  void _showMessage(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 28, bottom: 10),
    child: Text(
      title,
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class _RowDivider extends StatelessWidget {
  const _RowDivider();
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 40),
    child: Divider(
      height: 1,
      color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: .5),
    ),
  );
}
