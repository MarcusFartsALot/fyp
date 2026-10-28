import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import '../../data/structured_ocr.dart';

class OcrReviewScreen extends StatefulWidget {
  const OcrReviewScreen({super.key, required this.text});
  final String text;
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
    appBar: AppBar(title: const Text('Review extracted text')),
    body: SafeArea(
      child: Column(
        children: [
          if (MediaQuery.viewInsetsOf(context).bottom == 0)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                'Check the text and formatting. '
                'Changes stay editable after adding.',
              ),
            ),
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
              label: const Text('Add below existing content'),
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
