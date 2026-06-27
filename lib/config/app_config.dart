// lib/config/app_config.dart
class AppConfig {
  // ── Supabase ─────────────────────────────────────────────────────────────
  static const String supabaseUrl = 'YOUR_SUPABASE_URL';
  static const String supabaseAnonKey = 'YOUR_SUPABASE_ANON_KEY';

  // ── OpenAI Whisper API ────────────────────────────────────────────────────
  static const String openAiBaseUrl = 'https://api.openai.com/v1';
  static const String openAiApiKey = 'YOUR_OPENAI_API_KEY';
  static const String whisperModel = 'whisper-1';

  // ── Claude AI (Anthropic) for note summarization ──────────────────────────
  static const String anthropicBaseUrl = 'https://api.anthropic.com/v1';
  static const String anthropicApiKey = 'YOUR_ANTHROPIC_API_KEY';
  static const String claudeModel = 'claude-3-5-sonnet-20241022';

  // ── Audio Settings ────────────────────────────────────────────────────────
  static const int audioSampleRate = 16000; // Whisper optimal sample rate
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