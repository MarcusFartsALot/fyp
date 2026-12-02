import '../../widgets/notebook/notebook_tool_sheets.dart';
import '../../widgets/common/jm_sheet_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../providers/backup_provider.dart';
import '../../services/backup_controller.dart';
import '../../services/backup_selection.dart';
import 'backup_selection_sheet.dart';
import '../../theme/app_theme.dart';

Future<void> showCloudBackupStatus(BuildContext context) =>
    showNotebookSheet<void>(
      context,
      const CloudBackupSheet(),
      useRootNavigator: true,
    );

enum BackupScreen { status, settings, manual, automatic }

class CloudBackupSheet extends StatelessWidget {
  const CloudBackupSheet({super.key});

  @override
  Widget build(BuildContext context) => JmSheetNavigator(
    initialBuilder:
        (_) => _BackupPage(screen: BackupScreen.status, sheetContext: context),
  );
}

class _BackupPage extends ConsumerWidget {
  const _BackupPage({required this.screen, required this.sheetContext});

  final BackupScreen screen;
  final BuildContext sheetContext;

  void _go(BuildContext context, BackupScreen next) {
    pushJmSheetPage<void>(
      context,
      (_) => _BackupPage(screen: next, sheetContext: sheetContext),
    );
  }

  Future<void> _connect(BuildContext context, BackupController c) async {
    await c.connect();
    if (context.mounted &&
        ModalRoute.isCurrentOf(context) == true &&
        c.error == null &&
        c.email != null) {
      _go(context, BackupScreen.manual);
    }
  }

  Future<void> _upload(BuildContext context, BackupController c) async {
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
    if (confirmed == true && context.mounted) await c.backup(interactive: true);
  }

  String _formatName(BackupFormat format) => switch (format) {
    BackupFormat.archive => 'Editable backup (ZIP)',
    BackupFormat.pdf => 'Individual PDFs',
    BackupFormat.both => 'ZIP and PDFs',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(backupControllerProvider);
    final title = switch (screen) {
      BackupScreen.status => 'Cloud & Backup Status',
      BackupScreen.settings => 'Cloud & Backup',
      BackupScreen.manual => 'Backup Data',
      BackupScreen.automatic => 'Auto Backup',
    };
    return NotebookSettingsSheet(
      title: title,
      showBackButton: screen != BackupScreen.status,
      onClose: () => Navigator.pop(sheetContext),
      children:
          controller == null
              ? [const Text('Sign in to back up your documents')]
              : [
                ..._contents(context, controller),
                if (controller.busy) ...[
                  const SizedBox(height: 24),
                  LinearProgressIndicator(value: controller.progress),
                  const SizedBox(height: 12),
                  Text(controller.status),
                ],
                if (!controller.busy && controller.status.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Text(
                    controller.status,
                    style: TextStyle(color: AppColors.secondaryTextOf(context)),
                  ),
                ],
                if (controller.error != null) ...[
                  const SizedBox(height: 20),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      controller.error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ],
              ],
    );
  }

  List<Widget> _contents(BuildContext context, BackupController c) {
    final enabled = c.initialized && !c.busy;
    final date = DateTime.tryParse(c.lastBackup ?? '')?.toLocal();
    Widget row(
      String label,
      VoidCallback? action, {
      String? subtitle,
      Widget? trailing,
    }) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      title: Text(label),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: trailing ?? const Icon(Icons.chevron_right),
      onTap: action,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    );
    Widget card(List<Widget> children) => Container(
      decoration: BoxDecoration(
        color: AppColors.sheetGroupOf(context),
        borderRadius: BorderRadius.circular(22),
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
        enabled ? () => showBackupSelection(sheetContext, c) : null,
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
                fontSize: 16,
                fontWeight: FontWeight.w600,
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
              enabled ? () => _connect(context, c) : null,
              trailing: const Icon(Icons.cloud_outlined),
            ),
          ]),
          if (c.email != null) ...[
            const SizedBox(height: 20),
            card([
              row(
                'Choose items & upload',
                () => _go(context, BackupScreen.manual),
              ),
              row(
                'Open Google Drive',
                enabled ? () => c.openDrive() : null,
                trailing: const Icon(Icons.open_in_new),
              ),
            ]),
          ],
          const SizedBox(height: 20),
          card([
            row(
              'Cloud & Backup Settings',
              () => _go(context, BackupScreen.settings),
            ),
          ]),
          if (date != null)
            note('Last backup: ${DateFormat.yMMMd().add_jm().format(date)}'),
        ];
      case BackupScreen.settings:
        return [
          card([
            row(
              'Manual Backup Documents',
              () => _go(context, BackupScreen.manual),
            ),
            const Divider(height: 1, indent: 18, endIndent: 18),
            row(
              'Automatic Backup',
              () => _go(context, BackupScreen.automatic),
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
              enabled && !c.selection.isEmpty
                  ? () => _upload(context, c)
                  : null,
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
