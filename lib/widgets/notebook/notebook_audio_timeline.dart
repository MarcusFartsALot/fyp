import 'package:flutter/material.dart';

/// Previews the scrub position locally and seeks the player when released.
class NotebookAudioTimeline extends StatefulWidget {
  const NotebookAudioTimeline({
    super.key,
    required this.position,
    required this.duration,
    required this.formatTime,
    required this.onSeek,
    this.clipTitle,
  });

  final Duration position;
  final Duration duration;
  final String Function(Duration) formatTime;
  final Future<void> Function(Duration)? onSeek;
  final String? clipTitle;

  @override
  State<NotebookAudioTimeline> createState() => _NotebookAudioTimelineState();
}

class _NotebookAudioTimelineState extends State<NotebookAudioTimeline> {
  Duration? _preview;
  int _gesture = 0;

  Future<void> _finishScrub(double value) async {
    final gesture = _gesture;
    try {
      await widget.onSeek?.call(Duration(milliseconds: value.round()));
    } finally {
      if (mounted && gesture == _gesture) setState(() => _preview = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final maximum = widget.duration.inMilliseconds;
    final shown = _preview ?? widget.position;
    final slider = Slider(
      key: const ValueKey('notebook_audio_seek'),
      value:
          maximum > 0 ? shown.inMilliseconds.clamp(0, maximum).toDouble() : 0,
      max: maximum > 0 ? maximum.toDouble() : 1,
      label: widget.formatTime(shown),
      onChangeStart: (_) => _gesture++,
      onChanged:
          widget.onSeek == null || maximum <= 0
              ? null
              : (value) => setState(
                () => _preview = Duration(milliseconds: value.round()),
              ),
      onChangeEnd: _finishScrub,
    );
    final title = widget.clipTitle;
    if (title == null) return slider;
    return Column(
      children: [
        slider,
        Row(
          children: [
            Text(widget.formatTime(shown)),
            Expanded(
              child: Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(widget.formatTime(widget.duration)),
          ],
        ),
      ],
    );
  }
}
