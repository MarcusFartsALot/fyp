import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../data/page_model.dart';

/// The locally-persisted scope used when automatic synchronization is off.
///
/// Page-type and location filters are combined: a page must match one of the
/// selected types *and* one of the selected locations. Folder rows themselves
/// are synchronized only when their id is in the selected location scope.
class ManualSyncSelection {
  const ManualSyncSelection({
    required this.pageTypes,
    this.allFolders = true,
    this.folderIds = const <String>{},
    this.includeHomePages = true,
  });

  static const allPageTypes = <String>{
    PageType.quicknote,
    PageType.textdoc,
    PageType.notebook,
  };

  factory ManualSyncSelection.defaults() => const ManualSyncSelection(
        pageTypes: allPageTypes,
      );

  final Set<String> pageTypes;
  final bool allFolders;
  final Set<String> folderIds;
  final bool includeHomePages;

  bool includesFolderId(String folderId) =>
      allFolders || folderIds.contains(folderId);

  bool includesPage(NotePage page) {
    if (!pageTypes.contains(page.pageType)) return false;
    final folderId = page.folderId;
    return folderId == null
        ? includeHomePages
        : includesFolderId(folderId);
  }

  bool get hasAnyLocation =>
      allFolders || includeHomePages || folderIds.isNotEmpty;

  bool get canSynchronize => pageTypes.isNotEmpty && hasAnyLocation;

  Map<String, dynamic> toJson() => {
        'page_types': pageTypes.toList(growable: false),
        'all_folders': allFolders,
        'folder_ids': folderIds.toList(growable: false),
        'include_home_pages': includeHomePages,
      };

  factory ManualSyncSelection.fromJson(Map<String, dynamic> json) {
    final rawTypes = json['page_types'];
    final pageTypes = rawTypes is List
        ? rawTypes.whereType<String>().where(allPageTypes.contains).toSet()
        : Set<String>.from(allPageTypes);
    final rawFolderIds = json['folder_ids'];
    return ManualSyncSelection(
      pageTypes: pageTypes,
      allFolders: json['all_folders'] as bool? ?? true,
      folderIds:
          rawFolderIds is List ? rawFolderIds.whereType<String>().toSet() : {},
      includeHomePages: json['include_home_pages'] as bool? ?? true,
    );
  }
}

class ManualSyncSelectionService {
  ManualSyncSelectionService._();

  static final instance = ManualSyncSelectionService._();

  SharedPreferences? _preferences;

  Future<ManualSyncSelection> load(String userId) async {
    _preferences ??= await SharedPreferences.getInstance();
    final encoded = _preferences!.getString(_key(userId));
    if (encoded == null) return ManualSyncSelection.defaults();
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is Map<String, dynamic>) {
        return ManualSyncSelection.fromJson(decoded);
      }
      if (decoded is Map) {
        return ManualSyncSelection.fromJson(
          decoded.map((key, value) => MapEntry(key.toString(), value)),
        );
      }
    } catch (_) {
      // A malformed local value should not prevent manual synchronization.
    }
    return ManualSyncSelection.defaults();
  }

  Future<void> save(String userId, ManualSyncSelection selection) async {
    _preferences ??= await SharedPreferences.getInstance();
    await _preferences!.setString(_key(userId), jsonEncode(selection.toJson()));
  }

  String _key(String userId) => 'manual_sync_selection_$userId';
}
