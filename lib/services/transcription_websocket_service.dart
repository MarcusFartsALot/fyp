import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../config/transcription_config.dart';
import 'audio_transcription_service.dart';

typedef TranscriptEvent = Map<String, dynamic>;

abstract interface class LiveTranscriptionConnection {
  Stream<TranscriptEvent> get events;
  Future<void> connect(TranscriptionConfig config, String language);
  void addAudio(Uint8List bytes);
  Future<void> stop();
  Future<void> close();
}

class TranscriptionWebSocketService implements LiveTranscriptionConnection {
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  // Deliver completed text before stop() resolves and its caller cleans up.
  final _events = StreamController<TranscriptEvent>.broadcast(sync: true);
  Completer<void>? _ready;
  Completer<void>? _completed;
  Timer? _heartbeat;
  bool _closed = false;
  bool _stopping = false;
  int _sentBytes = 0;
  int _acknowledgedBytes = 0;
  @override
  Stream<TranscriptEvent> get events => _events.stream;

  @override
  Future<void> connect(TranscriptionConfig config, String language) async {
    _ready = Completer<void>();
    // Attach error observers immediately, including errors before stop().
    _completed = Completer<void>();
    unawaited(_ready!.future.catchError((Object _) {}));
    unawaited(_completed!.future.catchError((Object _) {}));
    try {
      _channel = IOWebSocketChannel.connect(
        config.websocketUri,
        headers: config.headers,
        connectTimeout: const Duration(seconds: 10),
        pingInterval: const Duration(seconds: 10),
      );
      await _channel!.ready.timeout(const Duration(seconds: 12));
      if (_closed) {
        await _channel!.sink.close();
        return;
      }
      _subscription = _channel!.stream.listen(
        _receive,
        onError:
            (Object _) =>
                _fail('Connection lost. Check Wi-Fi and the computer server.'),
        onDone: () {
          if (!_closed && !(_completed?.isCompleted ?? false)) {
            _fail(
              'The server disconnected before finishing. The visible text can still be saved.',
            );
          }
        },
      );
      _channel!.sink.add(
        jsonEncode({
          'type': 'start',
          'sample_rate': 16000,
          'channels': 1,
          'format': 'pcm_s16le',
          'language': language,
        }),
      );
      await _ready!.future.timeout(const Duration(seconds: 15));
      _heartbeat = Timer.periodic(const Duration(seconds: 20), (_) {
        if (!_closed && !_stopping) _channel?.sink.add('{"type":"ping"}');
      });
    } catch (error) {
      await close();
      if (error is AudioTranscriptionException || error is FormatException) {
        rethrow;
      }
      throw const AudioTranscriptionException(
        'Cannot reach Whisper. Start whisper/run.ps1, check the computer IP, Wi-Fi and firewall.',
      );
    }
  }

  void _receive(dynamic raw) {
    try {
      if (raw is! String) throw const FormatException();
      final event = jsonDecode(raw) as Map<String, dynamic>;
      switch (event['type']) {
        case 'ready':
          if (!_ready!.isCompleted) _ready!.complete();
        case 'error':
          _fail(event['message'] as String? ?? 'Transcription failed.');
          return;
        case 'metrics':
          _acknowledgedBytes =
              ((event['audio_seconds'] as num) * 32000).round();
        case 'completed':
          if (!_completed!.isCompleted) _completed!.complete();
      }
      if (!_closed) _events.add(event);
    } catch (_) {
      _fail('The server sent an invalid transcript response.');
    }
  }

  void _fail(String message) {
    if (_closed) return;
    final error = AudioTranscriptionException(message);
    if (!(_ready?.isCompleted ?? true)) _ready!.completeError(error);
    if (!(_completed?.isCompleted ?? true)) _completed!.completeError(error);
    _events.addError(error);
  }

  @override
  void addAudio(Uint8List bytes) {
    if (_closed || _stopping) return;
    // Bound outstanding transport audio as well as the backend queue.
    if (_sentBytes - _acknowledgedBytes + bytes.length > 32000 * 20) {
      throw const AudioTranscriptionException(
        'Whisper is falling behind. Stop and retry with a smaller model.',
      );
    }
    if (bytes.length.isOdd) {
      throw const AudioTranscriptionException('Incomplete PCM16 frame.');
    }
    for (var offset = 0; offset < bytes.length; offset += 16000) {
      final end = (offset + 16000).clamp(0, bytes.length);
      _channel!.sink.add(Uint8List.sublistView(bytes, offset, end));
    }
    _sentBytes += bytes.length;
  }

  @override
  Future<void> stop() async {
    if (_closed) {
      throw const AudioTranscriptionException('Connection already closed.');
    }
    if (!_stopping) {
      _stopping = true;
      _channel!.sink.add('{"type":"stop"}');
    }
    await _completed!.future.timeout(
      const Duration(seconds: 90),
      onTimeout: () {
        throw const AudioTranscriptionException(
          'Final transcription timed out. You can save the visible text.',
        );
      },
    );
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _heartbeat?.cancel();
    await _subscription?.cancel();
    await _channel?.sink.close();
    await _events.close();
  }
}

class TranscriptionServerApi {
  TranscriptionServerApi({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 100),
            ),
          );
  final Dio _dio;

  Future<Map<String, dynamic>> health(TranscriptionConfig config) async {
    final response = await _dio.getUri<Map<String, dynamic>>(
      config.endpoint('/health'),
      options: Options(headers: config.headers),
    );
    return response.data!;
  }

  Future<String> summarize(TranscriptionConfig config, String text) async {
    final response = await _dio.postUri<Map<String, dynamic>>(
      config.endpoint('/summarize'),
      data: {'text': text},
      options: Options(headers: config.headers),
    );
    return response.data!['summary'] as String;
  }

  void dispose() => _dio.close(force: true);
}
