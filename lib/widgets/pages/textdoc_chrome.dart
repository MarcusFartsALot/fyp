import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import '../notebook/notebook_tool_sheets.dart';
import 'document_workspace.dart';

const textDocNavy = documentNavy;
const textDocBlue = Color(0xFF168FE5);

class TextDocNavigation extends StatelessWidget {
  const TextDocNavigation({
    super.key,
    required this.title,
    this.pageId = 'textdoc',
    required this.onBack,
    required this.onTitle,
    required this.onOutlines,
    required this.onFormat,
    required this.onTable,
    required this.onAudio,
    required this.onShare,
    this.onImageToText,
    this.onAskAi,
    this.enabled = true,
  });
  final String title;
  final String pageId;
  final VoidCallback onBack,
      onTitle,
      onOutlines,
      onFormat,
      onTable,
      onAudio,
      onShare;
  final bool enabled;
  final VoidCallback? onImageToText;
  final VoidCallback? onAskAi;

  Widget button(String tip, IconData icon, VoidCallback action) => IconButton(
    key: ValueKey('textdoc_${tip.toLowerCase().replaceAll(' ', '_')}'),
    tooltip: tip,
    onPressed: enabled ? action : null,
    icon: Icon(icon, size: 25),
    color: Colors.white,
    constraints: const BoxConstraints.tightFor(width: 44, height: 44),
    padding: EdgeInsets.zero,
  );

