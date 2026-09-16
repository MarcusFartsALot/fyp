import 'dart:async';
import 'dart:io';
import 'package:supabase_flutter/supabase_flutter.dart'
    show StorageException, AuthException;
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'google_drive_backup.dart';
import 'library_backup_archive.dart';
import 'backup_selection.dart';
import 'backup_pdf_export.dart';
import 'package:flutter/services.dart';

class BackupController extends ChangeNotifier with WidgetsBindingObserver {
  BackupController({
    required this.userId,
    required this.drive,
    required this.builder,
    required this.isCurrentUser,
    required this.isOnline,
    Future<SharedPreferences> Function()? preferences,
    BackupPdfExporter? pdfExporter,
    this.interval = const Duration(minutes: 2),
  }) : _preferences = preferences ?? SharedPreferences.getInstance,
       pdfExporter = pdfExporter ?? BackupPdfExporter();

  final String userId;
  final BackupDrive drive;
  final LibraryBackupBuilder builder;
  final bool Function() isCurrentUser;
  final Future<bool> Function() isOnline;
  final Future<SharedPreferences> Function() _preferences;
  final Duration interval;
  final BackupPdfExporter pdfExporter;
  BackupSelection selection = const BackupSelection();
  BackupFormat format = BackupFormat.archive;
  DriveDestination? destination;
  String? _destinationEmail;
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
      final savedSelection = prefs.getString('${_key}selection');
      if (savedSelection != null) {
        try {
          selection = BackupSelection.decode(savedSelection);
        } catch (_) {
          selection = const BackupSelection(all: false);
        }
      }
      format = BackupFormat.values.firstWhere(
        (f) => f.name == prefs.getString('${_key}format'),
        orElse: () => BackupFormat.archive,
      );
      final folderId = prefs.getString('${_key}folderId');
      _destinationEmail = prefs.getString('${_key}folderEmail');
      if (folderId != null && _destinationEmail != null) {
        destination = DriveDestination(
          folderId,
          prefs.getString('${_key}folderName') ?? 'Selected folder',
          _destinationEmail!,
        );
      }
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

