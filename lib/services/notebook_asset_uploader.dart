import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Receipts are saved only after Storage confirms upload. A changed file retries.
class NotebookAssetUploader {
  NotebookAssetUploader({
    required this.upload,
    Future<SharedPreferences> Function()? preferences,
  }) : _preferences = preferences ?? SharedPreferences.getInstance;
  final Future<void> Function(String path, File file) upload;
  final Future<SharedPreferences> Function() _preferences;
  final Map<String, Future<void>> _pending = {};

  Future<void> ensureUploaded(String storagePath, File file) async {
    while (_pending.containsKey(storagePath)) {
      await _pending[storagePath];
    }
    final work = _uploadIfChanged(storagePath, file);
    _pending[storagePath] = work;
    try {
      await work;
    } finally {
      _pending.remove(storagePath);
    }
  }

  Future<void> _uploadIfChanged(String storagePath, File file) async {
    final digest = (await sha256.bind(file.openRead()).first).toString();
    final prefs = await _preferences();
    final key = 'notebook-upload-v1:$storagePath';
    if (prefs.getString(key) == digest) return;
    await upload(storagePath, file);
    await prefs.setString(key, digest);
  }
}
