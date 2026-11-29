import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../config/ai_notes_config.dart';
import '../data/ai_notes.dart';

/// Split text into API-sized parts while preserving source order.
List<String> prepareAiSourceTexts(Iterable<String> sources) {
  const partLimit = 40000;
  const totalLimit = 180000;
  final parts = <String>[];
  var total = 0;
  final whitespace = RegExp(r'\s');
  for (final raw in sources) {
    final text = raw.trim();
    if (text.isEmpty) {
      throw const AiNotesException('A selected source has no readable text.');
    }
    total += text.length;
    if (total > totalLimit) {
      throw const AiNotesException(
        'Too much source material. Choose fewer images or recordings.',
      );
    }
    for (var offset = 0; offset < text.length;) {
      var end = (offset + partLimit).clamp(0, text.length);
      if (end < text.length) {
        final boundary = text.lastIndexOf(whitespace, end - 1);
        if (boundary >= end - 1024) {
          end = boundary + 1;
        } else if (text.codeUnitAt(end) >= 0xdc00 &&
            text.codeUnitAt(end) <= 0xdfff) {
          end--;
        }
      }
      final part = text.substring(offset, end);
      if (part.trim().isNotEmpty) parts.add(part);
      offset = end;
    }
    if (parts.length > AiNotesConfig.maxImages) {
      throw const AiNotesException(
        'Too many source sections. Choose fewer images or recordings.',
      );
    }
  }
  if (parts.isEmpty) {
    throw const AiNotesException(
      'Choose an image or recording with readable text.',
    );
  }
  return parts;
}

/// REST jobs separate model execution from short, cancellable HTTP requests.
class AiNotesClient {
  AiNotesClient({
    required Uri endpoint,
    required this.ownerId,
    required this.session,
    Dio? dio,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               baseUrl: endpoint.toString(),
               connectTimeout: const Duration(seconds: 12),
               receiveTimeout: const Duration(seconds: 25),
               followRedirects: false,
             ),
           );
  final String ownerId;
  final AiNotesSession? Function() session;
  final Dio _dio;
  final _cancel = CancelToken();
  String? jobId;
  String _requestId = const Uuid().v4();
  bool _closed = false;
  bool _posted = false;
  bool _retriedBriefSource = false;

