import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/library_preview_data.dart';
import '../local/local_database.dart';
import '../repositories/library_preview_repository.dart';

final libraryPreviewRepositoryProvider = Provider<LibraryPreviewRepository>(
  (_) => LibraryPreviewRepository(local: LocalDatabase.instance),
);

/// Account and revision isolate cache entries; disposal refreshes local content.
final libraryPreviewProvider = FutureProvider.autoDispose
    .family<LibraryPreviewData, LibraryPreviewKey>(
      (ref, key) => ref.watch(libraryPreviewRepositoryProvider).load(key),
    );
