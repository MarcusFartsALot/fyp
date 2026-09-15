import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/backup_controller.dart';
import '../services/google_drive_backup.dart';
import '../services/library_backup_archive.dart';
import '../services/connectivity_service.dart';
import 'providers.dart';

final backupControllerProvider = ChangeNotifierProvider<BackupController?>((
  ref,
) {
  final userId = ref.watch(currentUserProvider.select((user) => user?.id));
  if (userId == null) return null;
  final client = Supabase.instance.client;
  final controller = BackupController(
    userId: userId,
    drive: GoogleDriveBackup(client),
    builder: LibraryBackupBuilder(
      download: (path) async {
        if (client.auth.currentUser?.id != userId ||
            !path.startsWith('$userId/')) {
          throw const BackupException('The account changed. Please retry.');
        }
        return client.storage.from('notebook-files').download(path);
      },
    ),
    isCurrentUser: () => client.auth.currentUser?.id == userId,
    isOnline: ConnectivityService.instance.checkNow,
  );
  unawaited(controller.initialize());
  return controller;
});
