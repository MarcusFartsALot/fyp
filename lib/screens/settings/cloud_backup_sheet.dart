import '../../widgets/common/jm_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../providers/backup_provider.dart';
import '../../services/backup_controller.dart';
import '../../services/backup_selection.dart';
import 'backup_selection_sheet.dart';
import '../../theme/app_theme.dart';

Future<void> showCloudBackupStatus(BuildContext context) =>
    showJMBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const CloudBackupSheet(),
    );

enum BackupScreen { status, settings, manual, automatic }

class CloudBackupSheet extends ConsumerStatefulWidget {
  const CloudBackupSheet({super.key});
  @override
  ConsumerState<CloudBackupSheet> createState() => _CloudBackupSheetState();
}

class _CloudBackupSheetState extends ConsumerState<CloudBackupSheet> {
  BackupScreen screen = BackupScreen.status;
  void _go(BackupScreen next) => setState(() => screen = next);

  Future<void> _connect(BackupController c) async {
    await c.connect();
    if (mounted && c.error == null && c.email != null) _go(BackupScreen.manual);
  }

  Future<void> _upload(BackupController c) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Upload to Google Drive?'),
            content: Text(
              '${c.selection.label}\n\nFormat: ${_formatName(c.format)}\nDestination: ${c.destination?.name ?? 'J&M Notes Backups'}\n${c.email ?? 'Your linked Google account'}',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Upload'),
              ),
            ],
          ),
    );
    if (confirmed == true && mounted) await c.backup(interactive: true);
  }

  String _formatName(BackupFormat format) => switch (format) {
    BackupFormat.archive => 'Editable backup (ZIP)',
    BackupFormat.pdf => 'Individual PDFs',
    BackupFormat.both => 'ZIP and PDFs',
  };

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(backupControllerProvider);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final background = dark ? const Color(0xff1c1d1f) : const Color(0xfff4f5f8);
    final tile = dark ? const Color(0xff2b2c2e) : Colors.white;
    final title = switch (screen) {
      BackupScreen.status => 'Cloud & Backup Status',
      BackupScreen.settings => 'Cloud & Backup',
      BackupScreen.manual => 'Backup Data',
      BackupScreen.automatic => 'Auto Backup',
    };
    return PopScope(
      canPop: screen == BackupScreen.status,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _go(
            screen == BackupScreen.settings
                ? BackupScreen.status
                : BackupScreen.settings,
          );
        }
      },
      child: Container(
        height: MediaQuery.sizeOf(context).height * .9,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: background,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(36)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                child: Row(
                  children: [
                    SizedBox(
                      width: 48,
                      child:
                          screen == BackupScreen.status
                              ? null
                              : IconButton(
                                tooltip: 'Back',
                                icon: const Icon(Icons.chevron_left, size: 30),
                                onPressed:
                                    () => _go(
                                      screen == BackupScreen.settings
                                          ? BackupScreen.status
                                          : BackupScreen.settings,
                                    ),
                              ),
                    ),
                    Expanded(
                      child: Text(
                        title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton.filled(
                      tooltip: screen == BackupScreen.status ? 'Close' : 'Done',
                      style: IconButton.styleFrom(
                        backgroundColor:
                            screen == BackupScreen.status
                                ? tile
                                : const Color(0xff00a7ef),
                        foregroundColor:
                            screen == BackupScreen.status ? null : Colors.white,
                      ),
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(
                        screen == BackupScreen.status
                            ? Icons.close
                            : Icons.check,
                        size: 30,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: ListView(
                    key: ValueKey(screen),
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                    children:
                        controller == null
                            ? [const Text('Sign in to back up your documents')]
                            : [
                              ..._contents(controller, tile),
                              if (controller.busy) ...[
                                const SizedBox(height: 24),
                                LinearProgressIndicator(
                                  value: controller.progress,
                                ),
                                const SizedBox(height: 12),
                                Text(controller.status),
                              ],
                              if (!controller.busy &&
                                  controller.status.isNotEmpty) ...[
                                const SizedBox(height: 20),
                                Text(
                                  controller.status,
                                  style: TextStyle(
                                    color: AppColors.secondaryTextOf(context),
                                  ),
                                ),
                              ],
                              if (controller.error != null) ...[
                                const SizedBox(height: 20),
                                Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    controller.error!,
                                    style: TextStyle(
                                      color:
                                          Theme.of(context).colorScheme.error,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _contents(BackupController c, Color tile) {
    final enabled = c.initialized && !c.busy;
    final date = DateTime.tryParse(c.lastBackup ?? '')?.toLocal();
    Widget row(
      String label,
      VoidCallback? action, {
      String? subtitle,
      Widget? trailing,
    }) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 5),
      title: Text(label),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: trailing ?? const Icon(Icons.chevron_right),
      onTap: action,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    );
    Widget card(List<Widget> children) => Container(
      decoration: BoxDecoration(
        color: tile,
        borderRadius: BorderRadius.circular(26),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
    Widget note(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      child: Text(
        text,
        style: TextStyle(
          color: AppColors.secondaryTextOf(context),
          fontSize: 14,
        ),
      ),
    );
    Widget choices() => card([
      row(
        'Folders & documents',
        enabled ? () => showBackupSelection(context, c) : null,
        subtitle: c.selection.label,
      ),
      const Divider(height: 1, indent: 18, endIndent: 18),
      row(
        'Google Drive destination',
        enabled ? c.chooseDestination : null,
        subtitle: c.destination?.name ?? 'J&M Notes Backups (default)',
        trailing: const Icon(Icons.folder_open),
      ),
      const Divider(height: 1, indent: 18, endIndent: 18),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        child: DropdownButtonFormField<BackupFormat>(
          key: ValueKey(c.format),
          initialValue: c.format,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Upload format'),
          items: [
            for (final format in BackupFormat.values)
              DropdownMenuItem(value: format, child: Text(_formatName(format))),
          ],
          onChanged:
              enabled
                  ? (value) {
                    if (value != null) c.configure(fileFormat: value);
                  }
                  : null,
        ),
      ),
    ]);
    switch (screen) {
      case BackupScreen.status:
        return [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Text(
              'Google Drive',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.bold,
                color: AppColors.secondaryTextOf(context),
              ),
            ),
          ),
          card([
            const ListTile(
              leading: Icon(Icons.cloud_upload_outlined),
              title: Text(
                'Keep a copy of your documents',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            note(
              'Back up your library to the Google Drive account linked to J&M Notes',
            ),
            if (c.email != null) note(c.email!),
            row(
              c.email == null
                  ? 'Connect Google Drive'
                  : 'Reconnect Google Drive',
              enabled ? () => _connect(c) : null,
              trailing: const Icon(Icons.cloud_outlined),
            ),
          ]),
          if (c.email != null) ...[
            const SizedBox(height: 20),
            card([
              row('Choose items & upload', () => _go(BackupScreen.manual)),
              row(
                'Open Google Drive',
                enabled ? () => c.openDrive() : null,
                trailing: const Icon(Icons.open_in_new),
              ),
            ]),
          ],
          const SizedBox(height: 20),
          card([
            row('Cloud & Backup Settings', () => _go(BackupScreen.settings)),
          ]),
          if (date != null)
            note('Last backup: ${DateFormat.yMMMd().add_jm().format(date)}'),
        ];
      case BackupScreen.settings:
        return [
          card([
            row('Manual Backup Documents', () => _go(BackupScreen.manual)),
            const Divider(height: 1, indent: 18, endIndent: 18),
            row(
              'Automatic Backup',
              () => _go(BackupScreen.automatic),
              subtitle: c.automatic ? 'Enabled' : 'Disabled',
            ),
          ]),
          note(
            'Create a copy of your folders, documents, and attachments in Google Drive',
          ),
        ];
      case BackupScreen.manual:
        return [
          choices(),
          const SizedBox(height: 20),
          card([
            row(
              'Backup Now',
              enabled && !c.selection.isEmpty ? () => _upload(c) : null,
              trailing: const Icon(Icons.cloud_upload_outlined),
            ),
          ]),
          note(
            'Choose folders or individual documents, then choose a destination in Google Drive '
            'ZIP preserves editable document data and attachments; PDFs can be opened directly in Drive; audio and video are kept in the ZIP',
          ),
          note(
            'The backup may take some time depending on the size of your library '
            'Keep the app open until the upload finishes',
          ),
          if (c.email != null)
            card([
              row(
                'Open Google Drive',
                enabled ? () => c.openDrive() : null,
                trailing: const Icon(Icons.open_in_new),
              ),
              if (c.lastFileId != null)
                row(
                  'View last uploaded file',
                  enabled ? () => c.openDrive(uploadedFile: true) : null,
                ),
            ]),
          if (date != null)
            note('Last backup: ${DateFormat.yMMMd().add_jm().format(date)}'),
        ];
      case BackupScreen.automatic:
        return [
          choices(),
          const SizedBox(height: 20),
          card([
            SwitchListTile.adaptive(
              title: const Text('Auto Backup'),
              value: c.automatic,
              onChanged: enabled ? c.setAutomatic : null,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 18,
                vertical: 8,
              ),
            ),
          ]),
          note(
            'Your documents will automatically be backed up to Google Drive while you work in J&M Notes '
            'Changes are checked every two minutes while the app is open and online',
          ),
          if (c.email != null) note('Google Drive account: ${c.email}'),
          note(
            'Backups use the selected items, format, and Google Drive destination',
          ),
        ];
    }
  }
}
