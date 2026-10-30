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

const documentPreviewAspectRatio = .72;
const documentCoverRadius = BorderRadius.only(
  topLeft: Radius.circular(2),
  bottomLeft: Radius.circular(2),
  topRight: Radius.circular(12),
  bottomRight: Radius.circular(12),
);

double libraryArtworkAspectRatio(LibraryItem item) =>
    item.folder != null ? folderArtworkAspectRatio : documentPreviewAspectRatio;

/// A consistent row slot without stretching landscape folders into book shapes.
class LibraryRowPreview extends StatelessWidget {
  const LibraryRowPreview({super.key, required this.item});
  final LibraryItem item;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 64,
    height: 84,
    child: Center(
      child: AspectRatio(
        aspectRatio: libraryArtworkAspectRatio(item),
        child: LibraryPreview(item: item),
      ),
    ),
  );
}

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
    final isText = page.pageType == PageType.textdoc;
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: '${labelForPageType(page.pageType)} preview: ${item.name}',
      child: AspectRatio(
        aspectRatio: documentPreviewAspectRatio,
        child: Container(
          decoration: BoxDecoration(
            color:
                isText
                    ? Theme.of(context).scaffoldBackgroundColor
                    : colors.surfaceContainerLow,
            borderRadius: documentCoverRadius,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: .13),
                blurRadius: 4,
                offset: const Offset(1, 2),
              ),
            ],
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: documentCoverRadius,
            border: Border.all(color: colors.outlineVariant),
          ),
          child: ClipRRect(
            borderRadius: documentCoverRadius,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (isText)
                  TextDocPreview(title: item.name, document: data?.document)
                else if (data?.image != null)
                  Image.memory(
                    data!.image!,
                    fit: BoxFit.contain,
                    alignment: Alignment.topCenter,
                    gaplessPlayback: true,
                  )
                else
                  Center(
                    child: Icon(
                      iconForPageType(page.pageType),
                      color: colors.onSurfaceVariant,
                      size: 30,
                    ),
                  ),
                Positioned(
                  left: 1,
                  top: 1,
                  bottom: 1,
                  width: 2,
                  child: IgnorePointer(
                    child: ColoredBox(
                      color: colors.onSurface.withValues(alpha: .08),
                    ),
                  ),
                ),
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}
