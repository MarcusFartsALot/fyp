import 'dart:io';
import 'package:flutter/services.dart';
import 'package:dio/dio.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'google_account_service.dart';

class BackupException implements Exception {
  const BackupException(this.message);
  final String message;
  @override
  String toString() => message;
}

class DriveAuthorization {
  const DriveAuthorization(this.token, this.email);
  final String token;
  final String email;
}

class DriveDestination {
  const DriveDestination(this.id, this.name, this.email);
  final String id, name, email;
}

abstract interface class BackupDrive {
  Future<DriveDestination?> pickFolder(String userId);
  Future<void> openDrive({String? id, String? email, bool folder = true});
  Future<DriveAuthorization> authorize(
    String userId, {
    required bool interactive,
  });
  Future<String> upload(
    String userId,
    DriveAuthorization authorization,
    File archive, {
    required bool automatic,
    String? folderId,
    String? documentId,
    String? fileName,
    String mimeType = 'application/zip',
    String? libraryFolderId,
    String? libraryFolderName,
    required CancelToken cancelToken,
    required void Function(double) progress,
  });
}

class GoogleDriveBackup implements BackupDrive {
  GoogleDriveBackup(
    this.client, {
    Dio? dio,
    GoogleSignInPlatform? googlePlatform,
    Future<void> Function()? initializeGoogle,
  }) : _googlePlatform = googlePlatform,
       _initializeGoogle = initializeGoogle ?? NativeGoogleAuth.initialize,
       dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 30),
               receiveTimeout: const Duration(minutes: 5),
             ),
           );
  static String _queryValue(String value) =>
      value.replaceAll(r'\', r'\\').replaceAll("'", r"\'");
  final SupabaseClient client;
  final Dio dio;
  static const channel = MethodChannel('jm_notes/google_drive');
  static const scopes = ['https://www.googleapis.com/auth/drive.file'];
  final GoogleSignInPlatform? _googlePlatform;
  final Future<void> Function() _initializeGoogle;
  GoogleSignInPlatform get _platform =>
      _googlePlatform ?? GoogleSignInPlatform.instance;

  static bool identityMatches(User user, String googleId) =>
      user.identities?.any(
        (identity) =>
            identity.provider == 'google' &&
            (identity.identityData?['sub'] == googleId ||
                identity.id == googleId),
      ) ==
      true;

  void _checkOwner(String userId) {
    if (client.auth.currentUser?.id != userId) {
      throw const BackupException(
        'The account changed. Open backup again from your account.',
      );
    }
  }

  static ({String id, String email}) _linkedIdentity(
    User? user,
    String userId,
  ) {
    if (user == null || user.id != userId) {
      throw const BackupException(
        'The account changed. Open backup again from your account.',
      );
    }
    for (final identity in user.identities ?? <UserIdentity>[]) {
      if (identity.provider != 'google') continue;
      final id = (identity.identityData?['sub'] as String?) ?? identity.id;
      final email = (identity.identityData?['email'] as String?)?.trim();
      if (id.isEmpty || email == null || email.isEmpty) {
        throw const BackupException(
          'Your linked Google account details need refreshing. Sign in with Google again.',
        );
      }
      return (id: id, email: email);
    }
    throw const BackupException(
      'Link your Google account in Settings → Account & security first.',
    );
  }

  @override
  Future<DriveAuthorization> authorize(
    String userId, {
    required bool interactive,
  }) async {
    _checkOwner(userId);
    final account = _linkedIdentity((await client.auth.getUser()).user, userId);
    _checkOwner(userId);
    await _initializeGoogle();
    _checkOwner(userId);

    // Supabase already verified this Google identity at login/linking. Calling
    // authenticate or attemptLightweightAuthentication here opens a redundant
    // Credential Manager chooser on Android. Use the public platform
    // authorization API instead: the Android plugin passes this email to
    // AuthorizationRequest.setAccount, and Google still enforces Drive consent.
    Future<ClientAuthorizationTokenData?> request(bool prompt) =>
        _platform.clientAuthorizationTokensForScopes(
          ClientAuthorizationTokensForScopesParameters(
            request: AuthorizationRequestDetails(
              scopes: scopes,
              userId: account.id,
              email: account.email,
              promptIfUnauthorized: prompt,
            ),
          ),
        );
    var authorization = await request(false);
    _checkOwner(userId);
    if (authorization == null && interactive) {
      // Recheck after a potentially slow silent request before opening consent.
      final latest = _linkedIdentity(
        (await client.auth.getUser()).user,
        userId,
      );
      _checkOwner(userId);
      if (latest != account) {
        throw const BackupException(
          'The linked Google account changed. Reconnect Google Drive.',
        );
      }
      authorization = await request(true);
    }
    _checkOwner(userId);
    if (authorization == null) {
      throw const BackupException(
        'Connect Google Drive to allow document backups.',
      );
    }
    final latest = _linkedIdentity((await client.auth.getUser()).user, userId);
    _checkOwner(userId);
    if (latest != account) {
      throw const BackupException(
        'The linked Google account changed. Reconnect Google Drive.',
      );
    }
    return DriveAuthorization(authorization.accessToken, account.email);
  }

  @override
  Future<void> openDrive({String? id, String? email, bool folder = true}) =>
      channel.invokeMethod<void>('openDrive', {
        'id': id,
        'email': email,
        'folder': folder,
      });

  @override
  Future<DriveDestination?> pickFolder(String userId) async {
    _checkOwner(userId);
    final account = _linkedIdentity((await client.auth.getUser()).user, userId);
    _checkOwner(userId);
    final result = await channel.invokeMapMethod<String, dynamic>(
      'pickFolder',
      {'email': account.email},
    );
    _checkOwner(userId);
    if (result == null) return null;
    final id = result['ids'] as String?;
    final token = result['token'] as String?;
    if (id == null ||
        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id) ||
        token == null ||
        token.isEmpty) {
      throw const BackupException('Choose one Google Drive folder.');
    }
    final headers = {'Authorization': 'Bearer $token'};
    final about = await dio.get<Map<String, dynamic>>(
      'https://www.googleapis.com/drive/v3/about',
      queryParameters: {'fields': 'user(emailAddress)'},
      options: Options(headers: headers),
    );
    if ((about.data?['user']?['emailAddress'] as String?)?.toLowerCase() !=
        account.email.toLowerCase()) {
      throw const BackupException(
        'Choose a folder in the Google account linked to this app.',
      );
    }
    final latest = _linkedIdentity((await client.auth.getUser()).user, userId);
    _checkOwner(userId);
    if (latest != account) {
      throw const BackupException('The linked account changed. Please retry.');
    }
    final folder = await _validateFolder(id, headers, CancelToken());
    _checkOwner(userId);
    return DriveDestination(id, folder['name'] as String, account.email);
  }

  Future<Map<String, dynamic>> _validateFolder(
    String id,
    Map<String, String> headers,
    CancelToken cancel,
  ) async {
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) {
      throw const BackupException('Choose a valid Google Drive folder.');
    }
    final response = await dio.get<Map<String, dynamic>>(
      'https://www.googleapis.com/drive/v3/files/$id',
      queryParameters: {
        'fields': 'id,name,mimeType,trashed,capabilities(canAddChildren)',
        'supportsAllDrives': true,
      },
      options: Options(headers: headers),
      cancelToken: cancel,
    );
    final folder = response.data!;
    if (folder['mimeType'] != 'application/vnd.google-apps.folder' ||
        folder['trashed'] == true ||
        folder['capabilities']?['canAddChildren'] != true) {
      throw const BackupException(
        'Choose a folder where you can upload files.',
      );
    }
    return folder;
  }

  @override
  Future<String> upload(
    String userId,
    DriveAuthorization authorization,
    File archive, {
    required bool automatic,
    String? folderId,
    String? documentId,
    String? fileName,
    String mimeType = 'application/zip',
    String? libraryFolderId,
    String? libraryFolderName,
    required CancelToken cancelToken,
    required void Function(double) progress,
  }) async {
    _checkOwner(userId);
    final headers = {'Authorization': 'Bearer ${authorization.token}'};
    try {
      String folder;
      if (folderId != null) {
        await _validateFolder(folderId, headers, cancelToken);
        folder = folderId;
      } else {
        final folders = await dio.get<Map<String, dynamic>>(
          'https://www.googleapis.com/drive/v3/files',
          queryParameters: {
            'q':
                "trashed = false and mimeType = 'application/vnd.google-apps.folder' and "
                "appProperties has { key='jmNotesOwner' and value='$userId' } and "
                "name = 'J&M Notes Backups' and 'root' in parents",
            'fields': 'files(id)',
            'pageSize': 1,
            'supportsAllDrives': true,
            'includeItemsFromAllDrives': true,
          },
          options: Options(headers: headers),
          cancelToken: cancelToken,
        );
        final found = (folders.data?['files'] as List?) ?? [];
        if (found.isNotEmpty) {
          folder = found.first['id'] as String;
        } else {
          final created = await dio.post<Map<String, dynamic>>(
            'https://www.googleapis.com/drive/v3/files',
            data: {
              'name': 'J&M Notes Backups',
              'mimeType': 'application/vnd.google-apps.folder',
              'appProperties': {'jmNotesOwner': userId},
            },
            queryParameters: {'fields': 'id'},
            options: Options(headers: headers),
            cancelToken: cancelToken,
          );
          folder = created.data!['id'] as String;
        }
      }
      _checkOwner(userId);
      if (libraryFolderId != null) {
        final existing = await dio.get<Map<String, dynamic>>(
          'https://www.googleapis.com/drive/v3/files',
          queryParameters: {
            'q':
                "trashed = false and mimeType = 'application/vnd.google-apps.folder' and '$folder' in parents and "
                "appProperties has { key='jmNotesOwner' and value='${_queryValue(userId)}' } and "
                "appProperties has { key='jmNotesFolder' and value='${_queryValue(libraryFolderId)}' }",
            'fields': 'files(id)',
            'pageSize': 1,
            'supportsAllDrives': true,
            'includeItemsFromAllDrives': true,
          },
          options: Options(headers: headers),
          cancelToken: cancelToken,
        );
        _checkOwner(userId);
        final found = existing.data?['files'] as List? ?? [];
        if (found.isNotEmpty) {
          folder = found.first['id'] as String;
        } else {
          final created = await dio.post<Map<String, dynamic>>(
            'https://www.googleapis.com/drive/v3/files',
            data: {
              'name': libraryFolderName ?? 'Untitled folder',
              'parents': [folder],
              'mimeType': 'application/vnd.google-apps.folder',
              'appProperties': {
                'jmNotesOwner': userId,
                'jmNotesFolder': libraryFolderId,
              },
            },
            queryParameters: {'fields': 'id', 'supportsAllDrives': true},
            options: Options(headers: headers),
            cancelToken: cancelToken,
          );
          folder = created.data!['id'] as String;
        }
      }
      _checkOwner(userId);
      final timestamp = DateTime.now().toUtc().toIso8601String().replaceAll(
        ':',
        '-',
      );
      String? existingId;
      if (automatic) {
        final existing = await dio.get<Map<String, dynamic>>(
          'https://www.googleapis.com/drive/v3/files',
          queryParameters: {
            'q':
                "trashed = false and '$folder' in parents and appProperties has { key='jmNotesOwner' and value='$userId' } and appProperties has { key='backupKind' and value='automatic' } and ${documentId == null ? "mimeType = 'application/zip'" : "appProperties has { key='documentId' and value='${_queryValue(documentId)}' } and mimeType = 'application/pdf'"}",
            'fields': 'files(id)',
            'pageSize': 1,
            'supportsAllDrives': true,
            'includeItemsFromAllDrives': true,
          },
          options: Options(headers: headers),
          cancelToken: cancelToken,
        );
        final files = existing.data?['files'] as List? ?? [];
        if (files.isNotEmpty) existingId = files.first['id'] as String;
      }
      _checkOwner(userId);
      final length = await archive.length();
      final session = await dio.request<dynamic>(
        'https://www.googleapis.com/upload/drive/v3/files${existingId == null ? '' : '/$existingId'}',
        queryParameters: {
          'uploadType': 'resumable',
          'fields': 'id',
          'supportsAllDrives': true,
        },
        data: {
          'name':
              fileName ??
              'J&M Notes ${automatic ? 'Auto' : 'Backup'} $timestamp.zip',
          if (existingId == null) 'parents': [folder],
          'mimeType': mimeType,
          'appProperties': {
            'jmNotesOwner': userId,
            'format': mimeType == 'application/pdf' ? 'pdf' : 'jm-notes-v1',
            if (documentId != null) 'documentId': documentId,
            'backupKind': automatic ? 'automatic' : 'manual',
          },
        },
        options: Options(
          method: existingId == null ? 'POST' : 'PATCH',
          headers: {
            ...headers,
            'X-Upload-Content-Type': mimeType,
            'X-Upload-Content-Length': length,
          },
        ),
        cancelToken: cancelToken,
      );
      final location = session.headers.value('location');
      final uri = location == null ? null : Uri.tryParse(location);
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host != 'www.googleapis.com') {
        throw const BackupException(
          'Google Drive did not start the upload. Please retry.',
        );
      }
      _checkOwner(userId);
      final result = await dio.put<Map<String, dynamic>>(
        location!,
        data: archive.openRead(),
        options: Options(
          headers: {
            ...headers,
            'Content-Type': mimeType,
            'Content-Length': length,
          },
          sendTimeout: const Duration(minutes: 15),
        ),
        cancelToken: cancelToken,
        onSendProgress: (sent, total) => progress(total > 0 ? sent / total : 0),
      );
      final id = result.data?['id'] as String?;
      if (id == null) {
        throw const BackupException(
          'Google Drive did not confirm the upload. Please retry.',
        );
      }
      return id;
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) {
        await _platform.clearAuthorizationToken(
          ClearAuthorizationTokenParams(accessToken: authorization.token),
        );
        throw const BackupException(
          'Google Drive access expired. Reconnect and retry the backup.',
        );
      }
      if (error.response?.statusCode == 404) {
        throw const BackupException(
          'The Drive folder is no longer available. Choose a destination again.',
        );
      }
      if (error.response?.statusCode == 403) {
        throw const BackupException(
          'Google Drive denied the upload. Check Drive permission, available storage, and that the Drive API is enabled for this app.',
        );
      }
      if (CancelToken.isCancel(error)) {
        throw const BackupException('Backup cancelled.');
      }
      throw const BackupException(
        'Google Drive upload failed. Check your connection and try again.',
      );
    }
  }
}
