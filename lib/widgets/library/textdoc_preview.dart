import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import '../../data/text_document_model.dart';
import '../../data/textdoc_content.dart';
import '../../data/table_embed_model.dart';
import '../../services/document_media.dart';
import '../../theme/textdoc_theme.dart';

/// A miniature of the saved document, rendered by the editor's rich-text engine.
/// It cannot receive focus, edit content, fetch remote media or open attachments.
class TextDocPreview extends StatefulWidget {
  const TextDocPreview({super.key, required this.title, this.document});
  final String title;
  final TextDocument? document;
  @override
  State<TextDocPreview> createState() => _TextDocPreviewState();
}

class _TextDocPreviewState extends State<TextDocPreview> {
  late quill.QuillController controller;
  final focus = FocusNode(canRequestFocus: false);
  final scroll = ScrollController();

  void load() {
    final document = decodeTextDocContent(
      widget.document?.contentDelta,
      widget.document?.plainText ?? '',
    );
    // Render only a leading excerpt: a tiny library card never needs to lay out
    // a whole long document. Delta slicing retains inline and block attributes.
    final preview =
        document.length > 4001
            ? quill.Document.fromJson(
              (document.toDelta().slice(0, 4000)..insert('\n')).toJson(),
            )
            : document;
    controller = quill.QuillController(
      document: preview,
      selection: const TextSelection.collapsed(offset: 0),
      readOnly: true,
    );
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(TextDocPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.document, widget.document)) {
      controller.dispose();
      load();
    }
  }

  @override
  void dispose() {
    controller.dispose();
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: IgnorePointer(
      child: ExcludeFocus(
        child: ColoredBox(
          key: const ValueKey('textdoc_preview_surface'),
          color: Theme.of(context).scaffoldBackgroundColor,
          child: FittedBox(
            fit: BoxFit.contain,
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: 400,
              height: 556,
              child: ClipRect(
                child: SingleChildScrollView(
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(48, 72, 48, 40),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(widget.title, style: textDocTitleStyle(context)),
                      const SizedBox(height: 20),
                      Localizations.override(
                        context: context,
                        delegates: const [
                          quill.FlutterQuillLocalizations.delegate,
                        ],
                        child: quill.QuillEditor(
                          controller: controller,
                          focusNode: focus,
                          scrollController: scroll,
                          config: const quill.QuillEditorConfig(
                            scrollable: false,
                            showCursor: false,
                            enableInteractiveSelection: false,
                            padding: EdgeInsets.zero,
                            unknownEmbedBuilder: _PreviewEmbedBuilder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _PreviewEmbedBuilder extends quill.EmbedBuilder {
  const _PreviewEmbedBuilder();
  @override
  String get key => 'preview';
  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    final value = embedContext.node.value;
    Object? tableData = value.data;
    if (value.type == jmNotesTableEmbedType && tableData is String) {
      try {
        tableData = jsonDecode(tableData);
      } catch (_) {
        tableData = null;
      }
    }
    final table =
        value.type == jmNotesTableEmbedType
            ? JMTableEmbedData.tryFromData(tableData)
            : null;
    if (table != null) {
      final color = Theme.of(context).colorScheme.onSurface;
      return Table(
        border:
            table.showBorders
                ? TableBorder.all(color: color.withValues(alpha: .35))
                : null,
        children: [
          for (final row in table.rows)
            TableRow(
              children: [
                for (final cell in row)
                  Padding(
                    padding: const EdgeInsets.all(7),
                    child: Text(cell, style: TextStyle(color: color)),
                  ),
              ],
            ),
        ],
      );
    }
    final imagePath =
        value.type == 'image' ? localDocumentMediaPath(value.data) : null;
    if (imagePath != null) {
      return Image(
        image: documentImage(imagePath, maxPixels: 480),
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => const Icon(Icons.image_outlined),
      );
    }
    return Icon(switch (value.type) {
      'video' => Icons.videocam_outlined,
      'image' => Icons.image_outlined,
      _ => Icons.attach_file,
    }, color: Theme.of(context).colorScheme.onSurfaceVariant);
  }
}
