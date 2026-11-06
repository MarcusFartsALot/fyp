// lib/config/app_config.dart
class AppConfig {
  // ── Supabase ─────────────────────────────────────────────────────────────
  static const String supabaseUrl = 'https://ewvocnlcakdsupaiafok.supabase.co';
  static const String supabaseAnonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImV3dm9jbmxjYWtkc3VwYWlhZm9rIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODA2NTM5NjEsImV4cCI6MjA5NjIyOTk2MX0.Nt_UnhATOFKIpowjdb1N5QciO0grUk_N0wDVokVDruY';

  // ── Audio Settings ────────────────────────────────────────────────────────
  static const int audioSampleRate = 16000; // Local Whisper input rate
  static const int audioBitRate = 128000;
  static const String audioMimeType = 'audio/m4a';

  // ── App Settings ──────────────────────────────────────────────────────────
  static const String appName = 'J&M Notes';
  static const String appVersion = '1.0.0';
  static const int maxNotebookNameLength = 50;
  static const int maxPageTitleLength = 100;
  static const int maxTagNameLength = 20;

  // ── Supabase Storage Buckets ──────────────────────────────────────────────
  static const String audioBucket = 'audio-captures';
  static const String imageBucket = 'image-captures';
  static const String exportsBucket = 'exports';
}
