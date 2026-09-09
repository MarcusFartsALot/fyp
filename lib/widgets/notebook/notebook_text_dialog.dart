import 'package:flutter/material.dart';

import '../../data/notebook_element.dart';

/// Owns its controller until the route's closing animation has finished.
class NotebookTextDialog extends StatefulWidget {
  const NotebookTextDialog({super.key, required this.element});

  final TextElement element;

  @override
  State<NotebookTextDialog> createState() => _NotebookTextDialogState();
}

class _NotebookTextDialogState extends State<NotebookTextDialog> {
  late final TextEditingController _text = TextEditingController(
    text: widget.element.text,
  );
  late double _size = widget.element.fontSize.clamp(10, 42);
  late bool _bold = widget.element.bold;
  late bool _italic = widget.element.italic;
  late bool _underline = widget.element.underline;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Edit text box'),
    content: SingleChildScrollView(
      child: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _text,
              autofocus: true,
              minLines: 3,
              maxLines: 8,
              decoration: const InputDecoration(hintText: 'Enter text'),
              style: TextStyle(
                fontSize: _size,
                fontWeight: _bold ? FontWeight.bold : FontWeight.normal,
                fontStyle: _italic ? FontStyle.italic : FontStyle.normal,
                decoration:
                    _underline ? TextDecoration.underline : TextDecoration.none,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              children: [
                IconButton(
                  tooltip: 'Bold',
                  isSelected: _bold,
                  onPressed: () => setState(() => _bold = !_bold),
                  icon: const Icon(Icons.format_bold),
                ),
                IconButton(
                  tooltip: 'Italic',
                  isSelected: _italic,
                  onPressed: () => setState(() => _italic = !_italic),
                  icon: const Icon(Icons.format_italic),
                ),
                IconButton(
                  tooltip: 'Underline',
                  isSelected: _underline,
                  onPressed: () => setState(() => _underline = !_underline),
                  icon: const Icon(Icons.format_underline),
                ),
              ],
            ),
            Row(
              children: [
                Text('${_size.round()} pt'),
                Expanded(
                  child: Slider(
                    value: _size,
                    min: 10,
                    max: 42,
                    divisions: 16,
                    label: _size.round().toString(),
                    onChanged: (size) => setState(() => _size = size),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed:
            () => Navigator.pop(
              context,
              widget.element.copyWith(
                text: _text.text,
                fontSize: _size,
                bold: _bold,
                italic: _italic,
                underline: _underline,
              ),
            ),
        child: const Text('Save'),
      ),
    ],
  );
}