  Future<void> configure({
    BackupSelection? items,
    BackupFormat? fileFormat,
  }) async {
    if (busy || !initialized || !isCurrentUser()) return;
    busy = true;
    status = 'Saving backup choices…';
    _notify();
    final generation = _generation;
    try {
      final prefs = await _preferences();
      _check(generation);
      if (items != null) selection = items;
      if (fileFormat != null) format = fileFormat;
      await prefs.setString('${_key}selection', selection.encode());
      await prefs.setString('${_key}format', format.name);
      await prefs.remove('${_key}fingerprint');
      _generation++;
      error = null;
      status = 'Backup choices saved';
    } catch (e) {
      _handleError(e);
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> chooseDestination() async {
    if (busy || !initialized) return;
    busy = true;
    error = null;
    status = 'Choose a folder in Google Drive…';
    _notify();
    final generation = _generation;
    try {
      final picked = await drive.pickFolder(userId);
      _check(generation);
      if (picked == null) {
        status = 'Folder selection cancelled';
        return;
      }
      final prefs = await _preferences();
      _check(generation);
      destination = picked;
      email = picked.email;
      _destinationEmail = picked.email;
      await prefs.setString('${_key}folderId', picked.id);
      await prefs.setString('${_key}folderName', picked.name);
      await prefs.setString('${_key}folderEmail', picked.email);
      await prefs.setString('${_key}email', picked.email);
      await prefs.remove('${_key}fingerprint');
      status = 'Destination: ${picked.name}';
    } catch (e) {
      _handleError(e);
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> openDrive({bool uploadedFile = false}) async {
    try {
      if (!isCurrentUser()) return;
      await drive.openDrive(
        id: uploadedFile ? lastFileId : destination?.id,
        email: email,
        folder: !uploadedFile,
      );
    } catch (e) {
      _handleError(e);
      _notify();
    }
  }

  Future<void> setAutomatic(bool enabled) async {
    if (busy || !initialized) return;
    if (enabled && selection.isEmpty) {
      error = 'Choose at least one folder or document.';
      _notify();
      return;
    }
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
    var completed = 0;
    var stage = 'Checking connection';
    void reportStage(String value) {
      _check(generation);
      stage = value;
      status = '$value…';
      _notify();
    }

    _cancel = CancelToken();
    try {
      if (!await isOnline()) {
        throw const BackupException(
          'You are offline. Your documents are saved on this device; backup will retry when online.',
        );
      }
      _check(generation);
      reportStage('Authorizing Google Drive');
      final authorization = await drive.authorize(
        userId,
        interactive: interactive,
      );
      _check(generation);
      final prefs = await _preferences();
      _check(generation);
      if (destination != null &&
          _destinationEmail?.toLowerCase() !=
              authorization.email.toLowerCase()) {
        throw const BackupException(
          'The linked Google account changed. Choose a Drive folder again.',
        );
      }
      archive = await builder.build(
        userId,
        selection: selection,
        onStage: reportStage,
        unchangedFingerprint:
            interactive ? null : prefs.getString('${_key}fingerprint'),
      );
      _check(generation);
      if (!interactive &&
          prefs.getString('${_key}fingerprint') == archive.fingerprint) {
        status = 'Backup is up to date';
        return;
      }
      if (format != BackupFormat.archive) reportStage('Creating PDFs');
      final pdfs =
          format == BackupFormat.archive
              ? <BackupPdf>[]
              : await pdfExporter.build(archive);
      _check(generation);
      reportStage('Uploading to Google Drive');
      status = 'Uploading ${archive.documentCount} documents…';
      _notify();
      String? fileId;
      final total = pdfs.length + (format == BackupFormat.pdf ? 0 : 1);
      if (format != BackupFormat.pdf) {
        fileId = await drive.upload(
          userId,
          authorization,
          archive.file,
          automatic: !interactive,
          folderId: destination?.id,
          cancelToken: _cancel!,
          progress: (value) {
            progress = (completed + value) / total;
            _notify();
          },
        );
        completed++;
      }
      for (final pdf in pdfs) {
        _check(generation);
        status = 'Uploading ${pdf.name}…';
        _notify();
        fileId = await drive.upload(
          userId,
          authorization,
          pdf.file,
          automatic: !interactive,
          folderId: destination?.id,
          documentId: pdf.documentId,
          libraryFolderId: pdf.folderId,
          libraryFolderName: pdf.folderName,
          fileName: pdf.name,
          mimeType: 'application/pdf',
          cancelToken: _cancel!,
          progress: (value) {
            progress = (completed + value) / total;
            _notify();
          },
        );
        completed++;
      }
      _check(generation);
      if (fileId == null) {
        throw const BackupException('No files were uploaded.');
      }
      reportStage('Saving backup result');
      lastFileId = fileId;
      lastBackup = DateTime.now().toUtc().toIso8601String();
      email = authorization.email;
      if (!interactive) {
        await prefs.setString('${_key}fingerprint', archive.fingerprint);
      }
      await prefs.setString('${_key}fileId', fileId);
      await prefs.setString('${_key}lastBackup', lastBackup!);
      await prefs.setString('${_key}email', email!);
      status = 'Backup uploaded to Google Drive';
    } catch (e, stack) {
      // Log type/stage and code locations only: no tokens or document data.
      debugPrint('[Backup] $stage: ${e.runtimeType}\n$stack');
      _handleError(e, stage: stage);
      if (completed > 0) {
        error =
            '$error $completed file(s) were uploaded before the failure; check Drive before retrying.';
      }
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

  void _handleError(Object e, {String? stage}) {
    if (e is GoogleSignInException &&
        e.code == GoogleSignInExceptionCode.canceled) {
      error = 'Google Drive connection cancelled.';
    } else if (e is GoogleSignInException) {
      error =
          'Google Drive authorization failed (${e.code.name}). Reconnect Google Drive and try again.';
    } else if (e is StorageException) {
      if (e.message.toLowerCase().contains('bucket not found')) {
        error =
            'A document attachment could not be downloaded because the Supabase storage bucket is missing. Apply the notebook storage SQL setup, then retry.';
      } else {
        final code = e.statusCode;
        error =
            'Could not download a document attachment${code == null ? '' : ' (Storage $code)'}. Open the selected document to check its images or imported PDF, then retry.';
      }
    } else if (e is AuthException) {
      error =
          'Your app sign-in could not be verified. Sign in again, then reconnect Google Drive.';
    } else if (e is FileSystemException) {
      final code = e.osError?.errorCode;
      error =
          code == 28 || code == 112
              ? 'There is not enough space on this device to prepare the backup. Free some storage and retry.'
              : 'Could not read or prepare a backup file${code == null ? '' : ' (device error $code)'}. Open the selected documents to check their attachments and make sure the device has free storage.';
    } else if (e is SocketException || e is DioException) {
      error =
          'A network request failed${stage == null ? '' : ' while ${stage.toLowerCase()}'}. Check your connection and retry.';
    } else if (e is FormatException || e is TypeError) {
      error =
          'Saved document data could not be read${stage == null ? '' : ' while ${stage.toLowerCase()}'}. Open and save the selected documents, then retry one document at a time.';
    } else if (e is PlatformException) {
      error = e.message ?? 'Google Drive could not open. Please retry.';
    } else if (e is BackupException) {
      error = e.message;
    } else {
      error =
          'Backup failed${stage == null ? '' : ' while ${stage.toLowerCase()}'} (${e.runtimeType}). Your local documents are safe. Retry one document at a time and report this message if it continues.';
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
