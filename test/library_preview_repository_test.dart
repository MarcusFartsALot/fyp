import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/data/text_document_model.dart';
import 'package:jm_notes/local/local_database.dart';
import 'package:jm_notes/repositories/library_preview_repository.dart';

class _PreviewLocal extends Fake implements LocalDatabase {
  NotePage? page;
  int reads = 0;
  @override
  Future<NotePage?> getPageById(String id) async => page;
  @override
  Future<TextDocument?> getTextDocument(String id) async {
    reads++;
    return TextDocument.empty(id, DateTime.utc(2026));
  }
}

void main() {
  test(
    'preview rejects foreign, deleted and stale-type pages before reading content',
    () async {
      final local = _PreviewLocal();
      final repository = LibraryPreviewRepository(local: local);
      final now = DateTime.utc(2026);
      final key = (
        userId: 'owner',
        pageId: 'doc',
        type: PageType.textdoc,
        updatedAt: now,
      );
      final page = NotePage(
        id: 'doc',
        userId: 'owner',
        pageType: PageType.textdoc,
        createdAt: now,
        updatedAt: now,
      );
      expect((await repository.load(key)).document, isNull);
      local.page = NotePage(
        id: 'doc',
        userId: 'foreign',
        pageType: PageType.textdoc,
        createdAt: now,
        updatedAt: now,
      );
      expect((await repository.load(key)).document, isNull);
      local.page = page.copyWith(deletedAt: now);
      expect((await repository.load(key)).document, isNull);
      local.page = NotePage(
        id: 'doc',
        userId: 'owner',
        pageType: PageType.notebook,
        createdAt: now,
        updatedAt: now,
      );
      expect((await repository.load(key)).document, isNull);
      expect(local.reads, 0);
      local.page = page;
      expect((await repository.load(key)).document!.pageId, 'doc');
      expect(local.reads, 1);
    },
  );
}
