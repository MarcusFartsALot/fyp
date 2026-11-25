import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/services/notebook_audio_player.dart';
import 'package:just_audio/just_audio.dart' as audio;

void main() {
  late _DelayedSeekPlayer native;
  late JustAudioNotebookAudioPlayerController controller;
  setUp(() async {
    native = _DelayedSeekPlayer();
    controller = JustAudioNotebookAudioPlayerController(player: native);
    await controller.load(localPath: 'first.wav', fallbackDuration: _duration);
  });
  tearDown(() => controller.dispose());

  test(
    'seek completion preserves play and pause events during buffering',
    () async {
      final firstSeek = controller.seek(const Duration(seconds: 12));
      await controller.play();
      native.requests.single.complete();
      await firstSeek;
      expect(controller.state.value.isPlaying, isTrue);
      expect(controller.state.value.isLoading, isTrue);

      final secondSeek = controller.seek(const Duration(seconds: 3));
      await controller.pause();
      native.requests.last.complete();
      await secondSeek;
      expect(controller.state.value.isPlaying, isFalse);
      expect(controller.state.value.position, const Duration(seconds: 3));
    },
  );

  test('older seeks cannot overwrite a newer position or a new clip', () async {
    final older = controller.seek(const Duration(seconds: 3));
    final newer = controller.seek(const Duration(seconds: 12));
    native.requests.last.complete();
    await newer;
    native.requests.first.complete();
    await older;
    expect(controller.state.value.position, const Duration(seconds: 12));

    final pending = controller.seek(const Duration(seconds: 9));
    await controller.stop();
    await controller.load(localPath: 'second.wav', fallbackDuration: _duration);
    native.requests.last.complete();
    await pending;
    expect(controller.state.value.localPath, 'second.wav');
    expect(controller.state.value.position, Duration.zero);
  });
}

const _duration = Duration(seconds: 20);

class _DelayedSeekPlayer extends Fake implements audio.AudioPlayer {
  final _positions = StreamController<Duration>.broadcast(sync: true);
  final _states = StreamController<audio.PlayerState>.broadcast(sync: true);
  final requests = <Completer<void>>[];

  @override
  Stream<Duration> get positionStream => _positions.stream;

  @override
  Stream<audio.PlayerState> get playerStateStream => _states.stream;

  @override
  Stream<Duration?> get durationStream => const Stream.empty();

  @override
  Stream<audio.PlayerException> get errorStream => const Stream.empty();

  @override
  Future<Duration?> setFilePath(
    String path, {
    Duration? initialPosition,
    bool preload = true,
    dynamic tag,
  }) async => _duration;

  @override
  Future<void> seek(Duration? position, {int? index}) {
    _positions.add(position!);
    final request = Completer<void>();
    requests.add(request);
    return request.future;
  }

  @override
  Future<void> play() async {
    _states.add(audio.PlayerState(true, audio.ProcessingState.buffering));
  }

  @override
  Future<void> pause() async {
    _states.add(audio.PlayerState(false, audio.ProcessingState.ready));
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {
    await _positions.close();
    await _states.close();
  }
}
