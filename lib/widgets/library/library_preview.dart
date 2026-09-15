import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/library_item.dart';
import '../../data/page_model.dart';
import '../../data/text_document_model.dart';
import '../../data/table_embed_model.dart';
import '../../local/local_database.dart';
import '../../services/notebook_export_service.dart';

typedef LibraryPreviewKey =
    ({String userId, String pageId, String type, DateTime updatedAt});

class LibraryPreviewData {
  const LibraryPreviewData({this.image, this.document});
  final Uint8List? image;
  final TextDocument? document;
}

/// Local-only previews. Opening the library never downloads or uploads a page.
/// The owner and revision are part of the key; auto-dispose refreshes on returning
/// from an editor and keeps thumbnails from leaking between signed-in accounts.
final libraryPreviewProvider = FutureProvider.autoDispose
    .family<LibraryPreviewData, LibraryPreviewKey>((ref, key) async {
      final local = LocalDatabase.instance;
      final page = await local.getPageById(key.pageId);
      if (page == null || page.userId != key.userId || page.deletedAt != null) {
        return const LibraryPreviewData();
      }
      if (key.type == PageType.textdoc) {
        return LibraryPreviewData(
          document: await local.getTextDocument(key.pageId),
        );
      }
      final notebook = await local.getNotebook(key.pageId);
      if (notebook == null) return const LibraryPreviewData();
      final pages = await local.getNotebookPages(key.pageId);
      if (pages.isEmpty) return const LibraryPreviewData();
      return LibraryPreviewData(
        image: await NotebookExportService().renderPage(
          notebook,
          pages.first,
          targetWidth: 240,
        ),
      );
    });

class LibraryPreview extends ConsumerWidget {
  const LibraryPreview({super.key, required this.item});
  final LibraryItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folder = item.folder;
    if (folder != null) {
      return AspectRatio(
        aspectRatio: .85,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: FittedBox(
                child: Icon(Icons.folder_rounded, color: folder.displayColor),
              ),
            ),
            FractionallySizedBox(
              widthFactor: .5,
              heightFactor: .45,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .85),
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Icon(
                  folder.displayIcon,
                  color: folder.displayColor,
                  size: 28,
                ),
              ),
            ),
          ],
        ),
      );
    }
    final page = item.page!;
    final data =
        ref
            .watch(
              libraryPreviewProvider((
                userId: item.userId,
                pageId: item.id,
                type: item.type,
                updatedAt: item.updatedAt,
              )),
            )
            .valueOrNull;
    final isBook = page.pageType == PageType.notebook;
    return AspectRatio(
      aspectRatio: .72,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: isBook ? const Color(0xff48c9e5) : const Color(0xfffaf9ed),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(3),
            topRight: Radius.circular(isBook ? 10 : 7),
            bottomRight: const Radius.circular(5),
            bottomLeft: const Radius.circular(3),
          ),
          border: Border.all(color: Colors.black.withValues(alpha: .13)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: .13),
              blurRadius: 4,
              offset: const Offset(1, 2),
            ),
          ],
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (data?.image != null)
              Image.memory(
                data!.image!,
                fit: BoxFit.contain,
                gaplessPlayback: true,
              )
            else if (page.pageType == PageType.textdoc)
              _TextPreview(title: item.name, document: data?.document)
            else if (!isBook)
              const CustomPaint(painter: _RuledPreviewPainter()),
            if (isBook)
              Positioned(
                top: 0,
                bottom: 0,
                right: 6,
                width: 5,
                child: ColoredBox(
                  color: const Color(0xff145e79).withValues(alpha: .25),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TextPreview extends StatelessWidget {
  const _TextPreview({required this.title, this.document});
  final String title;
  final TextDocument? document;
  @override
  Widget build(BuildContext context) {
    final blocks = <Widget>[];
    for (final op in document?.contentDelta ?? const []) {
      if (blocks.length >= 10) break;
      if (op is! Map) continue;
      final insert = op['insert'];
      if (insert is String && insert.trim().isNotEmpty) {
        blocks.add(
          Text(
            insert.trim(),
            maxLines: 6,
            overflow: TextOverflow.clip,
            style: const TextStyle(fontSize: 14, color: Colors.black87),
          ),
        );
      } else if (insert is Map) {
        final table = JMTableEmbedData.tryFromData(
          insert[jmNotesTableEmbedType],
        );
        if (table != null) {
          blocks.add(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Table(
                border:
                    table.showBorders
                        ? TableBorder.all(color: Colors.black38)
                        : null,
                children: [
                  for (final row in table.rows.take(4))
                    TableRow(
                      children: [
                        for (final cell in row.take(4))
                          Padding(
                            padding: const EdgeInsets.all(7),
                            child: Text(
                              cell,
                              maxLines: 2,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.black87,
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          );
        } else if (insert.containsKey('image'))
          blocks.add(
            const Align(
              alignment: Alignment.centerLeft,
              child: Icon(
                Icons.image_outlined,
                color: Colors.black38,
                size: 48,
              ),
            ),
          );
      }
    }
    return ColoredBox(
      color: Colors.white,
      child: FittedBox(
        fit: BoxFit.contain,
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 400,
          height: 556,
          child: ClipRect(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(36, 52, 36, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      color: Colors.black,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Expanded(
                    child: ClipRect(
                      child: OverflowBox(
                        alignment: Alignment.topLeft,
                        maxHeight: double.infinity,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: blocks,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RuledPreviewPainter extends CustomPainter {
  const _RuledPreviewPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final paint =
        Paint()
          ..color = const Color(0xffd9ddce)
          ..strokeWidth = .5;
    for (double y = 20; y < size.height; y += 6) {
      canvas.drawLine(Offset(7, y), Offset(size.width - 7, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
