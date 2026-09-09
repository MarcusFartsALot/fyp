import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/notebook_element.dart';

typedef NotebookWriter =
    Future<void> Function(String pageId, List<NotebookElement> elements);

/// Serializes local writes and keeps failed or newer edits available for retry.
/// Each queued draft belongs to a page, even after the editor changes pages.
class NotebookSaveCoordinator extends ChangeNotifier {
  NotebookSaveCoordinator({
    required this.write,
    this.delay = const Duration(milliseconds: 500),
  });

  final NotebookWriter write;
  final Duration delay;
  final Map<String, List<NotebookElement>> _pending = {};
  Timer? _timer;
  Future<bool>? _running;
  Object? error;
  bool _disposed = false;

  bool get hasPendingEdits => _pending.isNotEmpty;
  bool get isSaving => _running != null;
  List<NotebookElement>? pendingFor(String pageId) => _pending[pageId];

  void stage(String pageId, List<NotebookElement> elements) {
    _pending[pageId] = List.unmodifiable(
      elements.map((element) => NotebookElement.fromJson(element.toJson())),
    );
    error = null;
    _timer?.cancel();
    _timer = Timer(delay, flush);
    _notify();
  }

  Future<bool> flush() {
    _timer?.cancel();
    if (_running != null) return _running!;
    // Install the future before starting writes, including synchronous fakes.
    final completer = Completer<bool>();
    _running = completer.future;
    _notify();
    unawaited(
      _drain().then((success) {
        _running = null;
        _notify();
        completer.complete(success);
      }),
    );
    return completer.future;
  }

  Future<bool> _drain() async {
    error = null;
    final failed = <String>{};
    while (_pending.keys.any((id) => !failed.contains(id))) {
      final id = _pending.keys.firstWhere((id) => !failed.contains(id));
      final draft = _pending[id]!;
      try {
        await write(id, draft);
        if (identical(_pending[id], draft)) _pending.remove(id);
      } catch (failure) {
        error = failure;
        failed.add(id);
      }
    }
    return _pending.isEmpty;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    // The writer is captured by the editor, so it does not read a disposed ref.
    if (hasPendingEdits) unawaited(flush());
    super.dispose();
  }
}
