// lib/services/connectivity_service.dart
//
// Tracks whether the device currently has any network connection and
// broadcasts changes so repositories can trigger a sync the moment the user
// comes back online.
//
// Add to pubspec.yaml:
//   connectivity_plus: ^6.0.0

import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';

class ConnectivityService {
  ConnectivityService._();
  static final ConnectivityService instance = ConnectivityService._();

  final Connectivity _connectivity = Connectivity();
  final StreamController<bool> _controller =
  StreamController<bool>.broadcast();

  bool _isOnline = true;
  bool _listening = false;

  bool get isOnlineNow => _isOnline;

  Stream<bool> get onStatusChange => _controller.stream;

  /// Actively checks the current connection state (use before a sync
  /// attempt rather than relying on a possibly-stale cached value).
  Future<bool> checkNow() async {
    final results = await _connectivity.checkConnectivity();
    _isOnline = !results.contains(ConnectivityResult.none);
    return _isOnline;
  }

  /// Starts listening for OS-level connectivity changes. Safe to call more
  /// than once — only the first call attaches the listener.
  void startListening() {
    if (_listening) return;
    _listening = true;
    checkNow();
    _connectivity.onConnectivityChanged.listen((results) {
      final online = !results.contains(ConnectivityResult.none);
      if (online != _isOnline) {
        _isOnline = online;
        _controller.add(online);
      }
    });
  }
}