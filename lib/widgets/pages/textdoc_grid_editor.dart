import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../data/table_embed_model.dart';
import '../../search/search_models.dart';
import '../../theme/app_theme.dart';
import 'textdoc_chrome.dart';
import '../notebook/notebook_tool_sheets.dart';

enum TextDocGridSelection { cell, row, column, table }

class _ColumnOutline extends CustomPainter {
  const _ColumnOutline(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final path =
        Path()..addRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(6.5, .5, size.width - 6.5, size.height - .5),
            const Radius.circular(10),
          ),
        );
    final paint =
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1;
    for (final metric in path.computeMetrics()) {
      for (double distance = 0; distance < metric.length; distance += 7) {
        canvas.drawPath(
          metric.extractPath(distance, math.min(distance + 4, metric.length)),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ColumnOutline oldDelegate) =>
      oldDelegate.color != color;
}

class TextDocGridEditor extends StatefulWidget {
  const TextDocGridEditor({
    super.key,
    required this.data,
    required this.selected,
    required this.onSelect,
    required this.onCellChanged,
    required this.onFocusChanged,
    required this.onUpdate,
    required this.onDelete,
    this.searchQuery = '',
  });
  final JMTableEmbedData data;
  final String searchQuery;
  final bool selected;
  final VoidCallback onSelect, onDelete;
  final void Function(int, int, String) onCellChanged;
  final ValueChanged<bool> onFocusChanged;
  final ValueChanged<JMTableEmbedData> onUpdate;
  @override
  State<TextDocGridEditor> createState() => _TextDocGridEditorState();
}

class _TextDocGridEditorState extends State<TextDocGridEditor> {
  final _controllers = <String, TextEditingController>{};
  final _nodes = <String, FocusNode>{};
  final _portal = OverlayPortalController();
  final _link = LayerLink();
  final _targetKey = GlobalKey();
  final _scroll = ScrollController();
  TextDocGridSelection _selection = TextDocGridSelection.table;
  int _row = 0, _column = 0;
  bool _focus = false;
  JMTableEmbedData get data => widget.data;
  @override
  void initState() {
    super.initState();
    _syncPortal();
  }

  void _syncPortal() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    if (widget.selected) {
      _portal.show();
    } else {
      _portal.hide();
    }
  });
  @override
  void didUpdateWidget(covariant TextDocGridEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncPortal();
    for (var r = 0; r < data.rows.length; r++) {
      for (var c = 0; c < data.columnCount; c++) {
        final key = '$r:$c', value = data.rows[r][c];
        final controller = _controllers[key];
        if (controller != null &&
            _nodes[key]?.hasFocus != true &&
            controller.text != value) {
          controller.value = TextEditingValue(
            text: value,
            selection: TextSelection.collapsed(offset: value.length),
          );
        }
      }
    }
    _row = _row.clamp(0, data.rows.length - 1);
    _column = _column.clamp(0, data.columnCount - 1);
  }

  @override
  void dispose() {
    if (_focus) {
      final callback = widget.onFocusChanged;
      scheduleMicrotask(() => callback(false));
    }
    for (final c in _controllers.values) {
      c.dispose();
    }
    for (final n in _nodes.values) {
      n.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  void select(TextDocGridSelection value, {int? row, int? column}) {
    setState(() {
      _selection = value;
      _row = row ?? _row;
      _column = column ?? _column;
    });
    widget.onSelect();
    _syncPortal();
  }

  JMTableEmbedData get _liveData => data.copyWith(
    rows: List.generate(
      data.rows.length,
      (r) => List.generate(
        data.columnCount,
        (c) => _controllers['$r:$c']?.text ?? data.rows[r][c],
      ),
    ),
  );
  void update(JMTableEmbedData next) {
    FocusManager.instance.primaryFocus?.unfocus();
    // Structure changes remap controller positions; release them after the rebuild.
    final oldControllers = _controllers.values.toList(),
        oldNodes = _nodes.values.toList();
    _controllers.clear();
    _nodes.clear();
    widget.onUpdate(next);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final c in oldControllers) {
        c.dispose();
      }
      for (final n in oldNodes) {
        n.dispose();
      }
    });
  }

  bool includes(int r, int c) =>
      widget.selected &&
      switch (_selection) {
        TextDocGridSelection.table => true,
        TextDocGridSelection.row => r == _row,
        TextDocGridSelection.column => c == _column,
        TextDocGridSelection.cell => r == _row && c == _column,
      };
  Widget tool(
    String label,
    IconData icon,
    VoidCallback action, {
    bool danger = false,
    Widget? symbol,
  }) => IconButton(
    tooltip: label,
    onPressed: action,
    icon:
        symbol ??
        Icon(icon, size: 22, color: danger ? Colors.redAccent : Colors.white),
    constraints: const BoxConstraints.tightFor(width: 42, height: 44),
    padding: EdgeInsets.zero,
  );

  Future<void> fill() async {
    final color = await showNotebookSheet<int>(
      context,
      NotebookSettingsSheet(
        title: 'Cell color',
        children: [
          Wrap(
            alignment: WrapAlignment.spaceAround,
            children: [
              for (final value in [
                0,
                0xFFDBEAFE,
                0xFFFFE4E6,
                0xFFFEF3C7,
                0xFFD1FAE5,
                0xFFEDE9FE,
                0xFF334155,
              ])
                IconButton(
                  tooltip:
                      value == 0
                          ? 'No fill'
                          : 'Fill ${value.toRadixString(16)}',
                  onPressed: () => Navigator.pop(context, value),
                  icon: Icon(
                    value == 0 ? Icons.format_color_reset : Icons.circle,
                    color: value == 0 ? Colors.white : Color(value),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
    if (color == null || !mounted) return;
    final next = Map<String, int>.from(data.cellColors);
    for (var r = 0; r < data.rows.length; r++) {
      for (var c = 0; c < data.columnCount; c++) {
        if (includes(r, c)) {
          if (color == 0) {
            next.remove('$r:$c');
          } else {
            next['$r:$c'] = color;
          }
        }
      }
    }
    update(_liveData.copyWith(cellColors: next));
  }

  Widget toolbar() {
    final column = _selection == TextDocGridSelection.column;
    return Material(
      color: const Color(0xFF242527),
      borderRadius: BorderRadius.circular(24),
      elevation: 3,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (data.isColumns) ...[
              for (final layout in <(String, List<double>)>[
                ('Two columns', [1, 1]),
                ('Three columns', [1, 1, 1]),
                ('Wide left', [2, 1]),
                ('Wide right', [1, 2]),
                ('Wide middle', [1, 2, 1]),
              ])
                tool(
                  layout.$1,
                  Icons.view_column_outlined,
                  () => update(_liveData.withColumnLayout(layout.$2)),
                  symbol: SizedBox(
                    width: 23,
                    height: 19,
                    child: Row(
                      children: [
                        for (final weight in layout.$2)
                          Expanded(
                            flex: weight.round(),
                            child: Container(
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: Colors.white,
                                  width: .8,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
            ] else ...[
              tool('Cell fill', Icons.format_color_fill, fill),
              tool(
                data.showBorders ? 'Hide borders' : 'Show borders',
                Icons.grid_on,
                () =>
                    update(_liveData.copyWith(showBorders: !data.showBorders)),
              ),
              if (_selection != TextDocGridSelection.table) ...[
                tool(
                  column ? 'Insert column left' : 'Insert row above',
                  column
                      ? Icons.keyboard_double_arrow_left
                      : Icons.vertical_align_top,
                  () => update(
                    _liveData.insertAxis(
                      column: column,
                      index: column ? _column : _row,
                    ),
                  ),
                ),
                tool(
                  column ? 'Insert column right' : 'Insert row below',
                  column
                      ? Icons.keyboard_double_arrow_right
                      : Icons.vertical_align_bottom,
                  () => update(
                    _liveData.insertAxis(
                      column: column,
                      index: (column ? _column : _row) + 1,
                    ),
                  ),
                ),
              ],
              tool(
                data.compact ? 'Comfortable cells' : 'Compact cells',
                Icons.compress,
                () => update(_liveData.copyWith(compact: !data.compact)),
              ),
            ],
            tool(
              _selection == TextDocGridSelection.table || data.isColumns
                  ? 'Delete table'
                  : column
                  ? 'Delete column'
                  : 'Delete row',
              Icons.delete_outline,
              () {
                if (_selection == TextDocGridSelection.table ||
                    data.isColumns) {
                  widget.onDelete();
                  return;
                }
                final next = _liveData.removeAxis(
                  column: column,
                  index: column ? _column : _row,
                );
                if (next == null) {
                  widget.onDelete();
                } else {
                  update(next);
                }
              },
              danger: true,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Focus(
    onFocusChange: (value) {
      _focus = value;
      widget.onFocusChanged(value);
    },
    onKeyEvent:
        (_, __) =>
            _focus
                ? KeyEventResult.skipRemainingHandlers
                : KeyEventResult.ignored,
    child: OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (context) {
        final media = MediaQuery.of(context);
        final box = _targetKey.currentContext?.findRenderObject();
        final preferredTop =
            box is RenderBox ? box.localToGlobal(Offset.zero).dy - 28 : 120.0;
        final minimum = media.padding.top + 98;
        final maximum = math.max(
          minimum,
          media.size.height -
              media.viewInsets.bottom -
              media.padding.bottom -
              100,
        );
        final correction = preferredTop.clamp(minimum, maximum) - preferredTop;
        return Positioned(
          top: 0,
          left: 0,
          child: CompositedTransformFollower(
            link: _link,
            showWhenUnlinked: false,
            targetAnchor: Alignment.topCenter,
            followerAnchor: Alignment.bottomCenter,
            offset: Offset(0, 16 + correction),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: math.min(340, MediaQuery.sizeOf(context).width - 16),
              ),
              child: toolbar(),
            ),
          ),
        );
      },
      child: CompositedTransformTarget(
        key: _targetKey,
        link: _link,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = math.max(
                constraints.maxWidth - 20,
                data.columnCount * (data.isColumns ? 76.0 : 96.0),
              );
              final weights = List.generate(
                data.columnCount,
                (c) =>
                    c < data.columnWeights.length ? data.columnWeights[c] : 1.0,
              );
              final total = weights.fold<double>(0, (a, b) => a + b);
              final pattern =
                  widget.searchQuery.trim().isEmpty
                      ? null
                      : searchPattern(widget.searchQuery);
              final grid = SizedBox(
                width: width + 20,
                child: Column(
                  children: [
                    SizedBox(
                      height: 22,
                      child: Row(
                        children: [
                          SizedBox(
                            width: 20,
                            child: IconButton(
                              key: ValueKey('grid_all_${data.id}'),
                              tooltip: 'Select table',
                              padding: EdgeInsets.zero,
                              icon: const Icon(
                                Icons.drag_indicator,
                                size: 18,
                                color: textDocBlue,
                              ),
                              onPressed:
                                  () => select(TextDocGridSelection.table),
                            ),
                          ),
                          for (var c = 0; c < data.columnCount; c++)
                            SizedBox(
                              width: width * weights[c] / total,
                              child: IconButton(
                                key: ValueKey('grid_column_${data.id}_$c'),
                                tooltip: 'Select column ${c + 1}',
                                padding: EdgeInsets.zero,
                                icon: Icon(
                                  Icons.more_horiz,
                                  size: 18,
                                  color:
                                      widget.selected
                                          ? textDocBlue
                                          : Colors.transparent,
                                ),
                                onPressed:
                                    () => select(
                                      TextDocGridSelection.column,
                                      column: c,
                                    ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    for (var r = 0; r < data.rows.length; r++)
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              width: 20,
                              child: IconButton(
                                key: ValueKey('grid_row_${data.id}_$r'),
                                tooltip: 'Select row ${r + 1}',
                                padding: EdgeInsets.zero,
                                icon: Icon(
                                  Icons.more_vert,
                                  size: 18,
                                  color:
                                      widget.selected
                                          ? textDocBlue
                                          : Colors.transparent,
                                ),
                                onPressed:
                                    () => select(
                                      TextDocGridSelection.row,
                                      row: r,
                                    ),
                              ),
                            ),
                            for (var c = 0; c < data.columnCount; c++)
                              SizedBox(
                                width: width * weights[c] / total,
                                child: _cell(r, c, pattern),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              );
              return SingleChildScrollView(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                child: grid,
              );
            },
          ),
        ),
      ),
    ),
  );
  Widget _cell(int r, int c, RegExp? pattern) {
    final key = '$r:$c';
    final controller = _controllers.putIfAbsent(
      key,
      () => TextEditingController(text: data.rows[r][c]),
    );
    final node = _nodes.putIfAbsent(key, () => FocusNode());
    final selected = includes(r, c);
    final fill = data.cellColors[key];
    final matches = pattern?.hasMatch(controller.text) ?? false;
    final textColor =
        matches
            ? AppColors.textOnSearchHighlight
            : fill == null
            ? Theme.of(context).colorScheme.onSurface
            : Color(fill).computeLuminance() > .45
            ? Colors.black87
            : Colors.white;
    return CustomPaint(
      foregroundPainter:
          data.isColumns
              ? _ColumnOutline(
                selected ? textDocBlue : Theme.of(context).dividerColor,
              )
              : null,
      child: Container(
        margin:
            data.isColumns
                ? const EdgeInsets.symmetric(horizontal: 6)
                : EdgeInsets.zero,
        constraints: BoxConstraints(
          minHeight:
              data.isColumns
                  ? 90
                  : data.compact
                  ? 40
                  : 54,
        ),
        decoration: BoxDecoration(
          color:
              matches
                  ? AppColors.searchHighlight
                  : fill != null
                  ? Color(fill)
                  : selected
                  ? textDocBlue.withValues(alpha: .09)
                  : Colors.transparent,
          border:
              data.isColumns
                  ? null
                  : Border.all(
                    color:
                        selected
                            ? textDocBlue
                            : data.showBorders
                            ? Theme.of(context).dividerColor
                            : Colors.transparent,
                    width: selected ? 1.3 : .6,
                  ),
          borderRadius: data.isColumns ? BorderRadius.circular(10) : null,
        ),
        child: TextField(
          key: ValueKey('grid_cell_${data.id}_${r}_$c'),
          controller: controller,
          focusNode: node,
          maxLines: null,
          minLines: 1,
          style: TextStyle(fontSize: 16, color: textColor),
          cursorColor: textDocBlue,
          scrollPadding: const EdgeInsets.only(top: 120, bottom: 100),
          decoration: const InputDecoration(
            isDense: true,
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          ),
          onTap: () => select(TextDocGridSelection.cell, row: r, column: c),
          onChanged: (value) => widget.onCellChanged(r, c, value),
        ),
      ),
    );
  }
}