  @override
  Widget build(BuildContext context) => Material(
    color: documentTabBlue,
    child: SafeArea(
      bottom: false,
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DocumentHeader(
            pageId: pageId,
            title: title,
            onHome: onBack,
            onTitle: onTitle,
          ),
          SizedBox(
            height: 48,
            child: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        button(
                          'Outlines and audio',
                          Icons.vertical_split_outlined,
                          onOutlines,
                        ),
                        if (onAskAi != null)
                          button(
                            'AI study notes',
                            Icons.auto_awesome_outlined,
                            onAskAi!,
                          ),
                        Tooltip(
                          message: 'Format and styles',
                          child: TextButton(
                            key: const ValueKey('textdoc_format'),
                            onPressed: enabled ? onFormat : null,
                            style: TextButton.styleFrom(
                              minimumSize: const Size(44, 44),
                              padding: EdgeInsets.zero,
                            ),
                            child: const Text(
                              'Aa',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 23,
                                decoration: TextDecoration.underline,
                                decorationColor: Colors.white,
                              ),
                            ),
                          ),
                        ),
                        button(
                          'Insert table',
                          Icons.table_chart_outlined,
                          onTable,
                        ),
                        button('Record audio', Icons.mic_none_rounded, onAudio),
                        if (onImageToText != null)
                          button(
                            'Image to text',
                            Icons.document_scanner_outlined,
                            onImageToText!,
                          ),
                      ],
                    ),
                  ),
                ),
                button('Share and export', Icons.ios_share, onShare),
                const IconButton(
                  key: ValueKey('textdoc_more'),
                  tooltip: 'More · coming soon',
                  onPressed: null,
                  disabledColor: Colors.white70,
                  constraints: BoxConstraints.tightFor(width: 44, height: 44),
                  padding: EdgeInsets.zero,
                  icon: Icon(Icons.more_horiz_outlined, size: 27),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class TextDocFormatSheet extends StatefulWidget {
  const TextDocFormatSheet({
    super.key,
    required this.controller,
    required this.onColumns,
  });
  final quill.QuillController controller;
  final VoidCallback onColumns;
  @override
  State<TextDocFormatSheet> createState() => _TextDocFormatSheetState();
}

class _TextDocFormatSheetState extends State<TextDocFormatSheet> {
  bool _colors = false;
  Map<String, quill.Attribute> get attrs =>
      widget.controller.getSelectionStyle().attributes;
  void apply(String key, dynamic value, {bool toggle = true}) {
    widget.controller.formatSelection(
      quill.Attribute.fromKeyValue(
        key,
        toggle && attrs[key]?.value == value ? null : value,
      ),
    );
    setState(() {});
  }

  Widget control(String label, IconData icon, String key, dynamic value) =>
      IconButton(
        tooltip: label,
        isSelected: attrs[key]?.value == value,
        onPressed: () => apply(key, value),
        icon: Icon(icon),
        selectedIcon: Icon(icon, color: textDocBlue),
      );
  Widget group(List<Widget> children) => Container(
    decoration: BoxDecoration(
      color: const Color(0xFF101112),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: children,
    ),
  );
  @override
  Widget build(BuildContext context) => NotebookSettingsSheet(
    title: 'Format & Styles',
    children: [
      SizedBox(
        height: 76,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final item in <(String, String, dynamic, double)>[
              ('Paragraph', 'header', null, 17),
              ('Heading 1', 'header', 1, 32),
              ('Heading 2', 'header', 2, 27),
              ('Heading 3', 'header', 3, 22),
              ('Code', 'code-block', true, 20),
              ('Quote', 'blockquote', true, 20),
            ])
              Padding(
                padding: const EdgeInsets.only(right: 14),
                child: TextButton(
                  onPressed: () {
                    for (final key in ['header', 'code-block', 'blockquote']) {
                      widget.controller.formatSelection(
                        quill.Attribute.fromKeyValue(key, null),
                      );
                    }
                    apply(item.$2, item.$3, toggle: false);
                  },
                  child: Text(
                    item.$1,
                    style: TextStyle(
                      fontSize: item.$4,
                      color:
                          attrs[item.$2]?.value == item.$3
                              ? textDocBlue
                              : Colors.white,
                      fontWeight:
                          item.$2 == 'header' && item.$3 != null
                              ? FontWeight.bold
                              : FontWeight.normal,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      group([
        control('Bold', Icons.format_bold, 'bold', true),
        control('Italic', Icons.format_italic, 'italic', true),
        control('Underline', Icons.format_underline, 'underline', true),
        control('Strikethrough', Icons.format_strikethrough, 'strike', true),
        IconButton(
          tooltip: 'Text color',
          onPressed: () => setState(() => _colors = !_colors),
          icon: Container(
            width: 23,
            height: 23,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: SweepGradient(
                colors: [
                  Colors.red,
                  Colors.yellow,
                  Colors.green,
                  Colors.blue,
                  Colors.purple,
                  Colors.red,
                ],
              ),
            ),
          ),
        ),
      ]),
      if (_colors)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Wrap(
            alignment: WrapAlignment.spaceAround,
            children: [
              for (final color in [
                Colors.white,
                Colors.black,
                Colors.red,
                Colors.orange,
                Colors.amber,
                Colors.green,
                Colors.blue,
                Colors.purple,
              ])
                IconButton(
                  tooltip: 'Color ${color.toARGB32().toRadixString(16)}',
                  onPressed:
                      () => apply(
                        'color',
                        '#${color.toARGB32().toRadixString(16).substring(2)}',
                        toggle: false,
                      ),
                  icon: Icon(Icons.circle, color: color),
                ),
              TextButton(
                onPressed: () => apply('color', null, toggle: false),
                child: const Text('Automatic'),
              ),
            ],
          ),
        ),
      const SizedBox(height: 16),
      Row(
        children: [
          Expanded(
            child: group([
              control(
                'Bulleted list',
                Icons.format_list_bulleted,
                'list',
                'bullet',
              ),
              control(
                'Numbered list',
                Icons.format_list_numbered,
                'list',
                'ordered',
              ),
              IconButton(
                tooltip: 'Indent',
                onPressed:
                    () => apply(
                      'indent',
                      ((attrs['indent']?.value as int? ?? 0) + 1).clamp(0, 8),
                      toggle: false,
                    ),
                icon: const Icon(Icons.format_indent_increase),
              ),
              control('Checklist', Icons.checklist, 'list', 'unchecked'),
            ]),
          ),
          const SizedBox(width: 16),
          IconButton(
            key: const ValueKey('textdoc_insert_columns'),
            tooltip: 'Insert columns',
            onPressed: () {
              Navigator.pop(context);
              widget.onColumns();
            },
            icon: const Icon(Icons.view_column_outlined),
          ),
        ],
      ),
      const SizedBox(height: 16),
    ],
  );
}

class TextDocOutlineEntry {
  const TextDocOutlineEntry(this.label, this.offset, this.level);
  final String label;
  final int offset, level;
}

List<TextDocOutlineEntry> textDocOutline(List<dynamic> delta) {
  final entries = <TextDocOutlineEntry>[];
  var offset = 0, start = 0;
  var line = '';
  for (final raw in delta) {
    final insert = raw['insert'];
    if (insert is! String) {
      offset++;
      continue;
    }
    for (var i = 0; i < insert.length; i++) {
      if (insert[i] == '\n') {
        final level = raw['attributes']?['header'];
        if (level is int && line.trim().isNotEmpty) {
          entries.add(TextDocOutlineEntry(line.trim(), start, level));
        }
        line = '';
        start = offset + 1;
      } else {
        line += insert[i];
      }
      offset++;
    }
  }
  return entries;
}

class TextDocOutlineSheet extends StatelessWidget {
  const TextDocOutlineSheet({
    super.key,
    required this.title,
    required this.entries,
    required this.onJump,
    required this.onAudio,
  });
  final String title;
  final List<TextDocOutlineEntry> entries;
  final ValueChanged<int> onJump;
  final VoidCallback onAudio;
  @override
  Widget build(BuildContext context) => NotebookSettingsSheet(
    title: 'Outlines',
    children: [
      Container(
        decoration: BoxDecoration(
          color: Colors.white10,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            const Expanded(
              child: Tooltip(
                message: 'Outlines',
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Icon(Icons.format_list_bulleted, color: textDocBlue),
                ),
              ),
            ),
            Expanded(
              child: IconButton(
                tooltip: 'Audio',
                onPressed: () {
                  Navigator.pop(context);
                  onAudio();
                },
                icon: const Icon(Icons.mic_none),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      ListTile(
        title: Text(title),
        onTap: () {
          Navigator.pop(context);
          onJump(-1);
        },
      ),
      for (final entry in entries)
        ListTile(
          contentPadding: EdgeInsets.only(left: 16 + 12.0 * (entry.level - 1)),
          title: Text(entry.label),
          onTap: () {
            Navigator.pop(context);
            onJump(entry.offset);
          },
        ),
      if (entries.isEmpty)
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'Headings appear here as you write',
            style: TextStyle(color: Colors.white54),
          ),
        ),
    ],
  );
}

class TextDocShareSheet extends StatelessWidget {
  const TextDocShareSheet({
    super.key,
    required this.onShare,
    required this.onExport,
  });
  final VoidCallback onShare, onExport;
  @override
  Widget build(BuildContext context) => NotebookSettingsSheet(
    title: 'Share and Export',
    children: [
      const Padding(
        padding: EdgeInsets.fromLTRB(12, 18, 12, 12),
        child: Text(
          'Sharing',
          style: TextStyle(color: Colors.white54, fontWeight: FontWeight.bold),
        ),
      ),
      _row('Share…', 'Send a PDF', Icons.people_outline, onShare, context),
      const Padding(
        padding: EdgeInsets.fromLTRB(12, 26, 12, 12),
        child: Text(
          'Export',
          style: TextStyle(color: Colors.white54, fontWeight: FontWeight.bold),
        ),
      ),
      _row(
        'Export All',
        'PDF document',
        Icons.upload_file_outlined,
        onExport,
        context,
      ),
    ],
  );
  Widget _row(
    String label,
    String subtitle,
    IconData icon,
    VoidCallback action,
    BuildContext context,
  ) => Material(
    color: const Color(0xFF111213),
    borderRadius: BorderRadius.circular(24),
    child: ListTile(
      leading: Icon(icon),
      title: Text(label),
      subtitle: Text(subtitle),
      onTap: () {
        Navigator.pop(context);
        action();
      },
    ),
  );
}
