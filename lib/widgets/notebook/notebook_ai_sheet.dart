import 'package:flutter/material.dart';
import '../../services/notebook_audio_storage.dart';
import '../../services/notebook_notes_service.dart';
import 'notebook_tool_sheets.dart';

typedef NotebookNoteSource = ({String title, String text});

class NotebookAiSheet extends StatefulWidget {
  const NotebookAiSheet({
    super.key,
    required this.notebookId,
    required this.pageText,
  });
  final String notebookId;
  final List<NotebookNoteSource> pageText;

  @override
  State<NotebookAiSheet> createState() => _NotebookAiSheetState();
}

class _NotebookAiSheetState extends State<NotebookAiSheet> {
  final selected = <int>{};
  late List<NotebookNoteSource> sources = [...widget.pageText];
  bool loading = true;
  bool busy = false;
  String? error;
  String? notes;

  @override
  void initState() {
    super.initState();
    loadClips();
  }

  Future<void> loadClips() async {
    try {
      final clips = await LocalNotebookAudioStore().load(widget.notebookId);
      if (!mounted) return;
      sources.addAll(
        clips
            .where((clip) => clip.hasTranscript)
            .map((clip) => (title: clip.title, text: clip.transcript!.trim())),
      );
    } catch (_) {
      error = 'Could not load the audio clips. Reopen Ask AI to retry.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> generate() async {
    final input = [
      for (var i = 0; i < sources.length; i++)
        if (selected.contains(i)) sources[i].text,
    ].join('\n\n');
    if (input.length > 120000) {
      setState(() => error = 'Select fewer sources (120,000 character limit).');
      return;
    }
    setState(() {
      busy = true;
      error = null;
      notes = null;
    });
    try {
      final result = await generateNotebookNotes(input);
      if (mounted) setState(() => notes = result);
    } catch (e) {
      if (mounted) {
        setState(
          () =>
              error =
                  e is FormatException
                      ? e.message
                      : 'Could not reach BART. Check your sign-in, Tailscale connection and computer, then retry.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => NotebookSettingsSheet(
    title: 'Ask AI',
    children: [
      if (loading) const LinearProgressIndicator(),
      if (!loading && sources.isEmpty)
        const Text(
          'Transcribe an audio clip or extract image text in this notebook first.',
        ),
      for (var i = 0; i < sources.length; i++)
        CheckboxListTile(
          value: selected.contains(i),
          title: Text(sources[i].title),
          subtitle: Text(
            sources[i].text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          onChanged:
              busy
                  ? null
                  : (v) => setState(() {
                    if (v == true) {
                      selected.add(i);
                    } else {
                      selected.remove(i);
                    }
                    notes = null;
                    error = null;
                  }),
        ),
      FilledButton(
        onPressed: busy || selected.isEmpty ? null : generate,
        child: Text(busy ? 'Generating…' : 'Generate Notes'),
      ),
      if (error != null) Text(error!),
      if (notes != null) ...[
        SelectableText(notes!),
        TextButton(
          onPressed: () => Navigator.pop(context, notes),
          child: const Text('Add notes to page'),
        ),
      ],
    ],
  );
}
