import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_notification.dart';

class NotificationService extends ChangeNotifier {
  NotificationService(
    this.userId, {
    required this.watchAnnouncements,
    required this.watchReadIds,
    required this.saveReadIds,
  }) {
    ready = _loadReadIds();
    unawaited(refresh());
  }

  final String userId;
  final Stream<List<AppAnnouncement>> Function() watchAnnouncements;
  final Stream<Set<String>> Function() watchReadIds;
  final Future<void> Function(List<String>) saveReadIds;
  late final Future<void> ready;
  SharedPreferences? _prefs;
  final Set<String> _readIds = {};
  final Set<String> _pendingReadIds = {};
  final Set<String> _serverReadIds = {};
  StreamSubscription<List<AppAnnouncement>>? _subscription;
  StreamSubscription<Set<String>>? _readSubscription;
  Future<void> _writes = Future.value();
  bool _disposed = false;
  int _generation = 0;
  String get _readKey => 'announcement_reads_$userId';

  List<AppAnnouncement> items = const [];
  bool loading = true;
  bool failed = false;

  int get unread => items.where((item) => !_readIds.contains(item.id)).length;

  bool isRead(String id) => _readIds.contains(id);

  Future<void> resume() => failed ? refresh() : _flushReads();

  Future<void> _loadReadIds() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      _readIds.addAll(_prefs!.getStringList(_readKey) ?? const []);
      _pendingReadIds.addAll(_readIds);
    } catch (_) {
      // The announcement feed is available even if local read state is lost.
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> refresh() async {
    final generation = ++_generation;
    await ready;
    final previous = _subscription;
    final previousReads = _readSubscription;
    _subscription = null;
    _readSubscription = null;
    try {
      await Future.wait([
        if (previous != null) previous.cancel(),
        if (previousReads != null) previousReads.cancel(),
      ]);
    } catch (_) {
      // A disconnected channel must not prevent a fresh feed.
    }
    if (_disposed || generation != _generation) return;

    loading = items.isEmpty;
    failed = false;
    notifyListeners();

    void onError(Object error) {
      if (_disposed || generation != _generation) return;
      failed = true;
      loading = false;
      notifyListeners();
    }

    try {
      _subscription = watchAnnouncements().listen((next) {
        if (_disposed || generation != _generation) return;
        items = List.unmodifiable(next);
        loading = false;
        failed = false;
        notifyListeners();
        unawaited(_flushReads());
      }, onError: onError);
      _readSubscription = watchReadIds().listen((ids) {
        if (_disposed || generation != _generation) return;
        _serverReadIds.addAll(ids);
        _pendingReadIds.removeAll(ids);
        _readIds.addAll(ids);
        notifyListeners();
        unawaited(_flushReads());
      }, onError: onError);
    } catch (error) {
      onError(error);
    }
  }

  Future<void> markRead(Iterable<String> ids) async {
    await ready;
    if (_disposed) return;
    final visible = items.map((item) => item.id).toSet();
    final newlyRead = ids.toSet().intersection(visible).difference(_readIds);
    if (newlyRead.isEmpty) return;
    _pendingReadIds.addAll(newlyRead);
    _readIds.addAll(newlyRead);
    notifyListeners();
    await _persistReads();
    await _flushReads();
  }

  Future<void> _persistReads() async {
    try {
      await _prefs?.setStringList(
        _readKey,
        _readIds.intersection(items.map((item) => item.id).toSet()).toList(),
      );
    } catch (_) {
      // Keep the current read state while storage is unavailable.
    }
  }

  Future<void> _flushReads() =>
      _writes = _writes.then((_) async {
        if (_disposed) return;
        final visible = items.map((item) => item.id).toSet();
        final pending = _pendingReadIds
            .intersection(visible)
            .difference(_serverReadIds);
        if (pending.isEmpty) return;
        try {
          await saveReadIds(pending.toList());
          if (_disposed) return;
          _pendingReadIds.removeAll(pending);
          _serverReadIds.addAll(pending);
          await _persistReads();
        } catch (_) {
          // Pending IDs remain cached and retry when the inbox reconnects.
        }
      });

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription?.cancel());
    unawaited(_readSubscription?.cancel());
    super.dispose();
  }
}
