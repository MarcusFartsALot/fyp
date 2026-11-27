import 'package:flutter_quill/quill_delta.dart';
import 'capture_history.dart';

class AiNotesException implements Exception {
  const AiNotesException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// An actionable server response that should survive host selection.
class AiNotesConnectionException extends AiNotesException {
  const AiNotesConnectionException(super.message);
}

class AiNotesInsufficientSource extends AiNotesException {
  const AiNotesInsufficientSource()
    : super(
        'Add a clearer image or a recording with more detail, then try again.',
      );
}

class AiNotesCancelled implements Exception {
  const AiNotesCancelled();
}

class AiNotesSession {
  const AiNotesSession(this.userId, this.accessToken);
  final String userId;
  final String accessToken;
}

class AiNotesResult {
  const AiNotesResult({
    required this.jobId,
    required this.documentId,
    required this.markdown,
    required this.sourceCount,
    this.sources = const [],
    this.modelUsed,
    this.promptVersion,
  });
  final String jobId;
  final String documentId;
  final String markdown;
  final int sourceCount;
  final List<CaptureSource> sources;
  final String? modelUsed, promptVersion;

  AiNotesResult withSources(List<CaptureSource> sources) => AiNotesResult(
    jobId: jobId,
    documentId: documentId,
    markdown: markdown,
    sourceCount: sources.length,
    sources: List.unmodifiable(sources),
    modelUsed: modelUsed,
    promptVersion: promptVersion,
  );

  List<AiNoteBlock> get blocks => _parseAiNoteBlocks(markdown);

  /// Older model hosts return the insufficient-evidence result as Markdown.
  bool get needsMoreSource =>
      !blocks.any((block) {
        if (block.headingLevel != 0) return false;
        final text = block.plainText.trim().toLowerCase();
        return text.isNotEmpty &&
            text.replaceFirst(RegExp(r'[.!]$'), '') !=
                'there is not enough source content to explain this topic';
      });
  List<dynamic> get delta {
    final result = Delta();
    for (final block in blocks) {
      _insertInline(result, block.text);
      result.insert('\n', switch (block.kind) {
        AiNoteKind.title => {'header': 1},
        AiNoteKind.heading => {'header': 2},
        AiNoteKind.subheading => {'header': 3},
        AiNoteKind.bullet => {'list': 'bullet'},
        AiNoteKind.ordered => {'list': 'ordered'},
        AiNoteKind.code => {'code-block': true},
        AiNoteKind.body => null,
      });
    }
    return result.isEmpty
        ? [
          {'insert': '\n'},
        ]
        : result.toJson();
  }
}

enum AiNoteKind { title, heading, subheading, body, bullet, ordered, code }

class AiNoteBlock {
  const AiNoteBlock(this.kind, this.text);
  final AiNoteKind kind;
  final String text;
  int get headingLevel => switch (kind) {
    AiNoteKind.title => 1,
    AiNoteKind.heading => 2,
    AiNoteKind.subheading => 3,
    _ => 0,
  };
  String get plainText => text
      .replaceAllMapped(
        RegExp(r'\[([^\]]+)\]\((https?://[^)]+)\)'),
        (m) => '${m[1]} (${m[2]})',
      )
      .replaceAll('**', '')
      .replaceAll('`', '');
}

List<AiNoteBlock> _parseAiNoteBlocks(String markdown) {
  final blocks = <AiNoteBlock>[];
  final paragraph = <String>[];
  var code = false;
  void flush() {
    if (paragraph.isNotEmpty) {
      blocks.add(AiNoteBlock(AiNoteKind.body, paragraph.join(' ')));
      paragraph.clear();
    }
  }

  for (final raw in markdown.split('\n')) {
    final line = raw.trim();
    if (line.startsWith('```')) {
      flush();
      code = !code;
    } else if (code) {
      blocks.add(AiNoteBlock(AiNoteKind.code, raw));
    } else if (line.isEmpty) {
      flush();
    } else if (RegExp(r'^#{1,6}\s').hasMatch(line)) {
      flush();
      blocks.add(
        AiNoteBlock(
          line.startsWith('# ')
              ? AiNoteKind.title
              : line.startsWith('## ')
              ? AiNoteKind.heading
              : AiNoteKind.subheading,
          line.replaceFirst(RegExp(r'^#+\s+'), ''),
        ),
      );
    } else if (RegExp(r'^[-*•]\s+').hasMatch(line)) {
      flush();
      blocks.add(
        AiNoteBlock(
          AiNoteKind.bullet,
          line.replaceFirst(RegExp(r'^[-*•]\s+'), ''),
        ),
      );
    } else if (RegExp(r'^\d+[.)]\s+').hasMatch(line)) {
      flush();
      blocks.add(
        AiNoteBlock(
          AiNoteKind.ordered,
          line.replaceFirst(RegExp(r'^\d+[.)]\s+'), ''),
        ),
      );
    } else {
      paragraph.add(line);
    }
  }
  flush();
  return blocks;
}

void _insertInline(Delta delta, String text) {
  final pattern = RegExp(
    r'\*\*(.+?)\*\*|\[([^\]]+)\]\((https?://[^)]+)\)|`([^`]+)`',
  );
  var offset = 0;
  for (final match in pattern.allMatches(text)) {
    if (match.start > offset) delta.insert(text.substring(offset, match.start));
    if (match[1] != null) {
      delta.insert(match[1]!, {'bold': true});
    } else if (match[2] != null) {
      delta.insert(match[2]!, {'link': match[3]!});
    } else {
      delta.insert(match[4]!, {'code': true});
    }
    offset = match.end;
  }
  if (offset < text.length) delta.insert(text.substring(offset));
}
