import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

/// Network availability is a hint; cloud requests can still fail on Wi-Fi
/// without internet. Such failures must leave local changes pending.
class ConnectivityService {
  ConnectivityService({Connectivity? connectivity})
    : _connectivity = connectivity ?? Connectivity();
  static final ConnectivityService instance = ConnectivityService();

  final Connectivity _connectivity;
  final StreamController<bool> _controller = StreamController<bool>.broadcast();
  StreamSubscription<List<ConnectivityResult>>? _subscription;
  Future<bool>? _checking;
  int _revision = 0;

  bool _isOnline = false;

  bool get isOnlineNow => _isOnline;

  // Subscribe before replaying the current value, so new screens cannot miss
  // an already-known state or a change during their initial check.
  Stream<bool> get onStatusChange => Stream<bool>.multi((listener) {
    final subscription = _controller.stream.listen(listener.add);
    listener.add(_isOnline);
    listener.onCancel = subscription.cancel;
  });

  /// Actively checks the current connection state (use before a sync
  /// attempt rather than relying on a possibly-stale cached value).
  Future<bool> checkNow() =>
      _checking ??= _check().whenComplete(() {
        _checking = null;
      });

  Future<bool> _check() async {
    final revision = _revision;
    try {
      final results = await _connectivity.checkConnectivity();
      // A newer OS event wins over a slow, stale query.
      if (revision == _revision) _update(results);
    } catch (error) {
      if (revision == _revision) _update(const [ConnectivityResult.none]);
      debugPrint('Network availability check failed: ${error.runtimeType}');
    }
    return _isOnline;
  }

  void _update(List<ConnectivityResult> results) {
    final online = results.any((result) => result != ConnectivityResult.none);
    if (online == _isOnline) return;
    _isOnline = online;
    if (!_controller.isClosed) _controller.add(online);
  }

  /// Starts listening for OS-level connectivity changes. Safe to call more
  /// than once — only the first call attaches the listener.
  void startListening() {
    if (_subscription != null) return;
    _subscription = _connectivity.onConnectivityChanged.listen(
      (results) {
        _revision++;
        _update(results);
      },
      onError: (Object error) {
        _revision++;
        _update(const [ConnectivityResult.none]);
        debugPrint(
          'Network availability listener failed: ${error.runtimeType}',
        );
      },
    );
    unawaited(checkNow());
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    await _controller.close();
  }
}
