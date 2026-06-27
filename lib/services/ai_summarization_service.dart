// lib/services/ai_summarization_service.dart
// Uses Claude (claude-3-5-sonnet) for structured note summarization.
// This is the "Contextual AI Note Summarization Module" from the proposal.

import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/app_config.dart';

class AiSummarizationService {
  static final AiSummarizationService _instance =
  AiSummarizationService._internal();
  factory AiSummarizationService() => _instance;
  AiSummarizationService._internal();

  /// Generates structured notes from transcribed text and/or image OCR text.
  Future<SummarizationResult> generateStructuredNotes({
    required String? transcriptText,
    String? ocrText,
    String? userContext, // e.g. "lecture on linear algebra"
    String language = 'en',
  }) async {
    if ((transcriptText == null || transcriptText.isEmpty) &&
        (ocrText == null || ocrText.isEmpty)) {
      throw AiSummarizationException('No content to summarize.');
    }

    final prompt = _buildPrompt(
      transcriptText: transcriptText,
      ocrText: ocrText,
      userContext: userContext,
      language: language,
    );

    try {
      final response = await http.post(
        Uri.parse('${AppConfig.anthropicBaseUrl}/messages'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': AppConfig.anthropicApiKey,
          'anthropic-version': '2023-06-01',
        },
        body: jsonEncode({
          'model': AppConfig.claudeModel,
          'max_tokens': 4096,
          'messages': [
            {'role': 'user', 'content': prompt},
          ],
          'system': _systemPrompt,
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final content = data['content'] as List;
        final text = content
            .where((c) => c['type'] == 'text')
            .map((c) => c['text'] as String)
            .join('');

        return _parseResponse(text);
      } else {
        final error = jsonDecode(response.body);
        throw AiSummarizationException(
          'AI summarization failed: ${error['error']?['message'] ?? 'Unknown error'}',
        );
      }
    } catch (e) {
      if (e is AiSummarizationException) rethrow;
      throw AiSummarizationException('Network error: $e');
    }
  }

  static const String _systemPrompt = '''
You are an expert academic note-taking assistant integrated into the J&M Notes app.
Your job is to transform raw audio transcripts and/or OCR image text into well-structured,
comprehensive, and concise study notes.

Always respond ONLY with a valid JSON object in this exact structure:
{
  "title": "Concise descriptive title (max 80 chars)",
  "summary": "2-3 sentence executive summary",
  "key_points": ["point 1", "point 2", ...],
  "sections": [
    {
      "heading": "Section heading",
      "content": "Detailed content in markdown format"
    }
  ],
  "action_items": ["item 1", "item 2"],
  "keywords": ["keyword1", "keyword2", ...],
  "markdown": "Complete structured note in markdown format"
}

Guidelines:
- Be accurate and faithful to the source material
- Organize logically: main topics → subtopics → details
- Use clear headings, bullet points, and numbered lists in markdown
- Extract action items, deadlines, and important dates
- Identify and list key terms and concepts
- Keep the summary concise but comprehensive
- If content is in another language, respond in that same language
''';

  String _buildPrompt({
    String? transcriptText,
    String? ocrText,
    String? userContext,
    String language = 'en',
  }) {
    final buffer = StringBuffer();
    buffer.writeln('Please create structured notes from the following content.');
    buffer.writeln();

    if (userContext != null && userContext.isNotEmpty) {
      buffer.writeln('Context: $userContext');
      buffer.writeln();
    }

    if (transcriptText != null && transcriptText.isNotEmpty) {
      buffer.writeln('=== AUDIO TRANSCRIPT ===');
      buffer.writeln(transcriptText);
      buffer.writeln();
    }

    if (ocrText != null && ocrText.isNotEmpty) {
      buffer.writeln('=== TEXT FROM IMAGES ===');
      buffer.writeln(ocrText);
      buffer.writeln();
    }

    buffer.writeln('Language preference: $language');
    buffer.writeln();
    buffer.writeln('Respond ONLY with the JSON object. No preamble or explanation.');

    return buffer.toString();
  }

  SummarizationResult _parseResponse(String text) {
    try {
      // Extract JSON if wrapped in markdown code blocks
      String jsonText = text.trim();
      if (jsonText.startsWith('```')) {
        jsonText = jsonText
            .replaceFirst(RegExp(r'^```json?\n?'), '')
            .replaceFirst(RegExp(r'\n?```$'), '')
            .trim();
      }

      final data = jsonDecode(jsonText) as Map<String, dynamic>;

      return SummarizationResult(
        title: data['title'] as String? ?? 'Untitled Notes',
        summary: data['summary'] as String? ?? '',
        keyPoints: (data['key_points'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
            [],
        sections: (data['sections'] as List?)
            ?.map((s) => NoteSection(
          heading: s['heading'] as String? ?? '',
          content: s['content'] as String? ?? '',
        ))
            .toList() ??
            [],
        actionItems: (data['action_items'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
            [],
        keywords: (data['keywords'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
            [],
        markdown: data['markdown'] as String? ?? text,
      );
    } catch (_) {
      // Fallback: return raw text as markdown note
      return SummarizationResult(
        title: 'Notes',
        summary: '',
        keyPoints: [],
        sections: [],
        actionItems: [],
        keywords: [],
        markdown: text,
      );
    }
  }
}

// ── Models ────────────────────────────────────────────────────────────────

class SummarizationResult {
  final String title;
  final String summary;
  final List<String> keyPoints;
  final List<NoteSection> sections;
  final List<String> actionItems;
  final List<String> keywords;
  final String markdown;

  const SummarizationResult({
    required this.title,
    required this.summary,
    required this.keyPoints,
    required this.sections,
    required this.actionItems,
    required this.keywords,
    required this.markdown,
  });
}

class NoteSection {
  final String heading;
  final String content;

  const NoteSection({required this.heading, required this.content});
}

class AiSummarizationException implements Exception {
  final String message;
  const AiSummarizationException(this.message);

  @override
  String toString() => 'AiSummarizationException: $message';
}