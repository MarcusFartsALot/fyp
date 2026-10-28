import '../data/library_preview_data.dart';
import '../data/page_model.dart';
import '../local/local_database.dart';
import '../services/notebook_export_service.dart';

/// Read-only local previews. Never creates documents or starts cloud sync.
class LibraryPreviewRepository {
  LibraryPreviewRepository({required LocalDatabase local}) : _local = local;
  final LocalDatabase _local;

  Future<LibraryPreviewData> load(LibraryPreviewKey key) async {
    final page = await _local.getPageById(key.pageId);
    if (page == null ||
        page.userId != key.userId ||
        page.deletedAt != null ||
        page.pageType != key.type) {
      return const LibraryPreviewData();
    }
    if (page.pageType == PageType.textdoc) {
      return LibraryPreviewData(
        document: await _local.getTextDocument(page.id),
      );
    }
    final notebook = await _local.getNotebook(page.id);
    if (notebook == null) return const LibraryPreviewData();
    final pages = await _local.getNotebookPages(page.id);
    if (pages.isEmpty) return const LibraryPreviewData();
    return LibraryPreviewData(
      image: await NotebookExportService().renderPage(
        notebook,
        pages.first,
        targetWidth: 240,
      ),
    );
  }
}
