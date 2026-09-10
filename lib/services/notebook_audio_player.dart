import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart' as just_audio;

/// Immutable playback state consumed by the Notebook audio UI.
class NotebookAudioPlaybackState {
  const NotebookAudioPlaybackState({
    this.localPath,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.isPlaying = false,
    this.isLoading = false,
    this.isCompleted = false,
    this.errorMessage,
  });

  final String? localPath;
  final Duration position;
  final Duration duration;
  final bool isPlaying;
  final bool isLoading;
  final bool isCompleted;
  final String? errorMessage;

  bool get hasSource => localPath != null;

  NotebookAudioPlaybackState copyWith({
    String? localPath,
    Duration? position,
    Duration? duration,
    bool? isPlaying,
    bool? isLoading,
    bool? isCompleted,
    String? errorMessage,
    bool clearError = false,
  }) => NotebookAudioPlaybackState(
    localPath: localPath ?? this.localPath,
    position: position ?? this.position,
    duration: duration ?? this.duration,
    isPlaying: isPlaying ?? this.isPlaying,
    isLoading: isLoading ?? this.isLoading,
    isCompleted: isCompleted ?? this.isCompleted,
    errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
  );
}

/// Small injectable surface around audio playback so widget tests do not need
/// a platform media player.
abstract interface class NotebookAudioPlayerController {
  ValueListenable<NotebookAudioPlaybackState> get state;

  Future<void> load({
    required String localPath,
    required Duration fallbackDuration,
  });

  Future<void> play();

  Future<void> pause();

  Future<void> seek(Duration position);

  /// Stops playback and releases the currently selected clip.
  Future<void> stop();

  Future<void> dispose();
}

abstract interface class NotebookAudioPlaybackOptions {
  Future<void> setSpeed(double speed);
  Future<void> setVolume(double volume);
}

/// Android-compatible in-app player backed by just_audio.
class JustAudioNotebookAudioPlayerController
    implements NotebookAudioPlayerController, NotebookAudioPlaybackOptions {
  JustAudioNotebookAudioPlayerController({just_audio.AudioPlayer? player})
    : _player = player ?? just_audio.AudioPlayer() {
    _subscriptions.addAll(<StreamSubscription<dynamic>>[
      _player.positionStream.listen(_onPosition),
      _player.durationStream.listen(_onDuration),
      _player.playerStateStream.listen(_onPlayerState),
      _player.errorStream.listen(_onError),
    ]);
  }

  final just_audio.AudioPlayer _player;
  final ValueNotifier<NotebookAudioPlaybackState> _state =
      ValueNotifier<NotebookAudioPlaybackState>(
        const NotebookAudioPlaybackState(),
      );
  final List<StreamSubscription<dynamic>> _subscriptions =
      <StreamSubscription<dynamic>>[];

  String? _loadedPath;
  bool _disposed = false;

  @override
  ValueListenable<NotebookAudioPlaybackState> get state => _state;

  @override
  Future<void> load({
    required String localPath,
    required Duration fallbackDuration,
  }) async {
    _checkNotDisposed();
    if (_loadedPath == localPath &&
        _state.value.hasSource &&
        _state.value.errorMessage == null) {
      return;
    }

    _loadedPath = localPath;
    _state.value = NotebookAudioPlaybackState(
      localPath: localPath,
      duration: fallbackDuration,
      isLoading: true,
    );
    try {
      final detectedDuration = await _player.setFilePath(localPath);
      if (_loadedPath != localPath || _disposed) return;
      _state.value = NotebookAudioPlaybackState(
        localPath: localPath,
        duration: detectedDuration ?? fallbackDuration,
      );
    } on Object catch (error) {
      if (_loadedPath != localPath || _disposed) return;
      _state.value = NotebookAudioPlaybackState(
        localPath: localPath,
        duration: fallbackDuration,
        errorMessage: _safePlaybackError(error),
      );
      rethrow;
    }
  }

  @override
  Future<void> play() async {
    _checkNotDisposed();
    final current = _state.value;
    if (!current.hasSource) {
      throw StateError('Load an audio recording before playing it.');
    }
    if (current.isCompleted ||
        (current.duration > Duration.zero &&
            current.position >= current.duration)) {
      await _player.seek(Duration.zero);
      _publish(
        current.copyWith(
          position: Duration.zero,
          isCompleted: false,
          clearError: true,
        ),
      );
    }
    // just_audio's play future completes when playback is paused, stopped, or
    // reaches the end. Starting it unawaited keeps the UI action responsive.
    unawaited(_player.play());
  }

  @override
  Future<void> setSpeed(double speed) async {
    _checkNotDisposed();
    await _player.setSpeed(speed.clamp(.5, 2));
  }

  @override
  Future<void> setVolume(double volume) async {
    _checkNotDisposed();
    await _player.setVolume(volume.clamp(0, 1));
  }

  @override
  Future<void> pause() async {
    _checkNotDisposed();
    await _player.pause();
  }

  @override
  Future<void> seek(Duration position) async {
    _checkNotDisposed();
    final current = _state.value;
    if (!current.hasSource) return;
    final clamped = _clampDuration(position, current.duration);
    await _player.seek(clamped);
    _publish(
      current.copyWith(
        position: clamped,
        isCompleted:
            current.duration > Duration.zero && clamped >= current.duration,
        clearError: true,
      ),
    );
  }

  @override
  Future<void> stop() async {
    if (_disposed) return;
    _loadedPath = null;
    await _player.stop();
    _publish(const NotebookAudioPlaybackState());
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _loadedPath = null;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _player.dispose();
    _state.dispose();
  }

  void _onPosition(Duration position) {
    final current = _state.value;
    if (_disposed || _loadedPath == null || !current.hasSource) return;
    final clamped = _clampDuration(position, current.duration);
    _publish(
      current.copyWith(
        position: clamped,
        isCompleted:
            current.duration > Duration.zero &&
            clamped >= current.duration &&
            !current.isPlaying,
      ),
    );
  }

  void _onDuration(Duration? duration) {
    final current = _state.value;
    if (_disposed ||
        _loadedPath == null ||
        !current.hasSource ||
        duration == null) {
      return;
    }
    _publish(current.copyWith(duration: duration));
  }

  void _onPlayerState(just_audio.PlayerState playerState) {
    final current = _state.value;
    if (_disposed || _loadedPath == null || !current.hasSource) return;
    final completed =
        playerState.processingState == just_audio.ProcessingState.completed;
    final loading =
        playerState.processingState == just_audio.ProcessingState.loading ||
        playerState.processingState == just_audio.ProcessingState.buffering;
    _publish(
      current.copyWith(
        position:
            completed && current.duration > Duration.zero
                ? current.duration
                : current.position,
        isPlaying: playerState.playing && !completed,
        isLoading: loading,
        isCompleted: completed,
        clearError: true,
      ),
    );
  }

  void _onError(just_audio.PlayerException error) {
    final current = _state.value;
    if (_disposed || _loadedPath == null || !current.hasSource) return;
    _publish(
      current.copyWith(
        isPlaying: false,
        isLoading: false,
        errorMessage: _safePlaybackError(error),
      ),
    );
  }

  void _publish(NotebookAudioPlaybackState value) {
    if (!_disposed) _state.value = value;
  }

  void _checkNotDisposed() {
    if (_disposed) throw StateError('The audio player has been disposed.');
  }
}

Duration _clampDuration(Duration value, Duration maximum) {
  if (value.isNegative) return Duration.zero;
  if (maximum > Duration.zero && value > maximum) return maximum;
  return value;
}

String _safePlaybackError(Object _) =>
    'Could not play this recording inside J&M Notes.';