  Options get _options {
    final identity = session();
    if (identity == null ||
        identity.userId != ownerId ||
        identity.accessToken.isEmpty) {
      throw const AiNotesException(
        'Your account changed\nReopen AI study notes to continue',
      );
    }
    return Options(
      headers: {'Authorization': 'Bearer ${identity.accessToken}'},
    );
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    String method = 'GET',
    Object? data,
  }) async {
    if (_closed || _cancel.isCancelled) throw const AiNotesCancelled();
    try {
      final response = await _dio.request<Object?>(
        path,
        data: data,
        options: _options.copyWith(method: method),
        cancelToken: _cancel,
      );
      if (_closed || _cancel.isCancelled) throw const AiNotesCancelled();
      _options; // Reject responses received after an account change.
      if (response.data is! Map) {
        throw const AiNotesException(
          'Could not read your notes\nPlease try again',
        );
      }
      return Map<String, dynamic>.from(response.data! as Map);
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) throw const AiNotesCancelled();
      final status = e.response?.statusCode;
      if (kDebugMode) {
        debugPrint('AI notes $method: ${status ?? e.type.name}');
      }
      final data = e.response?.data;
      final detail = data is Map ? data['detail'] : null;
      final code = detail is Map ? detail['code'] : null;
      if (status == 404 && path.startsWith('v1/jobs/')) {
        jobId = null;
        _requestId = const Uuid().v4();
        throw const AiNotesException(
          'This request has expired\nCreate your notes again',
        );
      }
      if (status == 401 || code == 'sign_in_required') {
        throw const AiNotesConnectionException(
          'Sign in again to create your notes',
        );
      }
      if (code == 'account_check_unavailable') {
        throw const AiNotesConnectionException(
          'Could not confirm your sign-in\nPlease try again shortly',
        );
      }
      if (code != 'server_busy' &&
          (status == 502 || status == 503 || status == 504)) {
        throw const AiNotesConnectionException(
          'The AI service is temporarily unavailable\nPlease try again shortly',
        );
      }
      throw AiNotesException(switch (code) {
        'server_busy' => 'AI notes is busy right now\nPlease try again shortly',
        'invalid_sources' => 'Try a smaller set of sources with readable text',
        'request_cancelled' => 'This request was cancelled',
        _ when status == null =>
          'Could not reach AI notes\nCheck your connection and try again',
        _ => 'Could not create your notes\nPlease try again',
      });
    }
  }

  Future<void> checkConnection() async {
    final response = await _request('v1/health');
    if (response['service'] != 'jm-notes-summarizer' ||
        response['version'] != 1) {
      throw const AiNotesConnectionException(
        'The AI service needs an update\nPlease try again later',
      );
    }
  }

  Future<AiNotesResult> summarize({
    required String documentId,
    required List<String> sources,
  }) async {
    final parts = prepareAiSourceTexts(sources);
    if (parts.length == 1 &&
        RegExp(r'^[\p{L}\p{M}]+$', unicode: true).hasMatch(parts.single)) {
      throw const AiNotesInsufficientSource();
    }
    Map<String, dynamic> status;
    if (jobId == null) {
      final payload = {
        'document_id': documentId,
        'request_id': _requestId,
        // The document name is metadata, not a topic hint for the model.
        if (_retriedBriefSource)
          'title': 'Summarize the facts explicitly stated in this brief source',
        'sources': [
          for (var i = 0; i < parts.length; i++)
            {'image_index': i + 1, 'text': parts[i]},
        ],
      };
      // Retrying after a lost response keeps this ID and cannot create a second job.
      _posted = true;
      status = await _request('v1/jobs', method: 'POST', data: payload);
      final id = status['job_id'];
      if (id is! String ||
          !Uuid.isValidUUID(fromString: id) ||
          status['document_id'] != documentId) {
        throw const AiNotesException(
          'Could not start your notes\nPlease try again',
        );
      }
      jobId = id;
    } else {
      status = await _request('v1/jobs/$jobId');
    }
    final deadline = DateTime.now().add(const Duration(minutes: 25));
    while (true) {
      if (_closed || _cancel.isCancelled) throw const AiNotesCancelled();
      _options; // Check ownership again before accepting a late result.
      if (status['job_id'] != jobId || status['document_id'] != documentId) {
        throw const AiNotesException(
          'The result does not belong to this document',
        );
      }
      if (status['status'] == 'completed') {
        final result = status['result'];
        if (result is! Map ||
            result['job_id'] != jobId ||
            result['document_id'] != documentId ||
            result['source_count'] != parts.length ||
            result['markdown'] is! String ||
            (result['markdown'] as String).trim().isEmpty ||
            (result['markdown'] as String).length > 240000) {
          throw const AiNotesException(
            'The generated notes could not be verified for this request',
          );
        }
        final notes = AiNotesResult(
          jobId: jobId!,
          documentId: documentId,
          markdown: result['markdown'] as String,
          sourceCount: sources.length,
          modelUsed: result['model_used'] as String?,
          promptVersion: result['prompt_version'] as String?,
        );
        if (result['insufficient_evidence'] == true || notes.needsMoreSource) {
          // Some hosts reject short factual paragraphs on the first pass.
          // Try once with a fixed hint and the exact same source text.
          if (!_retriedBriefSource &&
              parts.length == 1 &&
              RegExp(r'[.!?](?:\s|$)').allMatches(parts.single).length >= 2) {
            _retriedBriefSource = true;
            jobId = null;
            _requestId = const Uuid().v4();
            return summarize(documentId: documentId, sources: sources);
          }
          throw const AiNotesInsufficientSource();
        }
        return notes;
      }
      final jobStatus = status['status'];
      if (jobStatus == 'failed' || jobStatus == 'cancelled') {
        jobId = null;
        _requestId = const Uuid().v4();
        throw AiNotesException(
          jobStatus == 'cancelled'
              ? 'The study note request was cancelled.'
              : 'The AI service could not finish your note. Please try again.',
        );
      }
      if (DateTime.now().isAfter(deadline)) {
        throw const AiNotesException(
          'Your note is taking longer than expected. Check again in a moment.',
        );
      }
      await Future<void>.delayed(const Duration(seconds: 2));
      status = await _request('v1/jobs/$jobId');
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _cancel.cancel();
    try {
      if (jobId != null || _posted) {
        await _dio
            .delete<void>(
              jobId != null ? 'v1/jobs/$jobId' : 'v1/requests/$_requestId',
              options: _options,
            )
            .timeout(const Duration(seconds: 4));
      }
    } catch (_) {
      // The PC also expires abandoned jobs. A closing screen never accepts a result.
    } finally {
      _dio.close(force: true);
    }
  }
}
