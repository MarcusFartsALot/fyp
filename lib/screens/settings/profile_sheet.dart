import '../../widgets/common/jm_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../providers/providers.dart';
import 'cloud_backup_sheet.dart';
import 'notebook_templates_sheet.dart';
import 'trash_sheet.dart';

Future<void> showLibraryProfile(BuildContext context, String userId) =>
    showJMBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => LibraryProfileSheet(userId: userId),
    );

class LibraryProfileSheet extends ConsumerWidget {
  const LibraryProfileSheet({super.key, required this.userId});
  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider).valueOrNull;
    final avatar = ref.watch(libraryAvatarProvider).valueOrNull;
    final colors = Theme.of(context).colorScheme;
    Widget group(List<Widget> children) => Container(
      margin: const EdgeInsets.only(bottom: 18),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(26),
      ),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              const Padding(
                padding: EdgeInsets.only(left: 58, right: 18),
                child: Divider(height: 1),
              ),
            children[i],
          ],
        ],
      ),
    );
    Widget row(
      IconData icon,
      String title,
      VoidCallback? action, {
      String? subtitle,
    }) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 5),
      leading: Icon(icon),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      onTap: action,
      enabled: action != null,
    );
    void settings() {
      Navigator.pop(context);
      context.go('/settings');
    }

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .85,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
          child: Column(
            children: [
              group([
                ListTile(
                  contentPadding: const EdgeInsets.all(18),
                  leading: CircleAvatar(
                    backgroundImage:
                        avatar == null ? null : NetworkImage(avatar),
                    onBackgroundImageError: avatar == null ? null : (_, __) {},
                    child:
                        avatar == null
                            ? Text(
                              (profile?.fullName.trim().isNotEmpty ?? false)
                                  ? profile!.fullName
                                      .trim()
                                      .characters
                                      .first
                                      .toUpperCase()
                                  : '?',
                            )
                            : null,
                  ),
                  title: Text(
                    profile?.fullName ?? 'Your account',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text(
                    'View Account',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap:
                      () => showJMBottomSheet<void>(
                        context: context,
                        showDragHandle: true,
                        builder:
                            (_) => SafeArea(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'View Account',
                                      style:
                                          Theme.of(
                                            context,
                                          ).textTheme.titleLarge,
                                    ),
                                    const SizedBox(height: 20),
                                    Text(profile?.fullName ?? 'Your account'),
                                    const SizedBox(height: 8),
                                    Text(
                                      profile?.email ?? '',
                                      textAlign: TextAlign.center,
                                    ),
                                    const SizedBox(height: 16),
                                    FilledButton(
                                      onPressed: () {
                                        Navigator.pop(context);
                                        settings();
                                      },
                                      child: const Text('Account settings'),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                      ),
                ),
              ]),
              group([
                row(Icons.tune_rounded, 'Settings', settings),
                row(
                  Icons.description_outlined,
                  'Manage Notebook Templates',
                  () => showNotebookTemplates(context, userId),
                ),
                row(
                  Icons.cloud_outlined,
                  'Cloud & Backup',
                  () => showCloudBackupStatus(context),
                ),
                row(
                  Icons.delete_outline,
                  'Trash Bin',
                  () => showTrashBin(context, userId),
                ),
              ]),
              group([
                row(
                  Icons.menu_book_outlined,
                  'User Guide',
                  () => showJMBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    showDragHandle: true,
                    builder: (_) => const _UserGuide(),
                  ),
                ),
                row(Icons.info_outline, 'About', null, subtitle: 'Coming soon'),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

class _UserGuide extends StatelessWidget {
  const _UserGuide();
  @override
  Widget build(BuildContext context) => SafeArea(
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .8,
      ),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(24),
        children: [
          Text('User Guide', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 20),
          for (final section in const [
            (
              'Create a document',
              'Tap New; QuickNote starts immediately on narrow-ruled paper; Notebook lets you choose paper or a saved template; Text Doc opens a rich text document',
            ),
            (
              'Organise your library',
              'Use folders to group documents; Tap a star to add a document or folder to Favourites; use the view menu to switch between Grid and List or change the sort order',
            ),
            (
              'Write and annotate',
              'Open a notebook or QuickNote to write, draw shapes, insert images, or annotate a PDF; Pinch with two fingers to zoom the page stack',
            ),
            (
              'Save a paper template',
              'Open Manage Notebook Templates from your profile; Save a name, paper size, orientation, and ruling; choose the saved preset when creating a notebook',
            ),
            (
              'Restore a deleted item',
              'Deleted documents and folders go to Trash Bin; choose Restore to bring an item back; Delete permanently requires an internet connection and cannot be undone',
            ),
            (
              'Back up your work',
              'Open Cloud & Backup to connect Google Drive and create a manual backup or enable automatic backups; Pending app changes sync when a connection is available and synchronization is enabled',
            ),
          ]) ...[
            Text(section.$1, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(section.$2),
            const SizedBox(height: 22),
          ],
        ],
      ),
    ),
  );
}
