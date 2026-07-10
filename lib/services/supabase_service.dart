// lib/services/supabase_service.dart
import 'dart:io';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../models/models.dart';
import '../config/app_config.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

class SupabaseService {
  static final SupabaseService _i = SupabaseService._();

  factory SupabaseService() => _i;

  SupabaseService._();

  SupabaseClient get _db => Supabase.instance.client;

  User? get currentUser => _db.auth.currentUser;

  String get uid => currentUser!.id;

  // ── Auth ──────────────────────────────────────────────────────────────────

  Future<AuthResponse> signUp({
    required String email,
    required String password,
    required String fullName,
  }) async {
    final res = await _db.auth.signUp(
      email: email,
      password: password,
      data: {'full_name': fullName},
    );
    if (res.user != null) {
      try {
        await _db.from('profiles').upsert({
          'id': res.user!.id,
          'full_name': fullName,
          'email': email,
        }, onConflict: 'id');
      } catch (e) {
        // Non-fatal: DB trigger may have already created the row
        // ignore: avoid_print
        print('[SupabaseService] profile upsert warning: $e');
      }
    }
    return res;
  }

  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) =>
      _db.auth.signInWithPassword(email: email, password: password);

  Future<void> signOut() => _db.auth.signOut();

  Stream<AuthState> get authStateChanges => _db.auth.onAuthStateChange;

  // ── GOOGLE LOGIN METHOD ───────────────────────────────────────────────────
  Future<AuthResponse?> signInWithGoogle() async {
    try {
      if (kIsWeb) {
        await _db.auth.signInWithOAuth(
          OAuthProvider.google,
        );
        return null;
      }

      const webClientId =
          '661066219736-3b164j2ke6qh247leqqrhklsiefg7pkf.apps.googleusercontent.com';

      await GoogleSignIn.instance.initialize(
        serverClientId: webClientId,
      );

      final googleUser = await GoogleSignIn.instance.authenticate();

      final googleAuth = googleUser.authentication;
      final idToken = googleAuth.idToken;

      final clientAuth = await googleUser.authorizationClient
          .authorizeScopes(['email', 'profile']);
      final accessToken = clientAuth.accessToken;

      if (idToken == null) {
        throw 'Missing Google authentication tokens.';
      }

      final authRes = await _db.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
        accessToken: accessToken,
      );

      if (authRes.user != null) {
        final user = authRes.user!;
        final existing = await _db
            .from('profiles')
            .select('id')
            .eq('id', user.id)
            .maybeSingle();

        if (existing == null) {
          await _db.from('profiles').insert({
            'id': user.id,
            'email': user.email ?? '',
            'full_name': user.userMetadata?['full_name'] ??
                user.userMetadata?['name'] ??
                '',
          });
        }
      }

      return authRes;
    } catch (e) {
      final errorString = e.toString().toLowerCase();
      if (errorString.contains('canceled') ||
          errorString.contains('cancelled')) {
        return null;
      }
    }
    return null;
  }

  // ── Profile ───────────────────────────────────────────────────────────────

  Future<UserProfile?> getProfile() async {
    try {
      final d = await _db.from('profiles').select().eq('id', uid).single();
      return UserProfile.fromMap(d);
    } catch (_) {
      return null;
    }
  }

  Future<void> updateProfile(UserProfile p) async =>
      _db.from('profiles').update(p.toMap()).eq('id', uid);

  // ── Notebooks ─────────────────────────────────────────────────────────────

  Future<List<Notebook>> getNotebooks() async {
    final d = await _db
        .from('notebooks')
        .select('*, pages(count)')
        .eq('user_id', uid)
        .isFilter('deleted_at', null) // ← isFilter, not is_
        .order('updated_at', ascending: false);

    return (d as List<dynamic>).map((r) {
      final row = r as Map<String, dynamic>;
      final cnt =
          (row['pages'] as List<dynamic>?)?.first?['count'] as int? ?? 0;
      return Notebook.fromMap({...row, 'page_count': cnt});
    }).toList();
  }

  Future<Notebook> createNotebook({
    required String name,
    String? description,
    String colorHex = '#4F8EF7',
    String? icon,
  }) async {
    final d = await _db
        .from('notebooks')
        .insert({
          'user_id': uid,
          'name': name,
          'color_hex': colorHex,
          if (description != null) 'description': description,
          if (icon != null) 'icon': icon,
        })
        .select()
        .single();
    return Notebook.fromMap(d);
  }

  Future<void> updateNotebook(Notebook nb) async =>
      _db.from('notebooks').update(nb.toMap()).eq('id', nb.id);

  Future<void> deleteNotebook(String id) async => _db
      .from('notebooks')
      .update({'deleted_at': DateTime.now().toIso8601String()}).eq('id', id);

  // ── Pages ─────────────────────────────────────────────────────────────────

  Future<List<NotePage>> getPagesForNotebook(String notebookId) async {
    final d = await _db
        .from('pages')
        .select('*, notebooks(name, color_hex)')
        .eq('notebook_id', notebookId)
        .isFilter('deleted_at', null)
        .order('updated_at', ascending: false);
    return _mapPages(d as List<dynamic>);
  }

  Future<List<NotePage>> getAllPages() async {
    final d = await _db
        .from('pages')
        .select('*, notebooks!inner(user_id, name, color_hex)')
        .eq('notebooks.user_id', uid)
        .isFilter('deleted_at', null)
        .order('updated_at', ascending: false);
    return _mapPages(d as List<dynamic>);
  }

  Future<List<NotePage>> getBookmarkedPages() async {
    final d = await _db
        .from('pages')
        .select('*, notebooks!inner(user_id, name, color_hex)')
        .eq('notebooks.user_id', uid)
        .eq('is_bookmarked', true)
        .isFilter('deleted_at', null)
        .order('updated_at', ascending: false);
    return _mapPages(d as List<dynamic>);
  }

  List<NotePage> _mapPages(List<dynamic> rows) => rows.map((r) {
        final row = r as Map<String, dynamic>;
        final nb = row['notebooks'] as Map<String, dynamic>?;
        return NotePage.fromMap({
          ...row,
          'notebook_name': nb?['name'],
          'notebook_color_hex': nb?['color_hex'],
        });
      }).toList();

  Future<NotePage> createPage({
    required String notebookId,
    String title = 'Untitled Session',
  }) async {
    final d = await _db
        .from('pages')
        .insert({
          'notebook_id': notebookId,
          'title': title,
          'processing_status': 'pending',
        })
        .select('*, notebooks(name, color_hex)')
        .single();
    final nb = d['notebooks'] as Map<String, dynamic>?;
    return NotePage.fromMap({
      ...d,
      'notebook_name': nb?['name'],
      'notebook_color_hex': nb?['color_hex'],
    });
  }

  Future<void> updatePage(NotePage page) async =>
      _db.from('pages').update(page.toMap()).eq('id', page.id);

  Future<void> toggleBookmark(String pageId, bool value) async =>
      _db.from('pages').update({'is_bookmarked': value}).eq('id', pageId);

  Future<void> deletePage(String pageId) async => _db.from('pages').update(
      {'deleted_at': DateTime.now().toIso8601String()}).eq('id', pageId);

  Future<List<NotePage>> searchPages(String query) async {
    final d = await _db
        .from('pages')
        .select('*, notebooks!inner(user_id, name, color_hex)')
        .eq('notebooks.user_id', uid)
        .isFilter('deleted_at', null)
        .ilike('title', '%$query%')
        .order('updated_at', ascending: false)
        .limit(50);
    return _mapPages(d as List<dynamic>);
  }

  // ── Structured Notes ──────────────────────────────────────────────────────

  Future<StructuredNote?> getCurrentNote(String pageId) async {
    try {
      final d = await _db
          .from('structured_notes')
          .select()
          .eq('page_id', pageId)
          .eq('is_current', true)
          .isFilter('deleted_at', null)
          .single();
      return StructuredNote.fromMap(d);
    } catch (_) {
      return null;
    }
  }

  Future<StructuredNote> upsertNote({
    required String pageId,
    required String rawAiOutput,
    Map<String, dynamic>? richTextContent,
    String? modelUsed,
  }) async {
    await _db
        .from('structured_notes')
        .update({'is_current': false})
        .eq('page_id', pageId)
        .eq('is_current', true);

    final existing = await _db
        .from('structured_notes')
        .select('version_number')
        .eq('page_id', pageId)
        .order('version_number', ascending: false)
        .limit(1);

    final rows = existing as List<dynamic>;
    final nextVer = rows.isNotEmpty
        ? ((rows.first as Map<String, dynamic>)['version_number'] as int) + 1
        : 1;

    final d = await _db
        .from('structured_notes')
        .insert({
          'page_id': pageId,
          'version_number': nextVer,
          'is_current': true,
          'raw_ai_output': rawAiOutput,
          if (richTextContent != null) 'rich_text_content': richTextContent,
          if (modelUsed != null) 'model_used': modelUsed,
        })
        .select()
        .single();

    await _db
        .from('pages')
        .update({'processing_status': 'completed'}).eq('id', pageId);

    return StructuredNote.fromMap(d);
  }

  // ── Audio Captures ────────────────────────────────────────────────────────

  Future<AudioCapture> saveAudioCapture({
    required String pageId,
    required File audioFile,
    int? durationSeconds,
    String? captureSessionId,
  }) async {
    final fileName =
        '$uid/$pageId/${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _db.storage.from(AppConfig.audioBucket).upload(fileName, audioFile);
    final stat = await audioFile.stat();
    final d = await _db
        .from('audio_captures')
        .insert({
          'page_id': pageId,
          'storage_path': fileName,
          'file_size_bytes': stat.size,
          'mime_type': 'audio/m4a',
          'processing_status': 'pending',
          if (durationSeconds != null) 'duration_seconds': durationSeconds,
          if (captureSessionId != null) 'capture_session_id': captureSessionId,
        })
        .select()
        .single();
    return AudioCapture.fromMap(d);
  }

  Future<void> updateAudioTranscript({
    required String audioId,
    required String transcript,
    String language = 'en',
    String? whisperModel,
  }) async =>
      _db.from('audio_captures').update({
        'transcript_text': transcript,
        'transcript_language': language,
        if (whisperModel != null) 'whisper_model': whisperModel,
        'processing_status': 'completed',
      }).eq('id', audioId);

  Future<List<AudioCapture>> getAudioCaptures(String pageId) async {
    final d = await _db
        .from('audio_captures')
        .select()
        .eq('page_id', pageId)
        .order('sequence_order');
    return (d as List<dynamic>)
        .map((r) => AudioCapture.fromMap(r as Map<String, dynamic>))
        .toList();
  }

  // ── Image Captures ────────────────────────────────────────────────────────

  Future<ImageCapture> saveImageCapture({
    required String pageId,
    required File imageFile,
  }) async {
    final fileName =
        '$uid/$pageId/${DateTime.now().millisecondsSinceEpoch}.jpg';
    await _db.storage.from(AppConfig.imageBucket).upload(fileName, imageFile);
    final stat = await imageFile.stat();
    final d = await _db
        .from('image_captures')
        .insert({
          'page_id': pageId,
          'storage_path': fileName,
          'file_size_bytes': stat.size,
          'mime_type': 'image/jpeg',
          'processing_status': 'pending',
        })
        .select()
        .single();
    return ImageCapture.fromMap(d);
  }

  Future<List<ImageCapture>> getImageCaptures(String pageId) async {
    final d = await _db
        .from('image_captures')
        .select()
        .eq('page_id', pageId)
        .order('sequence_order');
    return (d as List<dynamic>)
        .map((r) => ImageCapture.fromMap(r as Map<String, dynamic>))
        .toList();
  }

  String getImageUrl(String path) =>
      _db.storage.from(AppConfig.imageBucket).getPublicUrl(path);

  // ── Tags ──────────────────────────────────────────────────────────────────

  Future<List<Tag>> getTags() async {
    final d = await _db.from('tags').select().eq('user_id', uid).order('name');
    return (d as List<dynamic>)
        .map((r) => Tag.fromMap(r as Map<String, dynamic>))
        .toList();
  }

  Future<Tag> createTag({
    required String name,
    String colorHex = '#4F8EF7',
  }) async {
    final d = await _db
        .from('tags')
        .insert({
          'user_id': uid,
          'name': name,
          'color_hex': colorHex,
        })
        .select()
        .single();
    return Tag.fromMap(d);
  }

  Future<void> deleteTag(String tagId) async =>
      _db.from('tags').delete().eq('id', tagId);

  Future<List<Tag>> getPageTags(String pageId) async {
    final d =
        await _db.from('page_tags').select('tags(*)').eq('page_id', pageId);
    return (d as List<dynamic>).map((r) {
      final row = r as Map<String, dynamic>;
      return Tag.fromMap(row['tags'] as Map<String, dynamic>);
    }).toList();
  }

  Future<void> addTagToPage(String pageId, String tagId) async =>
      _db.from('page_tags').upsert({'page_id': pageId, 'tag_id': tagId});

  Future<void> removeTagFromPage(String pageId, String tagId) async =>
      _db.from('page_tags').delete().eq('page_id', pageId).eq('tag_id', tagId);

  // ── Sharing ───────────────────────────────────────────────────────────────

  Future<void> logShare({
    required String pageId,
    required String recipientEmail,
    required ExportFormat exportFormat,
  }) async =>
      _db.from('sharing_history').insert({
        'page_id': pageId,
        'sender_id': uid,
        'recipient_email': recipientEmail,
        'export_format': exportFormat.name,
      });
}
