import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/library_item.dart';
import '../../data/page_model.dart';
import '../../providers/library_preview_provider.dart';
import '../../theme/document_type_presentation.dart';
import 'folder_artwork.dart';
import 'textdoc_preview.dart';

// Compatibility for existing consumers; new code can import data/providers directly.
export '../../data/library_preview_data.dart';
export '../../providers/library_preview_provider.dart';

class LibraryPreview extends ConsumerWidget {
  const LibraryPreview({super.key, required this.item});
  final LibraryItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folder = item.folder;
    if (folder != null) {
      return FolderArtwork(
        color: folder.displayColor,
        icon:
            folder.icon == null || folder.icon == 'folder'
                ? null
                : folder.displayIcon,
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
    final isText = page.pageType == PageType.textdoc;
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: '${labelForPageType(page.pageType)} preview: ${item.name}',
      child: AspectRatio(
        aspectRatio: .72,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color:
                isText
                    ? Theme.of(context).scaffoldBackgroundColor
                    : isBook
                    ? const Color(0xff48c9e5)
                    : const Color(0xfffaf9ed),
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(3),
              topRight: Radius.circular(isBook ? 10 : 7),
              bottomRight: const Radius.circular(5),
              bottomLeft: const Radius.circular(3),
            ),
            border: Border.all(
              color:
                  isText
                      ? colors.outlineVariant
                      : Colors.black.withValues(alpha: .13),
            ),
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
              if (isText)
                TextDocPreview(title: item.name, document: data?.document)
              else if (data?.image != null)
                Image.memory(
                  data!.image!,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                )
              else if (!isBook)
                const CustomPaint(painter: _RuledPreviewPainter()),
              if (isText)
                Positioned(
                  left: 5,
                  bottom: 5,
                  child: Tooltip(
                    message: labelForPageType(page.pageType),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Icon(
                          iconForPageType(page.pageType),
                          size: 14,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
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
