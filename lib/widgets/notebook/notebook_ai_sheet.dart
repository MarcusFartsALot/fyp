import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../services/notebook_audio_player.dart';
import '../../theme/app_theme.dart';
import '../common/jm_surface_card.dart';
import '../../services/notebook_audio_storage.dart';
import '../../services/qwen_notes_service.dart';
import '../../data/ai_notes.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../data/notebook_audio_recording.dart';
import 'notebook_tool_sheets.dart';

typedef NotebookNoteSource = ({String title, String text});

class NotebookAiSheet extends StatefulWidget {
  const NotebookAiSheet({
    super.key,
    required this.notebookId,
    required this.pageText,
    this.store,
    this.generateNotes,
    this.onGenerated,
    this.player,
    this.selectOnly = false,
  });
  final String notebookId;
  final List<NotebookNoteSource> pageText;
  final NotebookAudioStore? store;
  final Future<String> Function(String)? generateNotes;
  final Future<void> Function(String notes, List<NotebookAudioRecording> clips)?
  onGenerated;
  final NotebookAudioPlayerController? player;
  final bool selectOnly;

  @override
  State<NotebookAiSheet> createState() => _NotebookAiSheetState();
}

class _NotebookAiSheetState extends State<NotebookAiSheet> {
  final selected = <int>[];
  NotebookAudioPlayerController? _player;
  bool _previewBusy = false;
  String? _previewError;
  late List<NotebookNoteSource> sources = [...widget.pageText];
  bool loading = true;
  bool busy = false;
  String? error;
  String? notes;
  final recordings = <int, NotebookAudioRecording>{};

  @override
  void initState() {
    super.initState();
    _player = widget.player;
    loadClips();
  }

