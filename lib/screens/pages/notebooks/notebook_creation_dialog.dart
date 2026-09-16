import 'package:flutter/material.dart';

import '../../../data/notebook_model.dart';
import '../../../services/notebook_templates.dart';

class NotebookCreationOptions {
  const NotebookCreationOptions({
    required this.title,
    required this.size,
    required this.orientation,
    required this.paperTemplate,
  });

  final String title;
  final String size;
  final NotebookOrientation orientation;
  final PaperTemplate paperTemplate;
}

Future<NotebookCreationOptions?> showNotebookCreationDialog(
  BuildContext context, {
  String? userId,
}) async {
  final templates =
      userId == null
          ? <NotebookTemplate>[]
          : await NotebookTemplates.load(userId);
  if (!context.mounted) return null;
  return showDialog<NotebookCreationOptions>(
    context: context,
    builder: (_) => _NotebookCreationDialog(templates: templates),
  );
}

class _NotebookCreationDialog extends StatefulWidget {
  const _NotebookCreationDialog({required this.templates});
  final List<NotebookTemplate> templates;

  @override
  State<_NotebookCreationDialog> createState() =>
      _NotebookCreationDialogState();
}

class _NotebookCreationDialogState extends State<_NotebookCreationDialog> {
  final TextEditingController _titleController = TextEditingController();
  String _size = 'A4';
  NotebookOrientation _orientation = NotebookOrientation.portrait;
  PaperTemplate _paperTemplate = PaperTemplate.blank;

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Create notebook'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.templates.isNotEmpty) ...[
            DropdownButtonFormField<String>(
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Saved template'),
              items:
                  widget.templates
                      .map(
                        (t) => DropdownMenuItem(
                          value: t.id,
                          child: Text(
                            t.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
              onChanged: (id) {
                final t = widget.templates.firstWhere((t) => t.id == id);
                setState(() {
                  _size = t.size;
                  _orientation = t.orientation;
                  _paperTemplate = t.paper;
                });
              },
            ),
            const SizedBox(height: 16),
          ],
          TextField(
            controller: _titleController,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Notebook title',
              hintText: 'Untitled Notebook',
            ),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            isExpanded: true,
            key: ValueKey(_size),
            initialValue: _size,
            decoration: const InputDecoration(labelText: 'Paper size'),
            items:
                const ['A4', 'A5', 'Letter']
                    .map(
                      (size) =>
                          DropdownMenuItem(value: size, child: Text(size)),
                    )
                    .toList(),
            onChanged: (value) => setState(() => _size = value ?? 'A4'),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<NotebookOrientation>(
            isExpanded: true,
            key: ValueKey(_orientation),
            initialValue: _orientation,
            decoration: const InputDecoration(labelText: 'Orientation'),
            items:
                NotebookOrientation.values
                    .map(
                      (orientation) => DropdownMenuItem(
                        value: orientation,
                        child: Text(
                          orientation == NotebookOrientation.portrait
                              ? 'Portrait'
                              : 'Landscape',
                        ),
                      ),
                    )
                    .toList(),
            onChanged:
                (value) => setState(
                  () => _orientation = value ?? NotebookOrientation.portrait,
                ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<PaperTemplate>(
            isExpanded: true,
            key: ValueKey(_paperTemplate),
            initialValue: _paperTemplate,
            decoration: const InputDecoration(labelText: 'Default paper'),
            items:
                PaperTemplate.values
                    .map(
                      (template) => DropdownMenuItem(
                        value: template,
                        child: Text(template.label),
                      ),
                    )
                    .toList(),
            onChanged:
                (value) => setState(
                  () => _paperTemplate = value ?? PaperTemplate.blank,
                ),
          ),
        ],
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
              NotebookCreationOptions(
                title: _titleController.text.trim(),
                size: _size,
                orientation: _orientation,
                paperTemplate: _paperTemplate,
              ),
            ),
        child: const Text('Create'),
      ),
    ],
  );
}
