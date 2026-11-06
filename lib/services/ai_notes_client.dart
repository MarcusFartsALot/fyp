import 'dart:async';
import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';
import '../data/ai_notes.dart';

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
      final data = e.response?.data;
      final detail = data is Map ? data['detail'] : null;
      if (e.response?.statusCode == 404) {
        jobId = null;
        throw const AiNotesException(
          'This request has expired\nCreate your notes again',
        );
      }
      if (detail is Map) {
        throw AiNotesException(switch (detail['code']) {
          'server_busy' =>
            'AI notes is busy right now\nPlease try again shortly',
          'sign_in_required' => 'Sign in again to create your notes',
          'account_check_unavailable' =>
            'Could not confirm your sign-in\nPlease try again',
          'invalid_sources' => 'Try a smaller set of clear images',
          'request_cancelled' => 'This request was cancelled',
          _ => 'Could not create your notes\nPlease try again',
        });
      }
      throw const AiNotesException(
        'Could not connect to AI notes\nPlease try again in a moment',
      );
    }
  }

  Future<void> checkConnection() async {
    final response = await _request('v1/health');
    if (response['service'] != 'jm-notes-summarizer' ||
        response['version'] != 1) {
      throw const AiNotesException('Check the service address and try again');
    }
  }

  Future<AiNotesResult> summarize({
    required String documentId,
    required String title,
    required List<String> sources,
    required void Function(AiNotesProgress) onProgress,
  }) async {
    if (sources.isEmpty || sources.length > 20) {
      throw const AiNotesException('Choose between 1 and 20 images');
    }
    Map<String, dynamic> status;
    if (jobId == null) {
      final payload = {
        'document_id': documentId,
        'request_id': _requestId,
        'title': title.length > 140 ? title.substring(0, 140) : title,
        'sources': [
          for (var i = 0; i < sources.length; i++)
            {'image_index': i + 1, 'text': sources[i]},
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
            result['source_count'] != sources.length ||
            result['markdown'] is! String ||
            (result['markdown'] as String).trim().isEmpty ||
            (result['markdown'] as String).length > 240000) {
          throw const AiNotesException(
            'The generated notes could not be verified for this request',
          );
        }
        return AiNotesResult(
          jobId: jobId!,
          documentId: documentId,
          markdown: result['markdown'] as String,
          sourceCount: sources.length,
          modelUsed: result['model_used'] as String?,
          promptVersion: result['prompt_version'] as String?,
        );
      }
      if (status['status'] == 'failed' || status['status'] == 'cancelled') {
        jobId = null;
        _requestId = const Uuid().v4();
        throw const AiNotesException(
          'Could not finish your notes\nTry again with a smaller set of clear images',
        );
      }
      if (DateTime.now().isAfter(deadline)) {
        throw const AiNotesException(
          'This is taking longer than expected\nTry a smaller set of images',
        );
      }
      onProgress(
        AiNotesProgress(
          status['stage'] as String? ?? 'summarizing',
          completed: (status['completed'] as num?)?.toInt() ?? 0,
          total: (status['total'] as num?)?.toInt() ?? 0,
        ),
      );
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
