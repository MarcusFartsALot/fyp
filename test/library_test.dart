import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/library_item.dart';
import 'package:jm_notes/data/folder_model.dart';
import 'package:jm_notes/data/page_model.dart';

void main() {
  final now = DateTime.utc(2026, 9, 15);
  final folder = Folder(
    id: 'folder',
    userId: 'owner',
    folderName: 'Research',
    createdAt: now.subtract(const Duration(days: 3)),
    updatedAt: now,
    isBookmarked: true,
  );
  final inside = NotePage(
    id: 'inside',
    folderId: 'folder',
    userId: 'owner',
    pageType: PageType.textdoc,
    pageTitle: 'Alpha',
    createdAt: now,
    updatedAt: now.subtract(const Duration(days: 1)),
    isBookmarked: true,
  );
  final root = NotePage(
    id: 'root',
    userId: 'owner',
    pageType: PageType.notebook,
    pageTitle: 'Beta',
    createdAt: now.subtract(const Duration(days: 2)),
    updatedAt: now,
  );
  final foreign = NotePage(
    id: 'foreign',
    userId: 'other',
    pageType: PageType.textdoc,
    createdAt: now,
    updatedAt: now,
    isBookmarked: true,
  );
  final items = [
    LibraryItem.folder(folder),
    LibraryItem.page(inside),
    LibraryItem.page(root),
    LibraryItem.page(foreign),
  ];

  test('favourites include folder documents and exclude other accounts', () {
    final visible = visibleLibraryItems(
      userId: 'owner',
      items: items,
      favouritesOnly: true,
    );
    expect(visible.map((item) => item.id), ['folder', 'inside']);
  });
  test('type and search filters combine with favourites', () {
    expect(
      visibleLibraryItems(
        userId: 'owner',
        items: items,
        filter: LibraryFilter.folders,
      ).single.id,
      'folder',
    );
    expect(
      visibleLibraryItems(
        userId: 'owner',
        items: items,
        filter: LibraryFilter.documents,
        favouritesOnly: true,
        query: '  ALP ',
      ).single.id,
      'inside',
    );
    expect(
      visibleLibraryItems(userId: 'owner', items: items, query: 'missing'),
      isEmpty,
    );
  });
  test('created and modified ordering use distinct timestamps', () {
    expect(
      visibleLibraryItems(
        userId: 'owner',
        items: items,
        sort: LibrarySort.created,
      ).map((item) => item.id),
      ['inside', 'root', 'folder'],
    );
    expect(
      visibleLibraryItems(
        userId: 'owner',
        items: items,
        sort: LibrarySort.modified,
      ).map((item) => item.id),
      ['folder', 'root', 'inside'],
    );
    expect(
      visibleLibraryItems(
        userId: 'owner',
        items: items,
        sort: LibrarySort.name,
        descending: false,
      ).map((item) => item.id),
      ['inside', 'root', 'folder'],
    );
  });
  test('folder stars survive local and remote serialization', () {
    expect(Folder.fromLocalMap(folder.toLocalMap()).isBookmarked, isTrue);
    expect(
      Folder.fromSupabaseMap(folder.toSupabaseInsertMap()).isBookmarked,
      isTrue,
    );
    final unstarred = folder.copyWith(isBookmarked: false);
    expect(unstarred.toLocalMap()['is_bookmarked'], 0);
    expect(unstarred.toSupabaseUpdateMap()['is_bookmarked'], false);
    expect(
      Folder.fromSupabaseMap(
        {...folder.toSupabaseInsertMap()}..remove('is_bookmarked'),
      ).isBookmarked,
      false,
    );
  });
}
