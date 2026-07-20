// lib/screens/folders/folder_detail_loader.dart
//
// Resolves which Folder to show for a /folders/:folderId route. Normally
// the Folder object is passed straight through via GoRouter's `extra` (no
// need to refetch something already in memory); this is a fallback for
// cases like a deep link or hot restart where `extra` isn't available.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/folder_model.dart';
import '../../providers/providers.dart';
import 'folder_screen.dart';

class FolderDetailLoader extends ConsumerWidget {
  final String folderId;
  final Folder? initialFolder;

  const FolderDetailLoader({
    super.key,
    required this.folderId,
    this.initialFolder,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (initialFolder != null) {
      return FolderScreen(folder: initialFolder!);
    }

    final foldersAsync = ref.watch(foldersProvider);

    return foldersAsync.when(
      data: (folders) {
        Folder? match;
        for (final f in folders) {
          if (f.id == folderId) {
            match = f;
            break;
          }
        }
        if (match == null) {
          return const Scaffold(
            body: Center(child: Text('Folder not found')),
          );
        }
        return FolderScreen(folder: match);
      },
      loading: () => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => Scaffold(
        body: Center(child: Text('Could not load folder: $e')),
      ),
    );
  }
}