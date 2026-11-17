// lib/config/app_config.dart
class AppConfig {
  // ── Supabase ─────────────────────────────────────────────────────────────
  static const String supabaseUrl = 'https://ewvocnlcakdsupaiafok.supabase.co';
  static const String supabaseAnonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImV3dm9jbmxjYWtkc3VwYWlhZm9rIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODA2NTM5NjEsImV4cCI6MjA5NjIyOTk2MX0.Nt_UnhATOFKIpowjdb1N5QciO0grUk_N0wDVokVDruY';

  // ── Audio Settings ────────────────────────────────────────────────────────
  static const int audioSampleRate = 16000; // Local Whisper input rate

  // ── App Settings ──────────────────────────────────────────────────────────
  static const String appName = 'J&M Notes';
}
