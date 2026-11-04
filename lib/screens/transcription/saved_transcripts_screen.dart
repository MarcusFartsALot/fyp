import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/live_transcript.dart';
import '../../providers/providers.dart';
import '../../providers/transcription_provider.dart';

class SavedTranscriptsScreen extends ConsumerWidget {
  const SavedTranscriptsScreen({super.key, required this.userId});
  final String userId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owner = ref.watch(currentUserProvider)?.id == userId;
    return Scaffold(
      appBar: AppBar(title: const Text('Saved transcripts')),
      body:
          !owner
              ? const Center(child: Text('Account changed.'))
              : ref
                  .watch(savedTranscriptsProvider(userId))
                  .when(
                    loading:
                        () => const Center(child: CircularProgressIndicator()),
                    error:
                        (_, _) => Center(
                          child: TextButton(
                            onPressed:
                                () => ref.invalidate(
                                  savedTranscriptsProvider(userId),
                                ),
                            child: const Text('Could not load. Retry'),
                          ),
                        ),
                    data:
                        (items) =>
                            items.isEmpty
                                ? const Center(
                                  child: Text(
                                    'Your saved transcripts will appear here.',
                                  ),
                                )
                                : ListView.builder(
                                  itemCount: items.length,
                                  itemBuilder: (context, index) {
                                    final item = items[index];
                                    return ListTile(
                                      leading: Icon(
                                        item.source == AudioSourceType.phone
                                            ? Icons.phone_android
                                            : Icons.visibility_outlined,
                                      ),
                                      title: Text(item.title),
                                      subtitle: Text(
                                        '${item.createdAt.toLocal().toString().split('.').first} · ${item.language} · ${item.durationSeconds.round()}s',
                                      ),
                                      trailing: const Icon(Icons.chevron_right),
                                      onTap:
                                          () => Navigator.push(
                                            context,
                                            MaterialPageRoute<void>(
                                              builder:
                                                  (_) => _TranscriptEditor(
                                                    item: item,
                                                  ),
                                            ),
                                          ),
                                    );
                                  },
                                ),
                  ),
    );
  }
}

class _TranscriptEditor extends ConsumerStatefulWidget {
  const _TranscriptEditor({required this.item});
  final LiveTranscript item;
  @override
  ConsumerState<_TranscriptEditor> createState() => _TranscriptEditorState();
}

class _TranscriptEditorState extends ConsumerState<_TranscriptEditor> {
  late final _title = TextEditingController(text: widget.item.title);
  late final _text = TextEditingController(text: widget.item.text);
  bool _busy = false;
  bool _edited = false;
  Future<void> _save() async {
    setState(() => _busy = true);
    final item = widget.item;
    try {
      await ref
          .read(liveTranscriptRepositoryProvider)
          .save(
            LiveTranscript(
              id: item.id,
              userId: item.userId,
              title: _title.text.trim(),
              source: item.source,
              createdAt: item.createdAt,
              durationSeconds: item.durationSeconds,
              language: item.language,
              text: _text.text.trim(),
              noteId: item.noteId,
              summary: _text.text.trim() == item.text ? item.summary : null,
            ),
          );
      ref.invalidate(savedTranscriptsProvider(item.userId));
      if (mounted) {
        setState(() => _edited = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.pop(context);
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not save. A title, transcript and matching account are required.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('Delete saved transcript?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Delete'),
              ),
            ],
          ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(liveTranscriptRepositoryProvider)
          .delete(widget.item.userId, widget.item.id);
      ref.invalidate(savedTranscriptsProvider(widget.item.userId));
      if (mounted) {
        setState(() => _edited = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.pop(context);
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not delete. Try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(currentUserProvider)?.id != widget.item.userId) {
      return const Scaffold(body: Center(child: Text('Account changed.')));
    }
    return PopScope(
      canPop: !_edited && !_busy,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _busy) return;
        final discard = await showDialog<bool>(
          context: context,
          builder:
              (context) => AlertDialog(
                title: const Text('Discard unsaved edits?'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Keep editing'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Discard'),
                  ),
                ],
              ),
        );
        if (discard == true && mounted) {
          setState(() => _edited = false);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) Navigator.pop(context);
          });
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Transcript'),
          actions: [
            IconButton(
              tooltip: 'Delete',
              onPressed: _busy ? null : _delete,
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            TextField(
              controller: _title,
              enabled: !_busy,
              onChanged: (_) => setState(() => _edited = true),
              decoration: const InputDecoration(labelText: 'Title'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _text,
              enabled: !_busy,
              onChanged: (_) => setState(() => _edited = true),
              minLines: 12,
              maxLines: null,
              decoration: const InputDecoration(
                labelText: 'Transcript',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
            if (widget.item.summary != null &&
                _text.text.trim() == widget.item.text)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: SelectableText(widget.item.summary!),
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: const Text('Save changes'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _title.dispose();
    _text.dispose();
    super.dispose();
  }
}
