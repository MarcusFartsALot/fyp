import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../data/ai_notes.dart';
import '../../services/summarized_notes_store.dart';
import '../../theme/app_theme.dart';
import '../common/jm_sheet_navigation.dart';
import '../common/jm_surface_card.dart';
import '../notebook/notebook_tool_sheets.dart';

class SummarizedNotesSheet extends StatefulWidget {
  const SummarizedNotesSheet({
    super.key,
    required this.userId,
    required this.documentId,
    required this.store,
    required this.onAdd,
    this.selectedNote,
  });
  final String userId, documentId;
  final SummarizedNotesStore store;
  final Future<void> Function(BuildContext, AiNotesResult) onAdd;
  final SummarizedNote? selectedNote;
  @override
  State<SummarizedNotesSheet> createState() => _SummarizedNotesSheetState();
}

class _SummarizedNotesSheetState extends State<SummarizedNotesSheet> {
  List<SummarizedNote> _notes = [];
  late SummarizedNote? _selected = widget.selectedNote;
  bool _loading = true, _adding = false, _deleting = false;
  bool _added = false;
  AiNotesResult? _pendingInsertion;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (_selected == null) {
      _load();
    } else {
      _loading = false;
    }
  }

  Future<void> _open(SummarizedNote note) async {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    await pushJmSheetPage<void>(
      context,
      (_) => SummarizedNotesSheet(
        userId: widget.userId,
        documentId: widget.documentId,
        store: widget.store,
        onAdd: widget.onAdd,
        selectedNote: note,
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _load() async {
    try {
      final notes = await widget.store.load(widget.userId, widget.documentId);
      if (mounted) setState(() => _notes = notes);
    } on Object {
      if (mounted) setState(() => _error = 'Could not load summarized notes');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _add() async {
    final note = _selected;
    if (note == null || _adding || _deleting) return;
    setState(() {
      _adding = true;
      _added = false;
      _error = null;
    });
    try {
      final result = note.result;
      _pendingInsertion ??= AiNotesResult(
        jobId: const Uuid().v4(),
        documentId: result.documentId,
        markdown: result.markdown,
        sourceCount: result.sourceCount,
        sources: result.sources,
        modelUsed: result.modelUsed,
        promptVersion: result.promptVersion,
      );
      await widget.onAdd(context, _pendingInsertion!);
      _pendingInsertion = null;
      final added = SummarizedNote(
        userId: note.userId,
        result: note.result,
        createdAt: note.createdAt,
        added: true,
      );
      if (mounted) {
        setState(() {
          _selected = added;
          _added = true;
        });
      }
      if (!note.added) await widget.store.markAdded(note);
    } on AiNotesCancelled {
      _pendingInsertion = null;
      // The user returned from choosing a notebook page.
    } on Object {
      if (mounted) {
        setState(
          () =>
              _error =
                  _added
                      ? 'Notes added. Could not save their status.'
                      : 'Could not add these notes. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<void> _delete(SummarizedNote note) async {
    if (_adding || _deleting) return;
    setState(() => _deleting = true);
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Text('Delete summarized notes?'),
            content: const Text(
              'Remove this saved summary? Notes already added to your documents are kept.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Delete'),
              ),
            ],
          ),
    );
    try {
      if (confirmed != true) return;
      await widget.store.remove(note);
      if (mounted) {
        if (_selected != null) {
          Navigator.pop(context);
          return;
        }
        setState(() {
          _notes.removeWhere((item) => item.result.jobId == note.result.jobId);
          _pendingInsertion = null;
          _added = false;
          _error = null;
        });
      }
    } on Object {
      if (mounted) {
        setState(
          () => _error = 'Could not delete this summary. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_adding && !_deleting,
    child: NotebookSettingsSheet(
      title: 'Summarized Notes',
      embedded: true,
      showBackButton: true,
      onBack: () {
        if (_adding || _deleting) return;
        Navigator.pop(context);
      },
      children: [
        if (_loading) const LinearProgressIndicator(),
        if (!_loading && _selected == null && _notes.isEmpty && _error == null)
          JMSurfaceCard(
            color: AppColors.sheetGroupOf(context),
            child: const Column(
              children: [
                JMIconBadge(icon: Icons.auto_awesome_outlined),
                SizedBox(height: 12),
                Text('No summarized notes yet'),
                SizedBox(height: 6),
                Text(
                  'Generate notes from images or audio to save them here.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        if (_selected case final note?) ...[
          for (final block in note.result.blocks)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: SelectableText(
                '${block.kind == AiNoteKind.bullet ? '• ' : ''}${block.plainText}',
                style: switch (block.kind) {
                  AiNoteKind.title => Theme.of(context).textTheme.titleLarge,
                  AiNoteKind.heading || AiNoteKind.subheading =>
                    Theme.of(context).textTheme.titleMedium,
                  _ => Theme.of(context).textTheme.bodyMedium,
                },
              ),
            ),
          FilledButton.icon(
            onPressed: _adding || _deleting ? null : _add,
            icon: const Icon(Icons.note_add_outlined),
            label: Text(_adding ? 'Adding…' : 'Add to document'),
          ),
          if (_added)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Notes added',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.success),
              ),
            ),
          TextButton.icon(
            onPressed: _adding || _deleting ? null : () => _delete(note),
            icon: const Icon(Icons.delete_outline_rounded),
            label: const Text('Delete summary'),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
          ),
        ] else
          for (final note in _notes)
            JMSurfaceCard(
              color: AppColors.sheetGroupOf(context),
              margin: const EdgeInsets.only(bottom: 10),
              padding: EdgeInsets.zero,
              onTap: _adding || _deleting ? null : () => _open(note),
              child: ListTile(
                leading: const JMIconBadge(icon: Icons.description_outlined),
                title: Text(
                  note.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '${DateFormat('d MMM yyyy · h:mm a').format(note.createdAt.toLocal())}${note.added ? ' · Added' : ''}',
                ),
                trailing: IconButton(
                  tooltip: 'Delete summary',
                  onPressed: _adding || _deleting ? null : () => _delete(note),
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
              ),
            ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              _error!,
              style: const TextStyle(color: AppColors.error),
            ),
          ),
      ],
    ),
  );
}
