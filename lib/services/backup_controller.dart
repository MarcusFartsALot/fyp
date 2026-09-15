import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'google_drive_backup.dart';
import 'library_backup_archive.dart';

class BackupController extends ChangeNotifier with WidgetsBindingObserver {
  BackupController({
    required this.userId,
    required this.drive,
    required this.builder,
    required this.isCurrentUser,
    required this.isOnline,
    Future<SharedPreferences> Function()? preferences,
    this.interval = const Duration(minutes: 2),
  }) : _preferences = preferences ?? SharedPreferences.getInstance;

  final String userId;
  final BackupDrive drive;
  final LibraryBackupBuilder builder;
  final bool Function() isCurrentUser;
  final Future<bool> Function() isOnline;
  final Future<SharedPreferences> Function() _preferences;
  final Duration interval;
  bool automatic = false, busy = false, initialized = false;
  String? email, error, lastBackup, lastFileId;
  String status = '';
  double? progress;
  Timer? _timer;
  CancelToken? _cancel;
  bool _disposed = false;
  int _generation = 0;
  String get _key => 'drive-backup-v1:$userId:';

  Future<void> initialize() async {
    try {
      final prefs = await _preferences();
      if (_disposed) return;
      automatic = prefs.getBool('${_key}automatic') ?? false;
      email = prefs.getString('${_key}email');
      lastBackup = prefs.getString('${_key}lastBackup');
      lastFileId = prefs.getString('${_key}fileId');
      initialized = true;
      WidgetsBinding.instance.addObserver(this);
      _schedule();
    } catch (_) {
      error =
          'Backup settings could not be loaded. Restart the app and try again.';
    }
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _check(int generation) {
    if (_disposed || !isCurrentUser() || generation != _generation) {
      throw const BackupException(
        'Backup cancelled because the account or settings changed.',
      );
    }
  }

  void _schedule() {
    _timer?.cancel();
    if (automatic && !_disposed) {
      _timer = Timer.periodic(interval, (_) {
        final state = WidgetsBinding.instance.lifecycleState;
        if (state == null || state == AppLifecycleState.resumed) {
          unawaited(backup(interactive: false));
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && automatic) {
      _schedule();
    } else if (state != AppLifecycleState.resumed) {
      _timer?.cancel();
    }
  }

  Future<void> connect() async {
    if (busy || !initialized) return;
    busy = true;
    error = null;
    status = 'Connecting Google Drive…';
    _notify();
    final generation = _generation;
    try {
      final authorization = await drive.authorize(userId, interactive: true);
      _check(generation);
      final prefs = await _preferences();
      _check(generation);
      email = authorization.email;
      await prefs.setString('${_key}email', email!);
      status = 'Google Drive connected';
    } catch (e) {
      _handleError(e);
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> setAutomatic(bool enabled) async {
    if (busy || !initialized) return;
    if (enabled) {
      await connect();
      if (error != null || _disposed || !isCurrentUser()) return;
    }
    final prefs = await _preferences();
    if (_disposed || !isCurrentUser()) return;
    automatic = enabled;
    _generation++;
    if (!enabled) _cancel?.cancel();
    await prefs.setBool('${_key}automatic', enabled);
    _schedule();
    _notify();
    if (enabled) unawaited(backup(interactive: false));
  }

  Future<void> backup({required bool interactive}) async {
    if (busy ||
        !initialized ||
        !isCurrentUser() ||
        (!interactive && !automatic)) {
      return;
    }
    busy = true;
    error = null;
    progress = null;
    status = 'Preparing backup…';
    _notify();
    final generation = _generation;
    LibraryBackupArchive? archive;
    _cancel = CancelToken();
    try {
      if (!await isOnline()) {
        throw const BackupException(
          'You are offline. Your documents are saved on this device; backup will retry when online.',
        );
      }
      _check(generation);
      final authorization = await drive.authorize(
        userId,
        interactive: interactive,
      );
      _check(generation);
      final prefs = await _preferences();
      _check(generation);
      archive = await builder.build(
        userId,
        unchangedFingerprint:
            interactive ? null : prefs.getString('${_key}fingerprint'),
      );
      _check(generation);
      if (!interactive &&
          prefs.getString('${_key}fingerprint') == archive.fingerprint) {
        status = 'Backup is up to date';
        return;
      }
      status = 'Uploading ${archive.documentCount} documents…';
      _notify();
      final fileId = await drive.upload(
        userId,
        authorization,
        archive.file,
        automatic: !interactive,
        cancelToken: _cancel!,
        progress: (value) {
          progress = value;
          _notify();
        },
      );
      _check(generation);
      lastFileId = fileId;
      lastBackup = DateTime.now().toUtc().toIso8601String();
      email = authorization.email;
      await prefs.setString('${_key}fingerprint', archive.fingerprint);
      await prefs.setString('${_key}fileId', fileId);
      await prefs.setString('${_key}lastBackup', lastBackup!);
      await prefs.setString('${_key}email', email!);
      status = 'Backup uploaded to Google Drive';
    } catch (e) {
      _handleError(e);
    } finally {
      if (archive != null) {
        try {
          await archive.dispose();
        } catch (_) {
          /* Temporary file cleanup can retry on OS eviction. */
        }
      }
      busy = false;
      progress = null;
      _cancel = null;
      _notify();
    }
  }

  void _handleError(Object e) {
    if (e is GoogleSignInException &&
        e.code == GoogleSignInExceptionCode.canceled) {
      error = 'Google Drive connection cancelled.';
    } else if (e is BackupException) {
      error = e.message;
    } else {
      error =
          'Backup could not finish. Your local documents are safe. Please retry.';
    }
    status = '';
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _timer?.cancel();
    _cancel?.cancel('Account changed or signed out');
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
