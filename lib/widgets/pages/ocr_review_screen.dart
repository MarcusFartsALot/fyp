import 'package:flutter/material.dart';
import 'dart:io';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import '../../data/structured_ocr.dart';

class OcrReviewScreen extends StatefulWidget {
  const OcrReviewScreen({
    super.key,
    required this.text,
    this.sourceImagePath,
    this.allowFormatting = true,
    this.actionLabel = 'Add below existing content',
  });
  final String text;
  final String? sourceImagePath;
  final bool allowFormatting;
  final String actionLabel;
  @override
  State<OcrReviewScreen> createState() => _OcrReviewScreenState();
}

class _OcrReviewScreenState extends State<OcrReviewScreen> {
  late final controller = quill.QuillController(
    document: structuredOcrDocument(widget.text),
    selection: const TextSelection.collapsed(offset: 0),
  );
  final focus = FocusNode();
  final scroll = ScrollController();
  @override
  void dispose() {
    controller.dispose();
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  void format(String key, dynamic value) {
    final current = controller.getSelectionStyle().attributes[key]?.value;
    controller.formatSelection(
      quill.Attribute.fromKeyValue(key, current == value ? null : value),
    );
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Review extracted text'),
      actions: [
        if (widget.sourceImagePath != null)
          IconButton(
            tooltip: 'View original',
            icon: const Icon(Icons.image_outlined),
            onPressed:
                () => showDialog<void>(
                  context: context,
                  builder:
                      (dialogContext) => Dialog(
                        key: const ValueKey('ocr_original_image_dialog'),
                        clipBehavior: Clip.antiAlias,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: InteractiveViewer(
                                maxScale: 5,
                                child: Image.file(
                                  File(widget.sourceImagePath!),
                                  fit: BoxFit.contain,
                                  errorBuilder:
                                      (_, __, ___) => const Padding(
                                        padding: EdgeInsets.all(24),
                                        child: Text(
                                          'The original image is no longer available.',
                                        ),
                                      ),
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(dialogContext),
                              child: const Text('Back to text'),
                            ),
                          ],
                        ),
                      ),
                ),
          ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          if (MediaQuery.viewInsetsOf(context).bottom == 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                widget.allowFormatting
                    ? 'Edit the text and formatting, then add it to your note.'
                    : 'Edit the text, then add it as a movable text box.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          if (widget.allowFormatting)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Bold',
                    icon: const Icon(Icons.format_bold),
                    onPressed: () => format('bold', true),
                  ),
                  TextButton(
                    onPressed: () => format('header', 2),
                    child: const Text('Heading'),
                  ),
                  IconButton(
                    tooltip: 'Numbered list',
                    icon: const Icon(Icons.format_list_numbered),
                    onPressed: () => format('list', 'ordered'),
                  ),
                  IconButton(
                    tooltip: 'Bullet list',
                    icon: const Icon(Icons.format_list_bulleted),
                    onPressed: () => format('list', 'bullet'),
                  ),
                  TextButton(
                    onPressed: () {
                      controller.formatSelection(
                        quill.Attribute.fromKeyValue('header', null),
                      );
                      controller.formatSelection(
                        quill.Attribute.fromKeyValue('list', null),
                      );
                    },
                    child: const Text('Body'),
                  ),
                ],
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child: quill.QuillEditor(
              controller: controller,
              focusNode: focus,
              scrollController: scroll,
              config: const quill.QuillEditorConfig(
                padding: EdgeInsets.all(20),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton.icon(
              icon: const Icon(Icons.playlist_add),
              label: Text(widget.actionLabel),
              onPressed:
                  () => Navigator.pop(
                    context,
                    controller.document.toDelta().toJson(),
                  ),
            ),
          ),
        ],
      ),
    ),
  );
}
