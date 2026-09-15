import 'folder_model.dart';
import 'page_model.dart';

enum LibraryFilter { all, documents, folders }

enum LibrarySort { created, modified, name, type }

class LibraryItem {
  const LibraryItem.folder(Folder value) : folder = value, page = null;
  const LibraryItem.page(NotePage value) : page = value, folder = null;
  final Folder? folder;
  final NotePage? page;
  String get id => folder?.id ?? page!.id;
  String get key => '${folder == null ? 'page' : 'folder'}:$id';
  String get userId => folder?.userId ?? page!.userId;
  String get name => folder?.folderName ?? page!.displayTitle;
  String get type => folder != null ? 'folder' : page!.pageType;
  DateTime get createdAt => folder?.createdAt ?? page!.createdAt;
  DateTime get updatedAt => folder?.updatedAt ?? page!.updatedAt;
  bool get favourite => folder?.isBookmarked ?? page!.isBookmarked;
}

List<LibraryItem> visibleLibraryItems({
  required String userId,
  required List<LibraryItem> items,
  LibraryFilter filter = LibraryFilter.all,
  LibrarySort sort = LibrarySort.modified,
  bool descending = true,
  bool favouritesOnly = false,
  String query = '',
}) {
  final needle = query.trim().toLowerCase();
  final result =
      items
          .where(
            (item) =>
                item.userId == userId &&
                (!favouritesOnly || item.favourite) &&
                (filter != LibraryFilter.folders || item.folder != null) &&
                (filter != LibraryFilter.documents || item.page != null) &&
                (needle.isEmpty || item.name.toLowerCase().contains(needle)),
          )
          .toList();
  result.sort((a, b) {
    final order = switch (sort) {
      LibrarySort.created => a.createdAt.compareTo(b.createdAt),
      LibrarySort.modified => a.updatedAt.compareTo(b.updatedAt),
      LibrarySort.name => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      LibrarySort.type => a.type.compareTo(b.type),
    };
    return order == 0 ? a.key.compareTo(b.key) : (descending ? -order : order);
  });
  return result;
}
