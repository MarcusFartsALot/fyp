import 'dart:io';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/models.dart';
import '../config/app_config.dart';

class SupabaseService {
  static final SupabaseService _instance = SupabaseService._internal();
  factory SupabaseService() => _instance;
  SupabaseService._internal();

  SupabaseClient get client => Supabase.instance.client;
  User? get currentUser => client.auth.currentUser;
  String get userId => currentUser!.id;

  // ── Auth ──────────────────────────────────────────────────────────────────

  Future<AuthResponse> signUp({
    required String email,
    required String password,
    required String fullName,
  }) async {
    final response = await client.auth.signUp(
      email: email,
      password: password,
      data: {'full_name': fullName},
    );

    if (response.user != null) {
      // Create profile row
      await client.from('profiles').insert({
        'id': response.user!.id,
        'full_name': fullName,
        'email': email,
      });
    }
    return response;
  }

  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) async {
    return client.auth.signInWithPassword(email: email, password: password);
  }

  Future<void> signOut() async {
    await client.auth.signOut();
  }

  Stream<AuthState> get authStateChanges => client.auth.onAuthStateChange;

  // ── Profile ───────────────────────────────────────────────────────────────

  Future<UserProfile> getProfile() async {
    final data = await client
        .from('profiles')
        .select()
        .eq('id', userId)
        .single();
    return UserProfile.fromMap(data as Map<String, dynamic>);
  }

  Future<void> updateProfile(UserProfile profile) async {
    await client
        .from('profiles')
        .update(profile.toMap())
        .eq('id', userId);
  }

  // ── Notebooks ─────────────────────────────────────────────────────────────

  Future<List<Notebook>> getNotebooks() async {
    final data = await client
        .from('notebooks')
        .select('*, pages(count)')
        .eq('user_id', userId)
        .filter('deleted_at', 'is', null)
        .order('updated_at', ascending: false);

    return (data as List).map((row) {
      final r = row as Map<String, dynamic>;
      final count = (r['pages'] as List?)?.first?['count'] as int? ?? 0;
      return Notebook.fromMap({...r, 'page_count': count});
    }).toList();
  }

  Future<Notebook> createNotebook({
    required String name,
    String? description,
    String colorHex = '#4F8EF7',
    String? icon,
    String? parentId,
  }) async {
    final data = await client.from('notebooks').insert({
      'user_id': userId,
      'name': name,
      if (description != null) 'description': description,
      'color_hex': colorHex,
      if (icon != null) 'icon': icon,
      if (parentId != null) 'parent_id': parentId,
    }).select().single();
    return Notebook.fromMap(data as Map<String, dynamic>);
  }

  Future<void> updateNotebook(Notebook notebook) async {
    await client
        .from('notebooks')
        .update(notebook.toMap())
        .eq('id', notebook.id);
  }

  Future<void> deleteNotebook(String notebookId) async {
    await client
        .from('notebooks')
        .update({'deleted_at': DateTime.now().toIso8601String()})
        .eq('id', notebookId);
  }

  // ── Pages ──────────────────────────────────────────────────────────────────

  Future<List<NotePage>> getPagesForNotebook(String notebookId) async {
    final data = await client
        .from('pages')
        .select('*, notebooks(name, color_hex)')
        .eq('notebook_id', notebookId)
        .filter('deleted_at', 'is', null)
        .order('updated_at', ascending: false);

    return (data as List).map((row) {
      final r = row as Map<String, dynamic>;
      final nb = r['notebooks'] as Map<String, dynamic>?;
      return NotePage.fromMap({
        ...r,
        'notebook_name': nb?['name'],
        'notebook_color_hex': nb?['color_hex'],
      });
    }).toList();
  }

  Future<List<NotePage>> getAllPages() async {
    final data = await client
        .from('pages')
        .select('''
          *,
          notebooks!inner(user_id, name, color_hex)
        ''')
        .eq('notebooks.user_id', userId)
        .filter('deleted_at', 'is', null)
        .order('updated_at', ascending: false);

    return (data as List).map((row) {
      final r = row as Map<String, dynamic>;
      final nb = r['notebooks'] as Map<String, dynamic>?;
      return NotePage.fromMap({
        ...r,
        'notebook_name': nb?['name'],
        'notebook_color_hex': nb?['color_hex'],
      });
    }).toList();
  }

  Future<List<NotePage>> getBookmarkedPages() async {
    final data = await client
        .from('pages')
        .select('*, notebooks!inner(user_id, name, color_hex)')
        .eq('notebooks.user_id', userId)
        .eq('is_bookmarked', true)
        .filter('deleted_at', 'is', null)
        .order('updated_at', ascending: false);

    return (data as List).map((row) {
      final r = row as Map<String, dynamic>;
      final nb = r['notebooks'] as Map<String, dynamic>?;
      return NotePage.fromMap({
        ...r,
        'notebook_name': nb?['name'],
        'notebook_color_hex': nb?['color_hex'],
      });
    }).toList();
  }

  Future<NotePage> createPage({
    required String notebookId,
    String title = 'Untitled Session',
  }) async {
    final data = await client.from('pages').insert({
      'notebook_id': notebookId,
      'title': title,
      'processing_status': 'pending',
    }).select('*, notebooks(name, color_hex)').single();

    final d = data as Map<String, dynamic>;
    final nb = d['notebooks'] as Map<String, dynamic>?;
    return NotePage.fromMap({
      ...d,
      'notebook_name': nb?['name'],
      'notebook_color_hex': nb?['color_hex'],
    });
  }

  Future<void> updatePage(NotePage page) async {
    await client.from('pages').update(page.toMap()).eq('id', page.id);
  }

  Future<void> toggleBookmark(String pageId, bool isBookmarked) async {
    await client
        .from('pages')
        .update({'is_bookmarked': isBookmarked})
        .eq('id', pageId);
  }

  Future<void> deletePage(String pageId) async {
    await client
        .from('pages')
        .update({'deleted_at': DateTime.now().toIso8601String()})
        .eq('id', pageId);
  }

  // ── Structured Notes ───────────────────────────────────────────────────────

  Future<StructuredNote?> getCurrentNote(String pageId) async {
    try {
      final data = await client
          .from('structured_notes')
          .select()
          .eq('page_id', pageId)
          .eq('is_current', true)
          .filter('deleted_at', 'is', null)
          .single();
      return StructuredNote.fromMap(data as Map<String, dynamic>);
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
    // Mark previous as not current
    await client
        .from('structured_notes')
        .update({'is_current': false})
        .eq('page_id', pageId)
        .eq('is_current', true);

    // Get next version number
    final existing = await client
        .from('structured_notes')
        .select('version_number')
        .eq('page_id', pageId)
        .order('version_number', ascending: false)
        .limit(1);

    final nextVersion = (existing as List).isNotEmpty
        ? ((existing.first as Map<String, dynamic>)['version_number'] as int) + 1
        : 1;

    final data = await client.from('structured_notes').insert({
      'page_id': pageId,
      'version_number': nextVersion,
      'is_current': true,
      'raw_ai_output': rawAiOutput,
      if (richTextContent != null) 'rich_text_content': richTextContent,
      if (modelUsed != null) 'model_used': modelUsed,
    }).select().single();

    return StructuredNote.fromMap(data as Map<String, dynamic>);
  }

  // ── Audio Captures ─────────────────────────────────────────────────────────

  Future<AudioCapture> saveAudioCapture({
    required String pageId,
    required File audioFile,
    int? durationSeconds,
    String? captureSessionId,
  }) async {
    final fileName =
        '$userId/$pageId/${DateTime.now().millisecondsSinceEpoch}.m4a';

    // Upload to Supabase Storage
    await client.storage
        .from(AppConfig.audioBucket)
        .upload(fileName, audioFile);

    final stat = await audioFile.stat();

    final data = await client.from('audio_captures').insert({
      'page_id': pageId,
      'storage_path': fileName,
      'file_size_bytes': stat.size,
      'mime_type': 'audio/m4a',
      'processing_status': 'pending',
      if (durationSeconds != null) 'duration_seconds': durationSeconds,
      if (captureSessionId != null) 'capture_session_id': captureSessionId,
    }).select().single();

    return AudioCapture.fromMap(data as Map<String, dynamic>);
  }

  Future<void> updateAudioTranscript({
    required String audioId,
    required String transcript,
    String language = 'en',
    String? whisperModel,
  }) async {
    await client.from('audio_captures').update({
      'transcript_text': transcript,
      'transcript_language': language,
      if (whisperModel != null) 'whisper_model': whisperModel,
      'processing_status': 'completed',
    }).eq('id', audioId);
  }

  Future<List<AudioCapture>> getAudioCaptures(String pageId) async {
    final data = await client
        .from('audio_captures')
        .select()
        .eq('page_id', pageId)
        .order('sequence_order');
    return (data as List)
        .map((row) => AudioCapture.fromMap(row as Map<String, dynamic>))
        .toList();
  }

  Future<String> getAudioDownloadUrl(String storagePath) async {
    final response = client.storage
        .from(AppConfig.audioBucket)
        .getPublicUrl(storagePath);
    return response;
  }

  // ── Image Captures ─────────────────────────────────────────────────────────

  Future<ImageCapture> saveImageCapture({
    required String pageId,
    required File imageFile,
    String? captureSessionId,
  }) async {
    final fileName =
        '$userId/$pageId/${DateTime.now().millisecondsSinceEpoch}.jpg';

    await client.storage
        .from(AppConfig.imageBucket)
        .upload(fileName, imageFile);

    final stat = await imageFile.stat();

    final data = await client.from('image_captures').insert({
      'page_id': pageId,
      'storage_path': fileName,
      'file_size_bytes': stat.size,
      'mime_type': 'image/jpeg',
      'processing_status': 'pending',
      if (captureSessionId != null) 'capture_session_id': captureSessionId,
    }).select().single();

    return ImageCapture.fromMap(data as Map<String, dynamic>);
  }

  Future<List<ImageCapture>> getImageCaptures(String pageId) async {
    final data = await client
        .from('image_captures')
        .select()
        .eq('page_id', pageId)
        .order('sequence_order');
    return (data as List)
        .map((row) => ImageCapture.fromMap(row as Map<String, dynamic>))
        .toList();
  }

  Future<String> getImageUrl(String storagePath) {
    return Future.value(
      client.storage.from(AppConfig.imageBucket).getPublicUrl(storagePath),
    );
  }

  // ── Tags ──────────────────────────────────────────────────────────────────

  Future<List<Tag>> getTags() async {
    final data = await client
        .from('tags')
        .select()
        .eq('user_id', userId)
        .order('name');
    return (data as List)
        .map((row) => Tag.fromMap(row as Map<String, dynamic>))
        .toList();
  }

  Future<Tag> createTag({
    required String name,
    String colorHex = '#4F8EF7',
  }) async {
    final data = await client.from('tags').insert({
      'user_id': userId,
      'name': name,
      'color_hex': colorHex,
    }).select().single();
    return Tag.fromMap(data as Map<String, dynamic>);
  }

  Future<List<Tag>> getPageTags(String pageId) async {
    final data = await client
        .from('page_tags')
        .select('tags(*)')
        .eq('page_id', pageId);
    return (data as List)
        .map((row) =>
        Tag.fromMap((row as Map<String, dynamic>)['tags'] as Map<String, dynamic>))
        .toList();
  }

  Future<void> addTagToPage(String pageId, String tagId) async {
    await client.from('page_tags').upsert({
      'page_id': pageId,
      'tag_id': tagId,
    });
  }

  Future<void> removeTagFromPage(String pageId, String tagId) async {
    await client
        .from('page_tags')
        .delete()
        .eq('page_id', pageId)
        .eq('tag_id', tagId);
  }

  // ── Search ────────────────────────────────────────────────────────────────

  Future<List<NotePage>> searchPages(String query) async {
    final data = await client
        .from('pages')
        .select('*, notebooks!inner(user_id, name, color_hex)')
        .eq('notebooks.user_id', userId)
        .filter('deleted_at', 'is', null)
        .or('title.ilike.%$query%')
        .order('updated_at', ascending: false)
        .limit(50);

    return (data as List).map((row) {
      final r = row as Map<String, dynamic>;
      final nb = r['notebooks'] as Map<String, dynamic>?;
      return NotePage.fromMap({
        ...r,
        'notebook_name': nb?['name'],
        'notebook_color_hex': nb?['color_hex'],
      });
    }).toList();
  }

  // ── Sharing History ────────────────────────────────────────────────────────

  Future<void> logShare({
    required String pageId,
    required String recipientEmail,
    required ExportFormat exportFormat,
    String? exportFilePath,
    bool isPublicLink = false,
  }) async {
    await client.from('sharing_history').insert({
      'page_id': pageId,
      'sender_id': userId,
      'recipient_email': recipientEmail,
      'export_format': exportFormat.name,
      if (exportFilePath != null) 'export_file_path': exportFilePath,
      'is_public_link': isPublicLink,
    });
  }
}