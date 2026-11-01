// lib/screens/settings/settings_screen.dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../data/folder_model.dart';
import '../../data/models.dart';
import '../../data/page_model.dart';
import '../../providers/providers.dart';
import '../../services/manual_sync_selection.dart';
import '../../services/sync_coordinator.dart';
import '../../services/sync_preference_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common/jm_surface_card.dart';
import 'google_linkage_card.dart';
import 'appearance_sheets.dart';
import 'notification_settings_tile.dart';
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
    final folders =
        !syncEnabled && userId != null
            ? ref.watch(foldersProvider).valueOrNull ?? const <Folder>[]
            : const <Folder>[];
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
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 112),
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
                _SettingsTile(
                  icon: Icons.contrast_rounded,
                  title: 'Theme',
                  subtitle: themeMode.label,
                  onTap: () => _showThemePicker(context, ref, themeMode),
                ),
                const _RowDivider(),
                _SettingsTile(
                  icon: Icons.text_fields_rounded,
                  title: 'Text size',
                  subtitle: uiTextScale.label,
                  onTap:
                      () => _showUiTextScalePicker(context, ref, uiTextScale),
                ),
                if (userId != null) ...[
                  const _SectionHeader(title: 'Sync & backup'),
                  _SettingsTile(
                    icon: Icons.cloud_outlined,
                    title: 'Cloud & backup',
                    subtitle: 'Manage your Google Drive backup',
                    onTap: () => showCloudBackupStatus(context),
                  ),
                  const _RowDivider(),
                  _SettingsTile(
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
                  _SettingsTile(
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
                                      folders,
                                    ),
                  ),
                ],
                if (userId != null) ...[
                  const _SectionHeader(title: 'Notifications'),
                  NotificationSettingsTile(userId: userId),
                ],
                const _SectionHeader(title: 'About'),
                const _SettingsTile(
                  icon: Icons.info_outline_rounded,
                  title: 'Version',
                  trailing: Text('1.0.0'),
                ),
                const _RowDivider(),
                _SettingsTile(
                  icon: Icons.description_outlined,
                  title: 'Licenses',
                  onTap: () => showLicensePage(context: context),
                ),
                const SizedBox(height: 24),
                _SettingsTile(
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
        'Automatic sync is off; Notes will continue saving locally; use '
        'Sync now to choose page types and folders',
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
    List<Folder> folders,
  ) async {
    final selectionService = ManualSyncSelectionService.instance;
    final initial = await selectionService.load(userId);
    if (!context.mounted) return;
    final selection = await showModalBottomSheet<ManualSyncSelection>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadii.sheet),
        ),
      ),
      builder: (_) => _ManualSyncSheet(initial: initial, folders: folders),
    );
    if (selection == null || !context.mounted) return;
    await selectionService.save(userId, selection);
    if (!context.mounted) return;
    await _synchronizeNow(context, ref, userId, selection: selection);
  }

  void _showMessage(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _ManualSyncSheet extends StatefulWidget {
  const _ManualSyncSheet({required this.initial, required this.folders});

  final ManualSyncSelection initial;
  final List<Folder> folders;

  @override
  State<_ManualSyncSheet> createState() => _ManualSyncSheetState();
}

class _ManualSyncSheetState extends State<_ManualSyncSheet> {
  late Set<String> _pageTypes;
  late Set<String> _folderIds;
  late bool _allFolders;
  late bool _includeHomePages;

  @override
  void initState() {
    super.initState();
    _pageTypes = Set<String>.from(widget.initial.pageTypes);
    _folderIds = Set<String>.from(widget.initial.folderIds);
    _allFolders = widget.initial.allFolders;
    _includeHomePages = widget.initial.includeHomePages;
  }

  ManualSyncSelection get _selection => ManualSyncSelection(
    pageTypes: _pageTypes,
    allFolders: _allFolders,
    folderIds: _folderIds,
    includeHomePages: _includeHomePages,
  );

  @override
  Widget build(BuildContext context) {
    final selection = _selection;
    return FractionallySizedBox(
      heightFactor: 0.88,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.disabledTextOf(context),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Choose data to sync',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            Text(
              'Page type and location choices are combined; Only data that '
              'matches both selections will be synchronized',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.secondaryTextOf(context),
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ListView(
                children: [
                  const _SectionHeader(title: 'Page types'),
                  _syncCheckbox(
                    key: const ValueKey('manual_sync_quicknote'),
                    title: 'Quicknotes',
                    icon: Icons.bolt_outlined,
                    value: _pageTypes.contains(PageType.quicknote),
                    onChanged:
                        (checked) =>
                            _togglePageType(PageType.quicknote, checked),
                  ),
                  _syncCheckbox(
                    key: const ValueKey('manual_sync_textdoc'),
                    title: 'Text documents',
                    icon: Icons.description_outlined,
                    value: _pageTypes.contains(PageType.textdoc),
                    onChanged:
                        (checked) => _togglePageType(PageType.textdoc, checked),
                  ),
                  _syncCheckbox(
                    key: const ValueKey('manual_sync_notebook'),
                    title: 'Notebooks',
                    icon: Icons.menu_book_outlined,
                    value: _pageTypes.contains(PageType.notebook),
                    onChanged:
                        (checked) =>
                            _togglePageType(PageType.notebook, checked),
                  ),
                  const SizedBox(height: 8),
                  const _SectionHeader(title: 'Locations'),
                  _syncCheckbox(
                    key: const ValueKey('manual_sync_home'),
                    title: 'Home',
                    subtitle: 'Pages that are not inside a folder',
                    icon: Icons.home_outlined,
                    value: _includeHomePages,
                    onChanged: (checked) {
                      setState(() => _includeHomePages = checked);
                    },
                  ),
                  _syncCheckbox(
                    key: const ValueKey('manual_sync_all_folders'),
                    title: 'All folders',
                    icon: Icons.folder_copy_outlined,
                    value: _allFolders,
                    onChanged: (checked) {
                      setState(() => _allFolders = checked);
                    },
                  ),
                  for (final folder in widget.folders)
                    Padding(
                      padding: const EdgeInsets.only(left: 14),
                      child: _syncCheckbox(
                        key: ValueKey('manual_sync_folder_${folder.id}'),
                        title: folder.folderName,
                        icon: folder.displayIcon,
                        value: _allFolders || _folderIds.contains(folder.id),
                        enabled: !_allFolders,
                        onChanged: (checked) {
                          setState(() {
                            if (checked) {
                              _folderIds.add(folder.id);
                            } else {
                              _folderIds.remove(folder.id);
                            }
                          });
                        },
                      ),
                    ),
                ],
              ),
            ),
            if (!selection.canSynchronize) ...[
              const SizedBox(height: 8),
              Text(
                _pageTypes.isEmpty
                    ? 'Select at least one page type'
                    : 'Select Home, All folders, or at least one folder',
                key: const ValueKey('manual_sync_validation'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const ValueKey('manual_sync_submit'),
              onPressed:
                  selection.canSynchronize
                      ? () => Navigator.pop(context, selection)
                      : null,
              icon: const Icon(Icons.cloud_sync_outlined),
              label: const Text('Sync selected data'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _syncCheckbox({
    required Key key,
    required String title,
    required IconData icon,
    required bool value,
    required ValueChanged<bool> onChanged,
    String? subtitle,
    bool enabled = true,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: JMSurfaceCard(
        key: key,
        padding: EdgeInsets.zero,
        child: CheckboxListTile(
          value: value,
          onChanged: enabled ? (checked) => onChanged(checked ?? false) : null,
          secondary: JMIconBadge(icon: icon, size: 40, iconSize: 20),
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle),
          controlAffinity: ListTileControlAffinity.trailing,
        ),
      ),
    );
  }

  void _togglePageType(String type, bool selected) {
    setState(() {
      if (selected) {
        _pageTypes.add(type);
      } else {
        _pageTypes.remove(type);
      }
    });
  }
}

// ── Settings Widgets ───────────────────────────────────────────────────────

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

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.trailing,
    this.color,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 2),
          child: Row(
            children: [
              Icon(icon, size: 23, color: color ?? colors.onSurfaceVariant),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: color,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle!,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null || onTap != null) ...[
                const SizedBox(width: 12),
                trailing ??
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 21,
                      color: colors.onSurfaceVariant,
                    ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
