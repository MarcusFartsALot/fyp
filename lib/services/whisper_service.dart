// lib/services/whisper_service.dart
// Uses OpenAI Whisper API (whisper-1) for speech-to-text transcription.
// minSdk 26 is required for the audio recording APIs used upstream.

import 'dart:io';
import 'package:dio/dio.dart';
import '../config/app_config.dart';

class WhisperService {
  static final WhisperService _instance = WhisperService._internal();
  factory WhisperService() => _instance;
  WhisperService._internal();

  final Dio _dio = Dio(BaseOptions(
    baseUrl: AppConfig.openAiBaseUrl,
    headers: {
      'Authorization': 'Bearer ${AppConfig.openAiApiKey}',
    },
    connectTimeout: const Duration(seconds: 30),
    receiveTimeout: const Duration(seconds: 120),
  ));

  /// Transcribes an audio file using OpenAI Whisper API.
  /// Returns the full transcription text.
  Future<TranscriptionResult> transcribe({
    required File audioFile,
    String language = 'en',
    String? prompt,
  }) async {
    try {
      final formData = FormData.fromMap({
        'file': await MultipartFile.fromFile(
          audioFile.path,
          filename: 'audio.m4a',
          contentType: DioMediaType('audio', 'm4a'),
        ),
        'model': AppConfig.whisperModel,
        'language': language,
        'response_format': 'verbose_json',
        if (prompt != null) 'prompt': prompt,
      });

      final response = await _dio.post(
        '/audio/transcriptions',
        data: formData,
      );

      if (response.statusCode == 200) {
        final data = response.data as Map<String, dynamic>;
        return TranscriptionResult(
          text: data['text'] as String,
          language: data['language'] as String? ?? language,
          duration: (data['duration'] as num?)?.toDouble(),
          segments: _parseSegments(data['segments']),
        );
      } else {
        throw WhisperException(
          'Transcription failed with status ${response.statusCode}',
        );
      }
    } on DioException catch (e) {
      if (e.type == DioExceptionType.connectionTimeout) {
        throw WhisperException('Connection timed out. Check your internet connection.');
      } else if (e.response?.statusCode == 401) {
        throw WhisperException('Invalid API key. Please check your OpenAI API key.');
      } else if (e.response?.statusCode == 429) {
        throw WhisperException('Rate limit exceeded. Please try again in a moment.');
      }
      throw WhisperException('Transcription error: ${e.message}');
    }
  }

  List<TranscriptionSegment> _parseSegments(dynamic segments) {
    if (segments == null) return [];
    return (segments as List).map((s) {
      final seg = s as Map<String, dynamic>;
      return TranscriptionSegment(
        id: seg['id'] as int,
        start: (seg['start'] as num).toDouble(),
        end: (seg['end'] as num).toDouble(),
        text: seg['text'] as String,
      );
    }).toList();
  }

  /// Creates a timestamped transcript string for display.
  String formatTranscriptWithTimestamps(TranscriptionResult result) {
    if (result.segments.isEmpty) return result.text;

    final buffer = StringBuffer();
    for (final seg in result.segments) {
      final startTime = _formatDuration(seg.start);
      buffer.writeln('[$startTime] ${seg.text.trim()}');
    }
    return buffer.toString().trim();
  }

  String _formatDuration(double seconds) {
    final d = Duration(seconds: seconds.round());
    final mm = d.inMinutes.toString().padLeft(2, '0');
    final ss = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }
}

// ── Models ────────────────────────────────────────────────────────────────

class TranscriptionResult {
  final String text;
  final String language;
  final double? duration;
  final List<TranscriptionSegment> segments;

  const TranscriptionResult({
    required this.text,
    required this.language,
    this.duration,
    this.segments = const [],
  });
}

class TranscriptionSegment {
  final int id;
  final double start;
  final double end;
  final String text;

  const TranscriptionSegment({
    required this.id,
    required this.start,
    required this.end,
    required this.text,
  });
}

class WhisperException implements Exception {
  final String message;
  const WhisperException(this.message);

  @override
  String toString() => 'WhisperException: $message';
}