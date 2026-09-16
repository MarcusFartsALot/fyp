import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/data/quicknote_model.dart';
import 'package:jm_notes/data/sync_status.dart';
import 'package:jm_notes/data/text_document_model.dart';

void main() {
  final createdAt = DateTime.utc(2026, 8, 7, 1);
  final updatedAt = DateTime.utc(2026, 8, 7, 2);

  test(
    'page Supabase payload contains only columns in the new pages table',
    () {
      final page = NotePage(
        id: 'page-1',
        folderId: 'folder-1',
        userId: 'user-1',
        pageType: PageType.textdoc,
        pageTitle: 'Document',
        color: '#ffffff',
        createdAt: createdAt,
        updatedAt: updatedAt,
        isFavourite: true,
        syncStatus: SyncStatus.pendingCreate,
      );

      expect(page.toSupabaseInsertMap().keys, {
        'id',
        'folder_id',
        'user_id',
        'page_type',
        'page_title',
        'language',
        'color',
        'deleted_at',
        'created_at',
        'updated_at',
        'is_favourite',
      });
    },
  );

  test('text document defaults and payload match text_documents', () {
    final document = TextDocument.empty('page-1', createdAt);

    expect(document.contentDelta, [
      {'insert': '\n'},
    ]);
    expect(document.plainText, isEmpty);
    expect(document.revision, 1);
    expect(document.toSupabaseUpsertMap().keys, {
      'page_id',
      'content_delta',
      'plain_text',
      'revision',
      'created_at',
      'updated_at',
    });
  });

  test('text document survives a local SQLite map round trip', () {
    final document = TextDocument(
      pageId: 'page-1',
      contentDelta: const [
        {'insert': 'Hello\n'},
      ],
      plainText: 'Hello\n',
      revision: 4,
      createdAt: createdAt,
      updatedAt: updatedAt,
      syncStatus: SyncStatus.pendingUpdate,
    );

    final restored = TextDocument.fromLocalMap(document.toLocalMap());
    expect(restored.pageId, document.pageId);
    expect(restored.contentDelta, document.contentDelta);
    expect(restored.plainText, document.plainText);
    expect(restored.revision, document.revision);
    expect(restored.syncStatus, SyncStatus.pendingUpdate);
  });

  test('quicknote survives a local SQLite map round trip', () {
    final quickNote = QuickNote(
      pageId: 'page-2',
      contentText: 'Remember this',
      backgroundColor: '#ffee88',
      isPinned: true,
      revision: 3,
      createdAt: createdAt,
      updatedAt: updatedAt,
      syncStatus: SyncStatus.pendingUpdate,
    );

    final restored = QuickNote.fromLocalMap(quickNote.toLocalMap());
    expect(restored.pageId, quickNote.pageId);
    expect(restored.contentText, quickNote.contentText);
    expect(restored.backgroundColor, quickNote.backgroundColor);
    expect(restored.isPinned, isTrue);
    expect(restored.revision, quickNote.revision);
    expect(restored.syncStatus, SyncStatus.pendingUpdate);
  });
}
