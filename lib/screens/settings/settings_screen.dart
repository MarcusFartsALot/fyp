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
import '../../widgets/common/jm_app_bar.dart';
import '../../widgets/common/jm_logo.dart';
import '../../widgets/common/jm_surface_card.dart';
import 'google_linkage_card.dart';
import 'cloud_backup_sheet.dart';
import '../../services/auth_errors.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(profileProvider);
    final themeMode = ref.watch(appThemeModeProvider);
    final uiTextScale = ref.watch(uiTextScaleProvider);
    final syncEnabled = ref.watch(syncEnabledProvider);
    final syncInProgress = ref.watch(manualSyncInProgressProvider);
    final profile = profileAsync.asData?.value;
    final userId = profile?.id ?? SyncPreferenceService.instance.activeUserId;
    final folders =
        !syncEnabled && userId != null
            ? ref.watch(foldersProvider).asData?.value ?? const <Folder>[]
            : const <Folder>[];

    return Scaffold(
      appBar: const JMAppBar(title: 'Settings'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
        children: [
          if (profileAsync.isLoading)
            const LinearProgressIndicator(minHeight: 2),
          // Profile card
          if (profile != null) ...[
            JMSurfaceCard(
              margin: const EdgeInsets.symmetric(vertical: 8),
              padding: const EdgeInsets.all(18),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 30,
                    backgroundColor: AppColors.primary.withValues(alpha: 0.15),
                    child: Text(
                      profile.fullName.isNotEmpty
                          ? profile.fullName[0].toUpperCase()
                          : '?',
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          profile.fullName,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          profile.email,
                          style: Theme.of(
                            context,
                          ).textTheme.bodySmall?.copyWith(
                            color: AppColors.secondaryTextOf(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],

          const _SectionHeader(title: 'Account & security'),
          const GoogleLinkageCard(),

          // Appearance section
          const _SectionHeader(title: 'Appearance'),
          _SettingsTile(
            icon: Icons.palette_outlined,
            title: 'Theme',
            subtitle: themeMode.label,
            onTap: () => _showThemePicker(context, ref, themeMode),
          ),
          _SettingsTile(
            icon: Icons.text_fields_outlined,
            title: 'Text size',
            subtitle: uiTextScale.label,
            onTap: () => _showUiTextScalePicker(context, ref, uiTextScale),
          ),

          // Data synchronization section
          if (userId != null) ...[
            const SizedBox(height: 8),
            _SettingsTile(
              icon: Icons.cloud_outlined,
              title: 'Data synchronization',
              subtitle: 'Cloud & Backup Status',
              onTap: () => showCloudBackupStatus(context),
            ),
            const _SectionHeader(title: 'App synchronization'),
            _SettingsSwitchTile(
              icon:
                  syncEnabled
                      ? Icons.cloud_done_outlined
                      : Icons.cloud_off_outlined,
              title: 'Sync',
              subtitle:
                  syncEnabled
                      ? 'Automatic cloud synchronization is on'
                      : 'Automatic sync is off; local notes still work',
              value: syncEnabled,
              onChanged:
                  syncInProgress
                      ? null
                      : (value) => _setSyncEnabled(context, ref, userId, value),
            ),
            _SettingsTile(
              icon: Icons.cloud_sync_outlined,
              title: syncInProgress ? 'Synchronizing…' : 'Sync now',
              subtitle:
                  syncEnabled
                      ? 'Run an immediate synchronization check'
                      : 'Choose page types and folders to synchronize',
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

          // About section
          const SizedBox(height: 8),
          const _SectionHeader(title: 'About'),
          _SettingsTile(
            icon: Icons.info_outline,
            title: 'Version',
            subtitle: '1.0.0',
            onTap: () {},
          ),
          _SettingsTile(
            icon: Icons.description_outlined,
            title: 'Licenses',
            onTap: () => showLicensePage(context: context),
          ),

          // Sign out
          const SizedBox(height: 16),
          JMSurfaceCard(
            color: AppColors.error.withValues(
              alpha: AppColors.isDark(context) ? 0.14 : 0.06,
            ),
            borderColor: AppColors.error.withValues(alpha: 0.22),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
            child: const Row(
              children: [
                JMIconBadge(
                  icon: Icons.logout,
                  color: AppColors.error,
                  size: 44,
                  iconSize: 21,
                ),
                SizedBox(width: 14),
                Expanded(
                  child: Text(
                    'Sign Out',
                    style: TextStyle(
                      color: AppColors.error,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Icon(Icons.chevron_right, color: AppColors.error),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Logo watermark
          const Center(child: JMLogoWidget(compact: true)),
          const SizedBox(height: 8),
          Center(
            child: Text(
              'J&M Notes — AI-Powered Smart Notes',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }

  void _showThemePicker(
    BuildContext context,
    WidgetRef ref,
    AppThemeMode current,
  ) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadii.sheet),
        ),
      ),
      builder:
          (_) => SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Theme',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                RadioGroup<AppThemeMode>(
                  groupValue: current,
                  onChanged: (value) async {
                    if (value == null || value == current) return;
                    await SyncPreferenceService.instance.setThemeModeByUser(
                      value,
                    );
                    ref.read(appThemeModeProvider.notifier).state = value;
                    unawaited(_pushPendingProfilePreferences(ref));
                    if (context.mounted) Navigator.pop(context);
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: AppThemeMode.values
                        .map(
                          (mode) => RadioListTile<AppThemeMode>(
                            title: Text(mode.label),
                            subtitle:
                                mode == AppThemeMode.system
                                    ? const Text(
                                      'Follows your device’s appearance',
                                    )
                                    : null,
                            value: mode,
                          ),
                        )
                        .toList(growable: false),
                  ),
                ),
              ],
            ),
          ),
    );
  }

  void _showUiTextScalePicker(
    BuildContext context,
    WidgetRef ref,
    UiTextScale current,
  ) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadii.sheet),
        ),
      ),
      builder:
          (_) => SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Text size',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                RadioGroup<UiTextScale>(
                  groupValue: current,
                  onChanged: (value) async {
                    if (value == null || value == current) return;
                    await SyncPreferenceService.instance.setUiTextScaleByUser(
                      value,
                    );
                    ref.read(uiTextScaleProvider.notifier).state = value;
                    unawaited(_pushPendingProfilePreferences(ref));
                    if (context.mounted) Navigator.pop(context);
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                          UiTextScale.medium,
                          UiTextScale.small,
                          UiTextScale.large,
                        ]
                        .map(
                          (scale) => RadioListTile<UiTextScale>(
                            title: Text(scale.label),
                            subtitle:
                                scale == UiTextScale.medium
                                    ? const Text(
                                      'Follows your device’s font size',
                                    )
                                    : Text(
                                      scale == UiTextScale.small
                                          ? 'Slightly smaller than your device setting'
                                          : 'Slightly larger than your device setting',
                                    ),
                            value: scale,
                          ),
                        )
                        .toList(growable: false),
                  ),
                ),
              ],
            ),
          ),
    );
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
        'Automatic sync is off. Notes will continue saving locally; use '
        'Sync now to choose page types and folders.',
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
      _showMessage(context, 'Synchronization is already in progress.');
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
              ? 'Automatic sync is on and synchronization completed.'
              : 'Synchronization completed successfully.',
        ManualSyncResult.offline =>
          enabledFromToggle
              ? 'Automatic sync is on. Changes will sync when you are online.'
              : 'No internet connection. Your changes remain pending.',
        ManualSyncResult.alreadyRunning =>
          'Synchronization is already in progress.',
        ManualSyncResult.failed =>
          'Some items could not be synchronized. Please try again.',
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
              'Page type and location choices are combined. Only data that '
              'matches both selections will be synchronized.',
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
                    ? 'Select at least one page type.'
                    : 'Select Home, All folders, or at least one folder.',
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
  final String title;
  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) => JMSectionLabel(title: title);
}

class _SettingsTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;

  const _SettingsTile({
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: JMSurfaceCard(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            JMIconBadge(icon: icon, size: 44, iconSize: 21),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      subtitle!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.secondaryTextOf(context),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            trailing ??
                Icon(
                  Icons.chevron_right,
                  color: AppColors.disabledTextOf(context),
                ),
          ],
        ),
      ),
    );
  }
}

class _SettingsSwitchTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const _SettingsSwitchTile({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.value,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: JMSurfaceCard(
        onTap: onChanged == null ? null : () => onChanged!(!value),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            JMIconBadge(icon: icon, size: 44, iconSize: 21),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      subtitle!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.secondaryTextOf(context),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

extension StringCapitalize on String {
  String capitalize() =>
      isEmpty ? this : '${this[0].toUpperCase()}${substring(1)}';
}
