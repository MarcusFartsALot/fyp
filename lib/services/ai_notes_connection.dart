import 'dart:async';
import 'package:flutter/foundation.dart';
import '../data/ai_notes.dart';
import 'ai_notes_client.dart';

/// Probe approved hosts before posting any work. A chosen client owns the entire
/// job; polling and retries never move that job to another machine.
class AiNotesConnection {
  AiNotesConnection({
    required this.createClient,
    this.probeTimeout = const Duration(seconds: 12),
  });
  final AiNotesClient Function(Uri) createClient;
  final Duration probeTimeout;
  final _clients = <AiNotesClient>[];
  Completer<AiNotesClient>? _pending;
  AiNotesClient? _winner;
  bool _closed = false;

  Future<AiNotesClient> connect(List<Uri> endpoints) {
    if (_closed) return Future.error(const AiNotesCancelled());
    if (_pending != null) return _pending!.future;
    final pending = _pending = Completer<AiNotesClient>();
    if (endpoints.isEmpty) {
      pending.completeError(
        const AiNotesException(
          'AI notes isn’t set up in this app version\nContact the app team',
        ),
      );
      return pending.future;
    }
    var remaining = endpoints.length;
    AiNotesConnectionException? serviceFailure;
    for (final endpoint in endpoints) {
      unawaited(() async {
        AiNotesClient? client;
        try {
          client = createClient(endpoint);
          _clients.add(client);
          await client.checkConnection().timeout(probeTimeout);
          if (_closed || pending.isCompleted) return;
          _winner = client;
          pending.complete(client);
          for (final other in _clients) {
            if (!identical(other, client)) unawaited(_release(other));
          }
        } catch (error) {
          if (error is AiNotesConnectionException) serviceFailure ??= error;
          if (kDebugMode && !pending.isCompleted) {
            debugPrint(
              'AI notes probe for ${endpoint.host}: ${error.runtimeType}',
            );
          }
        } finally {
          if (client != null && !identical(client, _winner)) {
            await _release(client);
          }
          remaining--;
          if (remaining == 0 && !pending.isCompleted) {
            pending.completeError(
              serviceFailure ??
                  const AiNotesException(
                    'Could not reach AI notes\nCheck your connection and try again',
                  ),
            );
          }
        }
      }());
    }
    return pending.future;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final pending = _pending;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(const AiNotesCancelled());
    }
    await Future.wait(_clients.map(_release));
  }

  Future<void> _release(AiNotesClient client) async {
    try {
      await client.close();
    } catch (_) {
      // Closing cannot block navigation.
    }
  }
}
