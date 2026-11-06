/// Serializes media uploads and permanent deletion for the same document.
class CaptureSyncLock {
  static final _pending = <String, Future<void>>{};

  static Future<T> run<T>(String pageId, Future<T> Function() action) async {
    final previous = _pending[pageId] ?? Future<void>.value();
    final next = previous.then((_) => action(), onError: (_) => action());
    final barrier = next.then<void>((_) {}, onError: (Object _) {});
    _pending[pageId] = barrier;
    try {
      return await next;
    } finally {
      if (identical(_pending[pageId], barrier)) _pending.remove(pageId);
    }
  }
}
