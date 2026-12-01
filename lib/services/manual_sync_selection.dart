import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../data/page_model.dart';

/// The locally-persisted scope used when automatic synchronization is off.
///
/// New selections use library item IDs. Older saved type/location filters are
/// still readable so the picker can translate them to the user's library.
class ManualSyncSelection {
  const ManualSyncSelection({
    required this.pageTypes,
    this.allFolders = true,
    this.folderIds = const <String>{},
    this.includeHomePages = true,
  }) : itemKeys = null,
       _parentFolderIds = const {};

  ManualSyncSelection.items(
    Iterable<String> keys, {
    Iterable<String> parentFolderIds = const [],
  }) : itemKeys = Set.unmodifiable(keys),
       _parentFolderIds = Set.unmodifiable(parentFolderIds),
       pageTypes = allPageTypes,
       allFolders = false,
       folderIds = const {},
       includeHomePages = false;

  final Set<String>? itemKeys;
  // A selected document may need its parent folder created on the server.
  // This dependency must never include the document's siblings.
  final Set<String> _parentFolderIds;

  static const allPageTypes = <String>{
    PageType.quicknote,
    PageType.textdoc,
    PageType.notebook,
  };

  factory ManualSyncSelection.defaults() =>
      const ManualSyncSelection(pageTypes: allPageTypes);

  final Set<String> pageTypes;
  final bool allFolders;
  final Set<String> folderIds;
  final bool includeHomePages;

  bool includesFolderId(String folderId) {
    final keys = itemKeys;
    if (keys != null) {
      return keys.contains('folder:$folderId') ||
          _parentFolderIds.contains(folderId);
    }
    return allFolders || folderIds.contains(folderId);
  }

  bool includesPage(NotePage page) {
    final keys = itemKeys;
    if (keys != null) {
      return keys.contains('page:${page.id}') ||
          (page.folderId != null && keys.contains('folder:${page.folderId}'));
    }
    if (!pageTypes.contains(page.pageType)) return false;
    final folderId = page.folderId;
    return folderId == null ? includeHomePages : includesFolderId(folderId);
  }

  bool get hasAnyLocation =>
      itemKeys?.isNotEmpty ??
      (allFolders || includeHomePages || folderIds.isNotEmpty);

  bool get canSynchronize =>
      itemKeys?.isNotEmpty ?? (pageTypes.isNotEmpty && hasAnyLocation);

  Map<String, dynamic> toJson() =>
      itemKeys != null
          ? {
            'item_keys': itemKeys!.toList(),
            'parent_folder_ids': _parentFolderIds.toList(),
          }
          : {
            'page_types': pageTypes.toList(growable: false),
            'all_folders': allFolders,
            'folder_ids': folderIds.toList(growable: false),
            'include_home_pages': includeHomePages,
          };

  factory ManualSyncSelection.fromJson(Map<String, dynamic> json) {
    final keys = json['item_keys'];
    if (keys is List) {
      final parents = json['parent_folder_ids'];
      return ManualSyncSelection.items(
        keys.whereType<String>(),
        parentFolderIds:
            parents is List ? parents.whereType<String>() : const [],
      );
    }
    final rawTypes = json['page_types'];
    final pageTypes =
        rawTypes is List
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
    if (encoded == null) return ManualSyncSelection.items(const []);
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
