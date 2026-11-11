import '../../widgets/common/jm_bottom_sheet.dart';
import 'package:flutter/material.dart';
import '../../data/notebook_model.dart';
import '../../services/notebook_templates.dart';

Future<void> showNotebookTemplates(BuildContext context, String userId) =>
    showJMBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _TemplateManager(userId: userId),
    );

class _TemplateManager extends StatefulWidget {
  const _TemplateManager({required this.userId});
  final String userId;
  @override
  State<_TemplateManager> createState() => _TemplateManagerState();
}

class _TemplateManagerState extends State<_TemplateManager> {
  List<NotebookTemplate> _items = [];
  bool _loading = true, _saving = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await NotebookTemplates.load(widget.userId);
      if (mounted) {
        setState(() {
          _items = items;
          _loading = false;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Could not load templates';
        });
      }
    }
  }

  Future<void> _save(List<NotebookTemplate> items) async {
    setState(() => _saving = true);
    try {
      await NotebookTemplates.save(widget.userId, items);
      if (mounted) setState(() => _items = items);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save templates; please try again'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _edit([NotebookTemplate? existing]) async {
    final result = await showDialog<NotebookTemplate>(
      context: context,
      builder: (_) => _TemplateEditor(existing: existing),
    );
    if (result == null || !mounted) return;
    await _save([..._items.where((t) => t.id != result.id), result]);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .72,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Manage Notebook Templates',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: 'Close templates',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.all(20),
            child: Text(
              'Save paper presets for new notebooks; your templates are saved on this device for this account',
            ),
          ),
          Expanded(
            child:
                _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                    ? Center(
                      child: TextButton(
                        onPressed: _load,
                        child: Text('$_error Retry'),
                      ),
                    )
                    : _items.isEmpty
                    ? const Center(child: Text('No saved templates yet'))
                    : ListView(
                      children: [
                        for (final item in _items)
                          ListTile(
                            leading: const Icon(Icons.description_outlined),
                            title: Text(item.name),
                            subtitle: Text(
                              '${item.size} · ${item.orientation.name} · ${item.paper.label}',
                            ),
                            onTap: _saving ? null : () => _edit(item),
                            trailing: IconButton(
                              tooltip: 'Delete ${item.name}',
                              icon: const Icon(Icons.delete_outline),
                              onPressed:
                                  _saving
                                      ? null
                                      : () async {
                                        final confirmed = await showDialog<
                                          bool
                                        >(
                                          context: context,
                                          builder:
                                              (ctx) => AlertDialog(
                                                title: const Text(
                                                  'Delete template?',
                                                ),
                                                content: const Text(
                                                  'Existing notebooks will keep their paper settings',
                                                ),
                                                actions: [
                                                  TextButton(
                                                    onPressed:
                                                        () => Navigator.pop(
                                                          ctx,
                                                          false,
                                                        ),
                                                    child: const Text('Cancel'),
                                                  ),
                                                  TextButton(
                                                    onPressed:
                                                        () => Navigator.pop(
                                                          ctx,
                                                          true,
                                                        ),
                                                    child: const Text('Delete'),
                                                  ),
                                                ],
                                              ),
                                        );
                                        if (confirmed == true && mounted) {
                                          await _save(
                                            _items
                                                .where((t) => t.id != item.id)
                                                .toList(),
                                          );
                                        }
                                      },
                            ),
                          ),
                      ],
                    ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: FilledButton.icon(
              onPressed: _saving || _loading ? null : () => _edit(),
              icon: const Icon(Icons.add),
              label: const Text('New template'),
            ),
          ),
        ],
      ),
    ),
  );
}

class _TemplateEditor extends StatefulWidget {
  const _TemplateEditor({this.existing});
  final NotebookTemplate? existing;
  @override
  State<_TemplateEditor> createState() => _TemplateEditorState();
}

class _TemplateEditorState extends State<_TemplateEditor> {
  late final TextEditingController _name;
  late String _size;
  late PaperTemplate _paper;
  late NotebookOrientation _orientation;
  final _form = GlobalKey<FormState>();
  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.existing?.name ?? '');
    _size = widget.existing?.size ?? 'A4';
    _paper = widget.existing?.paper ?? PaperTemplate.blank;
    _orientation = widget.existing?.orientation ?? NotebookOrientation.portrait;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.existing == null ? 'New template' : 'Edit template'),
    content: SingleChildScrollView(
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Template name'),
              validator:
                  (value) =>
                      value == null || value.trim().isEmpty
                          ? 'Enter a name'
                          : null,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _size,
              decoration: const InputDecoration(labelText: 'Paper size'),
              items:
                  ['A4', 'A5', 'Letter']
                      .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                      .toList(),
              onChanged: (v) => _size = v!,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<NotebookOrientation>(
              isExpanded: true,
              initialValue: _orientation,
              decoration: const InputDecoration(labelText: 'Orientation'),
              items:
                  NotebookOrientation.values
                      .map(
                        (v) => DropdownMenuItem(value: v, child: Text(v.name)),
                      )
                      .toList(),
              onChanged: (v) => _orientation = v!,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<PaperTemplate>(
              isExpanded: true,
              initialValue: _paper,
              decoration: const InputDecoration(labelText: 'Paper'),
              items:
                  PaperTemplate.values
                      .map(
                        (v) => DropdownMenuItem(value: v, child: Text(v.label)),
                      )
                      .toList(),
              onChanged: (v) => _paper = v!,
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
        onPressed: () {
          if (_form.currentState!.validate()) {
            Navigator.pop(
              context,
              NotebookTemplate(
                id:
                    widget.existing?.id ??
                    DateTime.now().microsecondsSinceEpoch.toString(),
                name: _name.text.trim(),
                size: _size,
                orientation: _orientation,
                paper: _paper,
              ),
            );
          }
        },
        child: const Text('Save'),
      ),
    ],
  );
}