  @override
  void dispose() {
    if (widget.player == null) {
      unawaited(_player?.dispose());
    } else {
      unawaited(_player?.stop());
    }
    super.dispose();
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
    if (busy || _previewBusy || selected.isEmpty) return;
    final input = [for (final i in selected) sources[i].text].join('\n\n');
    if (input.length > 120000) {
      setState(() => error = 'Choose fewer recordings for this note');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await _player?.stop();
      if (!mounted) return;
      if (widget.selectOnly) {
        Navigator.pop(context, input);
        return;
      }
      notes ??=
          widget.generateNotes != null
              ? await widget.generateNotes!(input)
              : (await summarizeTranscript(
                documentId: widget.notebookId,
                title: 'Study notes',
                text: input,
                userId: Supabase.instance.client.auth.currentUser?.id ?? '',
                session: () {
                  final session = Supabase.instance.client.auth.currentSession;
                  return session == null
                      ? null
                      : AiNotesSession(session.user.id, session.accessToken);
                },
              )).markdown;
      if (!mounted) return;
      if (notes!.trim().isEmpty) {
        notes = null;
        throw const FormatException(
          'No summarized notes were returned. Please try again.',
        );
      }
      await widget.onGenerated?.call(notes!, [
        for (final i in selected)
          if (recordings[i] != null) recordings[i]!,
      ]);
      if (mounted) Navigator.pop(context, notes);
    } catch (e) {
      if (mounted) {
        setState(
          () =>
              error =
                  e is AiNotesException
                      ? e.message
                      : e is FormatException
                      ? e.message
                      : notes != null
                      ? 'Could not save your summarized notes. Please try again.'
                      : 'Could not create your audio notes\nPlease try again',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _preview(NotebookAudioRecording clip) async {
    if (_previewBusy || busy) return;
    setState(() {
      _previewBusy = true;
      _previewError = null;
    });
    try {
      final player = _player ??= JustAudioNotebookAudioPlayerController();
      if (player.state.value.localPath == clip.localPath &&
          player.state.value.isPlaying) {
        await player.pause();
      } else {
        await player.load(
          localPath: clip.localPath,
          fallbackDuration: clip.duration,
        );
        if (!mounted) return;
        await player.play();
      }
    } on Object {
      if (mounted) {
        setState(() => _previewError = 'Could not play this recording');
      }
    } finally {
      if (mounted) setState(() => _previewBusy = false);
    }
  }

  Future<void> _seek(Duration position) async {
    try {
      await _player?.seek(position);
    } on Object {
      if (mounted) {
        setState(() => _previewError = 'Could not seek in this recording');
      }
    }
  }

  void _select(int index) => setState(() {
    if (!selected.remove(index)) selected.add(index);
    notes = null;
    error = null;
  });

  String _time(Duration value) =>
      '${value.inMinutes.toString().padLeft(2, '0')}:${(value.inSeconds % 60).toString().padLeft(2, '0')}';

  Widget _sourceCard(int index, NotebookAudioPlaybackState playback) {
    final clip = recordings[index];
    final included = selected.contains(index);
    final active = clip != null && playback.localPath == clip.localPath;
    final duration =
        active && playback.duration > Duration.zero
            ? playback.duration
            : clip?.duration ?? Duration.zero;
    return JMSurfaceCard(
      key: ValueKey('ai_audio_source_$index'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      radius: AppRadii.control,
      color: included ? AppColors.primarySoftOf(context) : null,
      borderColor: included ? Theme.of(context).colorScheme.primary : null,
      onTap: busy ? null : () => _select(index),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final compact =
                  constraints.maxWidth < 320 ||
                  MediaQuery.textScalerOf(context).scale(1) > 1.2;
              return Row(
                children: [
                  Checkbox(
                    value: included,
                    onChanged: busy ? null : (_) => _select(index),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  const SizedBox(width: 4),
                  CircleAvatar(
                    radius: compact ? 16 : 21,
                    backgroundColor: Theme.of(
                      context,
                    ).colorScheme.primary.withValues(alpha: .10),
                    child: Icon(
                      Icons.graphic_eq_rounded,
                      size: compact ? 22 : 28,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          sources[index].title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        if (clip != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            DateFormat(
                              'd MMM yyyy · h:mm a',
                            ).format(clip.createdAt.toLocal()),
                            style: Theme.of(
                              context,
                            ).textTheme.bodySmall?.copyWith(
                              color: AppColors.secondaryTextOf(context),
                              fontSize: 11,
                            ),
                          ),
                          if (compact)
                            Text(
                              _time(duration),
                              style: Theme.of(
                                context,
                              ).textTheme.bodySmall?.copyWith(
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                  if (clip != null) ...[
                    if (!compact) ...[
                      Container(
                        height: 30,
                        width: 1,
                        margin: const EdgeInsets.symmetric(horizontal: 8),
                        color: AppColors.strongBorderOf(context),
                      ),
                      Icon(
                        Icons.schedule_rounded,
                        size: 16,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _time(duration),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                    IconButton.outlined(
                      key: ValueKey('ai_audio_preview_${clip.id}'),
                      tooltip:
                          active && playback.isPlaying
                              ? 'Pause ${clip.title}'
                              : 'Preview ${clip.title}',
                      onPressed:
                          busy || _previewBusy ? null : () => _preview(clip),
                      style: IconButton.styleFrom(
                        shape: const CircleBorder(),
                        foregroundColor: Theme.of(context).colorScheme.primary,
                        side: BorderSide(
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        padding: const EdgeInsets.all(4),
                        minimumSize: const Size(32, 32),
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: Icon(
                        active && playback.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
          if (active && duration > Duration.zero)
            Slider(
              label: _time(playback.position),
              value: playback.position.inMilliseconds.toDouble().clamp(
                0,
                duration.inMilliseconds.toDouble(),
              ),
              max: duration.inMilliseconds.toDouble(),
              onChanged:
                  busy || _previewBusy
                      ? null
                      : (value) => _seek(Duration(milliseconds: value.round())),
            ),
        ],
      ),
    );
  }

  Widget _queue(NotebookAudioPlaybackState playback) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (sources.isNotEmpty) ...[
        Row(
          children: [
            Checkbox(
              key: const ValueKey('ai_audio_select_all'),
              tristate: true,
              value:
                  selected.isEmpty
                      ? false
                      : selected.length == sources.length
                      ? true
                      : null,
              onChanged:
                  busy
                      ? null
                      : (_) => setState(() {
                        final allSelected = selected.length == sources.length;
                        selected.clear();
                        if (!allSelected) {
                          selected.addAll(
                            List.generate(sources.length, (index) => index),
                          );
                        }
                        notes = null;
                        error = null;
                      }),
            ),
            Expanded(
              child: Text(
                'Select All',
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            Text(
              '${selected.length} selected',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        for (var i = 0; i < sources.length; i++) _sourceCard(i, playback),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) => NotebookSettingsSheet(
    title: widget.selectOnly ? 'Choose recordings' : 'Audio notes',
    showBackButton: true,
    children: [
      if (loading) const LinearProgressIndicator(),
      if (!loading && sources.isEmpty)
        const Text(
          'Your transcribed recordings will appear here\nAdd one in Recordings & transcripts to get started',
        ),
      if (_player case final player?)
        ValueListenableBuilder<NotebookAudioPlaybackState>(
          valueListenable: player.state,
          builder: (_, playback, __) => _queue(playback),
        )
      else
        _queue(const NotebookAudioPlaybackState()),
      if (_previewError != null)
        Text(_previewError!, style: const TextStyle(color: AppColors.error)),
      const SizedBox(height: 8),
      FilledButton(
        onPressed: busy || _previewBusy || selected.isEmpty ? null : generate,
        child: Text(
          widget.selectOnly
              ? 'Use transcripts'
              : busy
              ? 'Generating…'
              : 'Generate Notes',
        ),
      ),
      if (error != null) Text(error!),
    ],
  );
}
