import 'package:flutter/material.dart';

import '../../data/notebook_element.dart';
import '../../data/notebook_ink_style.dart';
import '../../theme/app_theme.dart';
import '../pages/document_workspace.dart';
import 'notebook_tool_icon.dart';

const notebookReadOnlyBar = Color(0xFF1C1D34);

class NotebookNavigationBar extends StatelessWidget {
  const NotebookNavigationBar({
    super.key,
    required this.readOnly,
    required this.tool,
    required this.pen,
    required this.onPages,
    required this.onAskAi,
    required this.onToggleReadOnly,
    required this.onTools,
    required this.onCurrentTool,
    this.onSelect,
    this.onShare,
    this.onMore,
  });
  final bool readOnly;
  final NotebookTool tool;
  final NotebookPenStyle pen;
  final VoidCallback onPages;
  final VoidCallback onAskAi;
  final VoidCallback onToggleReadOnly;
  final VoidCallback onTools;
  final VoidCallback onCurrentTool;
  final VoidCallback? onSelect;
  final VoidCallback? onShare, onMore;

  @override
  Widget build(BuildContext context) {
    Widget button(
      String key,
      String tooltip,
      Widget icon,
      VoidCallback? action, {
      bool selected = false,
    }) => IconButton(
      key: ValueKey(key),
      tooltip: tooltip,
      onPressed: action,
      isSelected: selected,
      constraints: const BoxConstraints.tightFor(width: 40, height: 48),
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      padding: const EdgeInsets.all(6),
      icon: icon,
    );
    return Material(
      color: readOnly ? notebookReadOnlyBar : documentTabBlue,
      animationDuration:
          MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : documentTransition,
      child: IconTheme(
        data: const IconThemeData(color: Colors.white, size: 23),
        child: SizedBox(
          height: 56,
          width: double.infinity,
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    children: [
                      button(
                        'notebook_pages_button',
                        'Pages',
                        const Icon(
                          Icons.auto_stories_outlined,
                          color: Colors.white,
                        ),
                        onPages,
                      ),
                      button(
                        'notebook_ask_ai',
                        'Summarize Notes',
                        const Icon(
                          Icons.auto_awesome_outlined,
                          color: Colors.white,
                        ),
                        onAskAi,
                      ),
                      Tooltip(
                        message: readOnly ? 'Resume writing' : 'Reading mode',
                        child: Semantics(
                          button: true,
                          toggled: readOnly,
                          label:
                              readOnly
                                  ? 'Read Only; Tap to annotate'
                                  : 'Switch to Read Only',
                          child: InkWell(
                            key: const ValueKey('notebook_read_only'),
                            onTap: onToggleReadOnly,
                            borderRadius: BorderRadius.circular(12),
                            child: AnimatedContainer(
                              duration:
                                  MediaQuery.disableAnimationsOf(context)
                                      ? Duration.zero
                                      : documentTransition,
                              height: 42,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              decoration: BoxDecoration(
                                color:
                                    readOnly ? const Color(0xFF2C2A40) : null,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: AnimatedSize(
                                alignment: Alignment.centerLeft,
                                duration:
                                    MediaQuery.disableAnimationsOf(context)
                                        ? Duration.zero
                                        : documentTransition,
                                curve: Curves.easeOutCubic,
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.chrome_reader_mode_outlined,
                                    ),
                                    if (readOnly) ...[
                                      const SizedBox(width: 8),
                                      const Text(
                                        'Read Only',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 15,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (!readOnly) ...[
                        if (onSelect != null)
                          button(
                            'notebook_select_tool',
                            'Select',
                            const NotebookToolIcon(
                              NotebookTool.select,
                              color: Colors.white,
                            ),
                            onSelect,
                            selected: tool == NotebookTool.select,
                          ),
                        const SizedBox(
                          height: 28,
                          child: VerticalDivider(
                            width: 9,
                            color: Colors.white24,
                          ),
                        ),
                        IconButton.filledTonal(
                          key: const ValueKey('notebook_current_tool'),
                          tooltip:
                              'Current tool: ${notebookToolLabel(tool, pen)}',
                          style: IconButton.styleFrom(
                            backgroundColor: const Color(0xFFD3E8F2),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            minimumSize: const Size(40, 42),
                            padding: const EdgeInsets.all(7),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: onCurrentTool,
                          icon: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              NotebookToolIcon(
                                tool,
                                pen: pen,
                                color: const Color(0xFF17354C),
                              ),
                              if (tool == NotebookTool.laser)
                                Icon(
                                  key: const ValueKey(
                                    'notebook_laser_settings',
                                  ),
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 19,
                                  color: const Color(0xFF17354C),
                                ),
                            ],
                          ),
                        ),
                        button(
                          'notebook_all_tools',
                          'All annotation tools',
                          const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            color: Colors.white,
                          ),
                          onTools,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (onShare != null)
                button(
                  'notebook_share_export',
                  'Share and Export',
                  const Icon(Icons.ios_share_rounded, color: Colors.white),
                  onShare,
                ),
              if (onMore != null)
                button(
                  'editor_more',
                  'More options',
                  const Icon(Icons.more_horiz_rounded, color: Colors.white),
                  onMore,
                ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}

class NotebookToolbar extends StatelessWidget {
  const NotebookToolbar({
    super.key,
    required this.tool,
    required this.pen,
    required this.color,
    required this.onReadOnly,
    required this.onToolChanged,
    required this.onToolSettings,
    required this.onThickness,
    required this.onColor,
  });
  final NotebookTool tool;
  final NotebookPenStyle pen;
  final Color color;
  final VoidCallback onReadOnly;
  final ValueChanged<NotebookTool> onToolChanged;
  final ValueChanged<NotebookTool> onToolSettings;
  final VoidCallback onThickness;
  final VoidCallback onColor;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surfaceOf(context),
    child: Container(
      key: const ValueKey('notebook_annotation_toolbar'),
      height: 54,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.borderOf(context))),
      ),
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('notebook_exit_annotation'),
            tooltip: 'Back to Read Only',
            constraints: const BoxConstraints.tightFor(width: 40, height: 48),
            padding: EdgeInsets.zero,
            onPressed: onReadOnly,
            icon: const Icon(Icons.arrow_back_rounded, size: 22),
          ),
          SizedBox(
            height: 28,
            child: VerticalDivider(
              width: 8,
              color: AppColors.borderOf(context),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final item in [
                    NotebookTool.pen,
                    NotebookTool.pencil,
                    NotebookTool.highlighter,
                  ])
                    _tool(context, item),

                  IconButton(
                    key: const ValueKey('notebook_stroke_settings'),
                    tooltip:
                        tool == NotebookTool.eraser
                            ? 'Eraser size'
                            : 'Stroke width',
                    constraints: const BoxConstraints.tightFor(
                      width: 40,
                      height: 48,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed:
                        tool == NotebookTool.pen ||
                                tool == NotebookTool.pencil ||
                                tool == NotebookTool.highlighter ||
                                tool == NotebookTool.eraser
                            ? onThickness
                            : null,
                    icon: const Icon(Icons.line_weight_rounded, size: 23),
                  ),
                  IconButton(
                    key: const ValueKey('notebook_color_button'),
                    tooltip: 'Pen color',
                    constraints: const BoxConstraints.tightFor(
                      width: 44,
                      height: 48,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed:
                        tool == NotebookTool.pen ||
                                tool == NotebookTool.pencil ||
                                tool == NotebookTool.highlighter ||
                                tool == NotebookTool.shape
                            ? onColor
                            : null,
                    icon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 21,
                          height: 21,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppColors.secondaryTextOf(context),
                            ),
                          ),
                        ),
                        const Icon(Icons.keyboard_arrow_down_rounded, size: 14),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _tool(BuildContext context, NotebookTool item) {
    final selected = tool == item;
    final label = item == NotebookTool.pen ? 'Pen' : notebookToolLabel(item);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 5),
      decoration: BoxDecoration(
        color: selected ? AppColors.primarySoftOf(context) : null,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          IconButton(
            key: ValueKey('notebook_tool_${item.name}'),
            tooltip: label,
            constraints: const BoxConstraints.tightFor(width: 32, height: 44),
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            padding: EdgeInsets.zero,
            isSelected: selected,
            onPressed: () => onToolChanged(item),
            icon: NotebookToolIcon(
              item,
              pen: pen,
              color: selected ? Theme.of(context).colorScheme.primary : null,
            ),
          ),
          IconButton(
            key: ValueKey('notebook_tool_settings_${item.name}'),
            tooltip: '${notebookToolLabel(item, pen)} settings',
            constraints: const BoxConstraints.tightFor(width: 20, height: 44),
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            padding: EdgeInsets.zero,
            onPressed: () => onToolSettings(item),
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 17),
          ),
        ],
      ),
    );
  }
}
