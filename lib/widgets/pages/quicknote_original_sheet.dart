import 'package:flutter/material.dart';
import '../../data/textdoc_attachment_embed.dart';
import '../notebook/notebook_tool_sheets.dart';

/// A retained copy, so migration never erases legacy note text or files.
class QuickNoteOriginalSheet extends StatelessWidget {
  const QuickNoteOriginalSheet({
    super.key,
    required this.text,
    required this.attachments,
    required this.onOpen,
  });
  final String text;
  final List<JMTextDocAttachmentData> attachments;
  final ValueChanged<JMTextDocAttachmentData> onOpen;
  @override
  Widget build(BuildContext context) => NotebookSettingsSheet(
    title: 'Original QuickNote',
    children: [
      if (text.isNotEmpty)
        Padding(padding: const EdgeInsets.all(16), child: SelectableText(text)),
      for (final attachment in attachments)
        ListTile(
          leading: Icon(switch (attachment.kind) {
            JMTextDocAttachmentKind.image => Icons.image_outlined,
            JMTextDocAttachmentKind.audio => Icons.audio_file_outlined,
            JMTextDocAttachmentKind.video => Icons.video_file_outlined,
            JMTextDocAttachmentKind.file => Icons.insert_drive_file_outlined,
          }),
          title: Text(attachment.fileName),
          onTap: () => onOpen(attachment),
        ),
      if (text.isEmpty && attachments.isEmpty)
        const Padding(
          padding: EdgeInsets.all(24),
          child: Text('This QuickNote was created on paper.'),
        ),
    ],
  );
}
