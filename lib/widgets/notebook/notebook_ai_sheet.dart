import 'package:flutter/material.dart';
import '../../services/notebook_audio_storage.dart';
import '../../services/notebook_notes_service.dart';
import '../../data/notebook_audio_recording.dart';
import 'notebook_tool_sheets.dart';

typedef NotebookNoteSource = ({String title, String text});

class NotebookAiSheet extends StatefulWidget {
  const NotebookAiSheet({
    super.key,
    required this.notebookId,
    required this.pageText,
    this.store,
    this.generateNotes = generateNotebookNotes,
    this.onAcceptedSources,
  });
  final String notebookId;
  final List<NotebookNoteSource> pageText;
  final NotebookAudioStore? store;
  final Future<String> Function(String) generateNotes;
  final void Function(List<NotebookAudioRecording>)? onAcceptedSources;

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
  final recordings = <int, NotebookAudioRecording>{};

  @override
  void initState() {
    super.initState();
    loadClips();
  }

  Future<void> loadClips() async {
    try {
      final clips = await (widget.store ?? LocalNotebookAudioStore()).load(
        widget.notebookId,
      );
      if (!mounted) return;
      for (final clip in clips.where((clip) => clip.hasTranscript)) {
        recordings[sources.length + recordings.length] = clip;
      }
      sources.addAll(
        clips
            .where((clip) => clip.hasTranscript)
            .map((clip) => (title: clip.title, text: clip.transcript!.trim())),
      );
    } catch (_) {
      error = 'Could not load your recordings\nClose this panel and try again';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> generate() async {
    if (busy || selected.isEmpty) return;
    final input = [
      for (var i = 0; i < sources.length; i++)
        if (selected.contains(i)) sources[i].text,
    ].join('\n\n');
    if (input.length > 120000) {
      setState(() => error = 'Choose fewer recordings for this note');
      return;
    }
    setState(() {
      busy = true;
      error = null;
      notes = null;
    });
    try {
      final result = await widget.generateNotes(input);
      if (mounted) setState(() => notes = result);
    } catch (e) {
      if (mounted) {
        setState(
          () =>
              error =
                  e is FormatException
                      ? e.message
                      : 'Could not create your audio notes\nPlease try again',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => NotebookSettingsSheet(
    title: 'Audio notes',
    children: [
      if (loading) const LinearProgressIndicator(),
      if (!loading && sources.isEmpty)
        const Text(
          'Your transcribed recordings will appear here\nAdd one in Recordings & transcripts to get started',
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
          onPressed: () {
            widget.onAcceptedSources?.call([
              for (var i = 0; i < sources.length; i++)
                if (selected.contains(i) && recordings[i] != null)
                  recordings[i]!,
            ]);
            Navigator.pop(context, notes);
          },
          child: const Text('Add notes to page'),
        ),
      ],
    ],
  );
}
