import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_notification.dart';

class NotificationService extends ChangeNotifier {
  NotificationService(this.userId, {required this.watchAnnouncements}) {
    ready = _loadReadIds();
    unawaited(refresh());
  }

  final String userId;
  final Stream<List<AppAnnouncement>> Function() watchAnnouncements;
  late final Future<void> ready;
  SharedPreferences? _prefs;
  Set<String> _readIds = {};
  StreamSubscription<List<AppAnnouncement>>? _subscription;
  bool _disposed = false;
  int _generation = 0;
  String get _readKey => 'announcement_reads_$userId';

  List<AppAnnouncement> items = const [];
  bool loading = true;
  bool failed = false;

  int get unread => items.where((item) => !_readIds.contains(item.id)).length;

  Future<void> _loadReadIds() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      _readIds.addAll(_prefs!.getStringList(_readKey) ?? const []);
    } catch (_) {
      // The announcement feed is available even if local read state is lost.
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> refresh() async {
    final generation = ++_generation;
    final previous = _subscription;
    _subscription = null;
    try {
      await previous?.cancel();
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
      }, onError: onError);
    } catch (error) {
      onError(error);
    }
  }

  Future<void> markRead(Iterable<String> ids) async {
    await ready;
    if (_disposed) return;
    final visible = items.map((item) => item.id).toSet();
    final next = {..._readIds, ...ids}.intersection(visible);
    if (setEquals(_readIds, next)) return;
    _readIds = next;
    notifyListeners();
    try {
      await _prefs?.setStringList(_readKey, next.toList());
    } catch (_) {
      // Keep the read state in memory for this session.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}
