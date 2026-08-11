import 'package:flutter/material.dart';

import '../../../data/notebook_model.dart';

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
  BuildContext context,
) =>
    showDialog<NotebookCreationOptions>(
      context: context,
      builder: (_) => const _NotebookCreationDialog(),
    );

class _NotebookCreationDialog extends StatefulWidget {
  const _NotebookCreationDialog();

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
                initialValue: _size,
                decoration: const InputDecoration(labelText: 'Paper size'),
                items: const ['A4', 'A5', 'Letter']
                    .map((size) => DropdownMenuItem(
                          value: size,
                          child: Text(size),
                        ))
                    .toList(),
                onChanged: (value) => setState(() => _size = value ?? 'A4'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<NotebookOrientation>(
                initialValue: _orientation,
                decoration: const InputDecoration(labelText: 'Orientation'),
                items: NotebookOrientation.values
                    .map((orientation) => DropdownMenuItem(
                          value: orientation,
                          child: Text(
                            orientation == NotebookOrientation.portrait
                                ? 'Portrait'
                                : 'Landscape',
                          ),
                        ))
                    .toList(),
                onChanged: (value) => setState(
                  () => _orientation = value ?? NotebookOrientation.portrait,
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<PaperTemplate>(
                initialValue: _paperTemplate,
                decoration: const InputDecoration(labelText: 'Default paper'),
                items: PaperTemplate.values
                    .map((template) => DropdownMenuItem(
                          value: template,
                          child: Text(template.label),
                        ))
                    .toList(),
                onChanged: (value) => setState(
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
            onPressed: () => Navigator.pop(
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
