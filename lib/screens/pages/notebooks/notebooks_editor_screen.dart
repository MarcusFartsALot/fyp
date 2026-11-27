import '../../../widgets/common/jm_bottom_sheet.dart';
import '../../../widgets/common/jm_sheet_navigation.dart';
import '../../../widgets/pages/glasses_recording_host.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:open_filex/open_filex.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../data/notebook_element.dart';
import '../../../data/notebook_annotation_options.dart';
import '../../../data/notebook_ink_style.dart';
import '../../../data/notebook_model.dart';
import '../../../data/notebook_page_model.dart';
import '../../../data/notebook_page_settings.dart';
import '../../../services/notebook_export_service.dart';
import '../../../services/document_media.dart';
import '../../../search/search_controller.dart';
import '../../../search/search_models.dart';
import '../../../search/notebook_search.dart';
import '../../../widgets/notebook/notebook_search_sheet.dart';
import '../../../widgets/notebook/notebook_document_sheets.dart';
import '../../../widgets/notebook/notebook_page_browser.dart';
import '../../../widgets/notebook/notebook_presentation.dart';
import '../../../data/page_model.dart';
import '../../../providers/providers.dart';
import '../../../repositories/notebook_repository.dart';
import '../../../services/notebook_save_coordinator.dart';
import '../../../widgets/notebook/notebook_background.dart';
import '../../../widgets/notebook/notebook_canvas.dart';
import '../../../widgets/notebook/notebook_audio_sheet.dart';
import '../../../widgets/notebook/notebook_continuous_pages.dart';
import '../../../widgets/notebook/notebook_view_transform.dart';
import '../../../widgets/notebook/notebook_pages_sheet.dart';
import '../../../widgets/notebook/notebook_toolbar.dart';
import '../../../widgets/notebook/notebook_tool_sheets.dart';
import '../../../widgets/notebook/notebook_annotation_sheets.dart';
import '../../../widgets/notebook/notebook_mode_toolbar.dart';
import '../../../widgets/notebook/notebook_ruler.dart';
import '../../../widgets/notebook/notebook_shape_painter.dart';
import '../../../widgets/notebook/notebook_connector_geometry.dart';
import '../../../widgets/notebook/notebook_selection_toolbar.dart';
import '../../../widgets/notebook/notebook_laser_sheet.dart';
import '../../../widgets/notebook/notebook_text_editor.dart';
import '../../../widgets/pages/document_workspace.dart';
import '../../../widgets/search/search_match_widgets.dart';
import '../../../services/quicknote_attachment_storage.dart';
import '../../../widgets/pages/quicknote_original_sheet.dart';
import '../../../providers/ocr_provider.dart';
import '../../../providers/ai_notes_provider.dart';
import '../../../data/ai_notes.dart';
import '../../../services/ai_notes_canvas_layout.dart';
import '../../../services/ocr_canvas_text.dart';

class NotebooksEditorScreen extends StatelessWidget {
  const NotebooksEditorScreen({super.key, required this.page});

  final NotePage page;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    ButtonStyle whiteIcons(ButtonStyle? base) =>
        (base ?? const ButtonStyle()).copyWith(
          iconColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled) ||
                states.contains(WidgetState.selected)) {
              return base?.iconColor?.resolve(states) ??
                  base?.foregroundColor?.resolve(states);
            }
            return Colors.white;
          }),
        );
    return Theme(
      data:
          theme.brightness == Brightness.light
              ? theme
              : theme.copyWith(
                iconTheme: theme.iconTheme.copyWith(color: Colors.white),
                listTileTheme: theme.listTileTheme.copyWith(
                  iconColor: Colors.white,
                ),
                iconButtonTheme: IconButtonThemeData(
                  style: whiteIcons(theme.iconButtonTheme.style),
                ),
                menuButtonTheme: MenuButtonThemeData(
                  style: whiteIcons(theme.menuButtonTheme.style),
                ),
              ),
      child: _NotebookEditor(page: page),
    );
  }
}

class _NotebookEditor extends ConsumerStatefulWidget {
  const _NotebookEditor({required this.page});
  final NotePage page;

  @override
  ConsumerState<_NotebookEditor> createState() => _NotebooksEditorScreenState();
}

class _NotebooksEditorScreenState extends ConsumerState<_NotebookEditor>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  static const Uuid _uuid = Uuid();

  final GlobalKey _viewportKey = GlobalKey();
  final Map<String, GlobalKey> _pageRenderKeys = {};
  final ValueNotifier<Rect?> _selectionBounds = ValueNotifier(null);
  bool _selectionLayoutPending = false;
  bool _selectionGestureActive = false;
  GlobalKey _pageRenderKey(String id) =>
      _pageRenderKeys.putIfAbsent(id, GlobalKey.new);
  final NotebookPageNavigationController _pageNavigationController =
      NotebookPageNavigationController();
  final NotebookGestureSession _gestureSession = NotebookGestureSession();
  late final NotebookSaveCoordinator _saves;
  Notebook? _notebook;
  List<NotebookPage> _pages = [];
  List<NotebookPage> _allPages = [];
  bool _isExporting = false;
  bool _exportHandoff = false;
  NotebookExportControl? _exportControl;
  bool _ocrBusy = false;
  bool _aiBusy = false;
  String _exportProgress = '';
  List<NotebookElement> _elements = [];
  final Map<String, List<List<NotebookElement>>> _pageUndo = {};
  final Map<String, List<List<NotebookElement>>> _pageRedo = {};
  List<List<NotebookElement>> get _undo =>
      _pageUndo.putIfAbsent(_currentPageId ?? '', () => []);
  List<List<NotebookElement>> get _redo =>
      _pageRedo.putIfAbsent(_currentPageId ?? '', () => []);
  List<NotebookElement>? _interactionBefore;
  String? _currentPageId;
  SearchDestination? _lastSearchDestination;
  SearchDestination? _searchHighlight;
  final _searchParagraphKey = GlobalKey();
  late final AnimationController _searchHighlightOpacity;

  void _fadeSearchHighlight() {
    final destination = _searchHighlight;
    if (destination == null ||
        destination.title ||
        _searchHighlightOpacity.isAnimating) {
      return;
    }
    _searchHighlightOpacity
        .animateBack(
          0,
          duration:
              MediaQuery.disableAnimationsOf(context) ? Duration.zero : null,
          curve: Curves.easeOut,
        )
        .then((_) {
          if (mounted && identical(_searchHighlight, destination)) {
            setState(() => _searchHighlight = null);
          }
        });
  }

  TextRange? _searchRange(
    Iterable<NotebookElement> elements,
    SearchDestination destination,
  ) {
    final id = destination.notebookTextId;
    if (id == null || destination.query.isEmpty) return null;
    final element =
        elements
            .whereType<TextElement>()
            .where((element) => element.id == id)
            .firstOrNull;
    if (element == null) return null;
    final match =
        searchPattern(destination.query)
            .allMatches(notebookDisplayText(element))
            .skip(destination.occurrenceIndex)
            .firstOrNull;
    return match == null ? null : TextRange(start: match.start, end: match.end);
  }

  ({
    String elementId,
    TextRange range,
    Animation<double> opacity,
    GlobalKey paragraphKey,
  })?
  _textSearchHighlight(String pageId, List<NotebookElement> elements) {
    final destination = _searchHighlight;
    if (destination == null || destination.sheetId != pageId) return null;
    final range = _searchRange(elements, destination);
    if (range == null) return null;
    return (
      elementId: destination.notebookTextId!,
      range: range,
      opacity: _searchHighlightOpacity,
      paragraphKey: _searchParagraphKey,
    );
  }

  Future<void> _revealSearchMatch(
    SearchDestination destination,
    String sheetId,
  ) async {
    await _pageNavigationController.animateToPage(
      sheetId,
      matchY: destination.bounds.firstOrNull?.center.dy,
    );
    if (!mounted ||
        !identical(_searchHighlight, destination) ||
        _searchHighlightOpacity.isAnimating ||
        _currentPageId != sheetId) {
      return;
    }
    final paragraph = _searchParagraphKey.currentContext?.findRenderObject();
    final range = _searchRange(_elements, destination);
    if (paragraph is! RenderParagraph || !paragraph.hasSize || range == null) {
      return;
    }
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: range.start, extentOffset: range.end),
    );
    if (boxes.isEmpty) return;
    paragraph.showOnScreen(
      rect: boxes.first.toRect().inflate(16),
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
    );
  }

  void _applySearchDestination(SearchDestination? destination) {
    final sheetId = destination?.sheetId;
    if (destination == null ||
        identical(destination, _lastSearchDestination) ||
        destination.documentId != widget.page.id ||
        (sheetId != null && !_pages.any((p) => p.id == sheetId))) {
      return;
    }
    _lastSearchDestination = destination;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!identical(ref.read(searchDestinationProvider), destination)) return;
      // Consume this request so reopening the document later doesn't jump back
      // to an old search result. New searches get a fresh destination object.
      ref.read(searchDestinationProvider.notifier).state = null;
      _searchHighlightOpacity.value = 1;
      setState(() => _searchHighlight = destination);
      if (sheetId == null) return;
      _activatePage(sheetId);
      unawaited(_revealSearchMatch(destination, sheetId));
    });
  }

  String? _selectedElementId;
  String? _snapshotSignature;
  NotebookTool _tool = NotebookTool.pen;
  Color _color = Colors.black;
  NotebookEraserOptions _eraser = const NotebookEraserOptions();
  double get _eraserSize => _eraser.size;
  NotebookTool _lastWritingTool = NotebookTool.pen;
  TextElement _textDefaults = const TextElement(
    id: 'text-default',
    x: 0,
    y: 0,
    width: .5,
    height: .12,
    zIndex: 0,
    fontFamily: 'Roboto',
  );
  ShapeElement _shapeDefaults = const ShapeElement(
    id: 'shape-default',
    x: 0,
    y: 0,
    width: .25,
    height: .15,
    zIndex: 0,
  );
  String? _editingTextId;
  bool _textIsNew = false;
  bool _rulerVisible = false;
  final Map<String, ValueNotifier<NotebookRuler>> _rulers = {};
  ValueNotifier<NotebookRuler> _rulerFor(String id) =>
      _rulers.putIfAbsent(id, () => ValueNotifier(const NotebookRuler()));
  NotebookLaserMode _laserMode = NotebookLaserMode.dot;
  NotebookElement? _clipboard;
  NotebookElement? get _selected =>
      _elements.where((e) => e.id == _selectedElementId).firstOrNull;
  TextElement get _textTarget =>
      _selected is TextElement ? _selected as TextElement : _textDefaults;
  ShapeElement get _shapeTarget =>
      _selected is ShapeElement ? _selected as ShapeElement : _shapeDefaults;
  bool _isImporting = false;
  bool _readingMode = true;
  bool _isLeaving = false;
  bool _canPop = false;
  final Map<NotebookTool, NotebookToolOptions> _toolOptions = {
    NotebookTool.pen: const NotebookToolOptions(),
    NotebookTool.pencil: const NotebookToolOptions(width: 2),
    NotebookTool.highlighter: const NotebookToolOptions(width: 18),
    NotebookTool.eraser: const NotebookToolOptions(width: 24),
  };
  NotebookToolOptions _optionsFor(NotebookTool tool) =>
      _toolOptions[tool] ?? const NotebookToolOptions();
  final List<Color> _colorHistory = [];
  final Map<NotebookTool, Color> _inkColors = {
    NotebookTool.highlighter: const Color(0xFFFFEB3B),
  };
  double get _zoomScale => _pageNavigationController.scale;

  NotebookPage? get _currentPage {
    final id = _currentPageId;
    if (id == null) return null;
    for (final page in _pages) {
      if (page.id == id) return page;
    }
    return null;
  }

  String get _displayTitle =>
      DocumentWorkspaceScope.maybeOf(context)?.pages
          .where((page) => page.id == widget.page.id)
          .firstOrNull
          ?.displayTitle ??
      widget.page.displayTitle;

  int get _nextZIndex =>
      _elements.fold<int>(
        0,
        (highest, element) => math.max(highest, element.zIndex),
      ) +
      1;

  @override
  void initState() {
    super.initState();
    _searchHighlightOpacity = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
      value: 1,
    );
    WidgetsBinding.instance.addObserver(this);
    _pageNavigationController.addListener(_scheduleSelectionLayout);
    final repository = ref.read(notebookRepositoryProvider);
    final notePage = widget.page;
    _saves = NotebookSaveCoordinator(
      write:
          (id, elements) => repository.updateElements(
            page: notePage,
            notebookPageId: id,
            elements: elements,
          ),
    )..addListener(_saveStateChanged);
  }

  @override
  void dispose() {
    _searchHighlightOpacity.dispose();
    _exportControl?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _saves.removeListener(_saveStateChanged);
    _saves.dispose();
    _selectionBounds.dispose();
    for (final ruler in _rulers.values) {
      ruler.dispose();
    }
    _pageNavigationController.removeListener(_scheduleSelectionLayout);
    _pageNavigationController.dispose();
    super.dispose();
  }

  void _saveStateChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _finishTextEditing();
      _endInteraction();
      unawaited(_saves.flush());
    }
  }

  void _adoptSnapshot(NotebookSnapshot snapshot) {
    final signature =
        '${snapshot.notebook.updatedAt.toIso8601String()}:'
        '${snapshot.pages.map((page) => '${page.id}:${page.revision}:${page.pageNumber}').join('|')}';
    if (_snapshotSignature == signature) return;
    _snapshotSignature = signature;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _snapshotSignature != signature) return;
      final previousPageId = _currentPageId;
      setState(() {
        _notebook = snapshot.notebook;
        _allPages = snapshot.pages;
        _pages =
            snapshot.pages
                .where(
                  (page) =>
                      !NotebookPageSettings.of(
                        _saves.pendingFor(page.id) ?? page.elements,
                      ).trashed,
                )
                .map((page) {
                  final draft = _saves.pendingFor(page.id);
                  return draft == null ? page : page.copyWith(elements: draft);
                })
                .toList();
        _pages = [
          for (var i = 0; i < _pages.length; i++)
            _pages[i].copyWith(pageNumber: i + 1),
        ];
        _currentPageId =
            _pages.any((page) => page.id == previousPageId)
                ? previousPageId
                : _pages.firstOrNull?.id;
        if (_currentPageId != previousPageId) {
          _selectedElementId = null;
          _interactionBefore = null;
          _editingTextId = null;
        }
        if (_interactionBefore == null) {
          _elements = List<NotebookElement>.from(
            _currentPage?.elements ?? const [],
          );
        }
      });
    });
  }

  void _recordHistory() {
    if (_interactionBefore != null) return;
    _undo.add(_cloneElements(_elements));
    if (_undo.length > 80) _undo.removeAt(0);
    _redo.clear();
  }

  void _undoEdit() {
    _finishTextEditing();
    if (_undo.isEmpty || _interactionBefore != null) return;
    setState(() {
      _redo.add(_cloneElements(_elements));
      _elements = _undo.removeLast();
      _selectedElementId = null;
    });
    _scheduleSave();
  }

  void _redoEdit() {
    _finishTextEditing();
    if (_redo.isEmpty || _interactionBefore != null) return;
    setState(() {
      _undo.add(_cloneElements(_elements));
      _elements = _redo.removeLast();
      _selectedElementId = null;
    });
    _scheduleSave();
  }

  void _scheduleSave() {
    if (_currentPageId == null || _interactionBefore != null) return;
    _cacheCurrentPageElements();
    _saves.stage(_currentPageId!, _elements);
  }

  void _beginInteraction() {
    _interactionBefore ??= _cloneElements(_elements);
  }

  void _endInteraction() {
    final before = _interactionBefore;
    _interactionBefore = null;
    if (before == null ||
        jsonEncode(before.map((e) => e.toJson()).toList()) ==
            jsonEncode(_elements.map((e) => e.toJson()).toList())) {
      return;
    }
    _undo.add(before);
    if (_undo.length > 80) _undo.removeAt(0);
    _redo.clear();
    _scheduleSave();
  }

  void _cancelInteraction() {
    final before = _interactionBefore;
    _interactionBefore = null;
    if (before != null) setState(() => _elements = before);
  }

  Future<bool> _flushSave() async {
    _finishTextEditing();
    _endInteraction();
    final success = await _saves.flush();
    if (!success && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not save on this device; your edits are still here; Tap Retry',
          ),
        ),
      );
    }
    return success;
  }

  void _addStroke(StrokeElement stroke) {
    _recordHistory();
    setState(() {
      _elements = [..._elements, stroke];
      _selectedElementId = null;
    });
    _scheduleSave();
  }

  void _deleteElement(String id) {
    if (!_elements.any((element) => element.id == id)) return;
    _recordHistory();
    setState(() {
      _elements = _elements.where((element) => element.id != id).toList();
      if (_selectedElementId == id) _selectedElementId = null;
    });
    _scheduleSave();
  }

  void _replaceErasedInk(List<NotebookElement> elements) {
    setState(() {
      _elements = elements;
      _selectedElementId = null;
    });
    // The canvas commits the entire gesture through _endInteraction, so one
    // undo restores every fragment that was cut during this eraser sweep.
  }

  void _canvasTapped(Offset point) {
    if (_tool == NotebookTool.text) {
      _finishTextEditing();
      final element = _textDefaults.copyWith(
        id: _uuid.v4(),
        x: point.dx.clamp(0, .85),
        y: point.dy.clamp(0, .9),
        width: math.min(.5, 1 - point.dx.clamp(0, .85)),
        height: .1,
        zIndex: _nextZIndex,
        text: '',
        rotation: 0,
        locked: false,
      );
      _editText(element.id, draft: element);
    } else if (_tool == NotebookTool.shape) {
      _addShape(
        _shapeDefaults.copyWith(
          id: _uuid.v4(),
          x: point.dx.clamp(0, .7),
          y: point.dy.clamp(0, .8),
          width: .25,
          height: .15,
          zIndex: _nextZIndex,
          rotation: 0,
          flipX: false,
          flipY: false,
        ),
      );
    } else if (_isSelectionMode) {
      setState(() => _selectedElementId = null);
    }
  }

  bool get _isSelectionMode => [
    NotebookTool.select,
    NotebookTool.image,
    NotebookTool.element,
  ].contains(_tool);

  Future<void> _editText(String id, {TextElement? draft}) async {
    if (_editingTextId == id) return;
    _finishTextEditing();
    final element =
        draft ??
        _elements.whereType<TextElement>().where((e) => e.id == id).firstOrNull;
    if (element == null) return;
    _beginInteraction();
    setState(() {
      if (draft != null) _elements = [..._elements, element];
      _editingTextId = id;
      _textIsNew = draft != null;
      _selectedElementId = id;
      _tool = NotebookTool.text;
      _textDefaults = element.copyWith(locked: false);
    });
  }

  void _finishTextEditing({bool save = true}) {
    if (_editingTextId == null) return;
    final id = _editingTextId;
    final isNew = _textIsNew;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _editingTextId = null;
      _textIsNew = false;
    });
    if (!save) {
      _cancelInteraction();
      setState(() => _selectedElementId = null);
      return;
    }
    final text =
        _elements.whereType<TextElement>().where((e) => e.id == id).firstOrNull;
    if (isNew && (text == null || text.text.trim().isEmpty)) {
      setState(() {
        _elements = _elements.where((e) => e.id != id).toList();
        _selectedElementId = null;
      });
    }
    _endInteraction();
  }

  TextElement _fitText(TextElement text) {
    final ratio =
        _notebook == null || _currentPage == null
            ? 1 / math.sqrt2
            : _pageRatio(_notebook!, _currentPage!);
    final paperHeight = 400 / ratio;
    final painter = TextPainter(
      text: notebookTextSpan(text, 1, text.text.isEmpty ? ' ' : null),
      textDirection: TextDirection.ltr,
    )..layout(
      // Reserve room for the editable caret so wrapping matches the text field.
      maxWidth: math.max(16, text.width * 400 - text.boxStyle.padding * 2 - 4),
    );
    final height = ((painter.height + text.boxStyle.padding * 2 + 8) /
            paperHeight)
        .clamp(.04, math.max(.04, 1 - text.y));
    painter.dispose();
    return text.copyWith(height: height.toDouble());
  }

  void _updateTextContent(String id, String text) {
    final index = _elements.indexWhere((e) => e.id == id);
    if (index < 0 || _elements[index] is! TextElement) return;
    setState(() {
      final next = List<NotebookElement>.from(_elements);
      next[index] = _fitText(
        (_elements[index] as TextElement).copyWith(text: text),
      );
      _elements = next;
    });
  }

  void _updateTextStyle(TextElement text) {
    // Toolbar callbacks can arrive before the next frame after a keystroke.
    // Apply formatting to the latest content, preserving text and geometry.
    final current =
        _elements
            .whereType<TextElement>()
            .where((e) => e.id == text.id)
            .firstOrNull;
    final value = _fitText(
      current == null
          ? text
          : current.copyWith(
            fontFamily: text.fontFamily,
            fontSize: text.fontSize,
            color: text.color,
            bold: text.bold,
            italic: text.italic,
            underline: text.underline,
            strikethrough: text.strikethrough,
            alignment: text.alignment,
            listStyle: text.listStyle,
            headingLevel: text.headingLevel,
            paragraphHeadings:
                text.copyWith(text: current.text).paragraphHeadings,
            locked: text.locked,
            boxStyle: text.boxStyle,
          ),
    );
    setState(() {
      _textDefaults = value.copyWith(
        locked: false,
        paragraphHeadings: const {},
      );
      final index = _elements.indexWhere((e) => e.id == text.id);
      if (index >= 0) {
        final next = List<NotebookElement>.from(_elements);
        next[index] = value;
        _elements = next;
      }
    });
  }

  void _addShape(ShapeElement shape) {
    _recordHistory();
    setState(() {
      _elements = [..._elements, shape];
      _selectedElementId = shape.id;
    });
    _scheduleSave();
  }

  void _updateShapeStyle(ShapeElement shape) {
    setState(() {
      _shapeDefaults = shape.copyWith(isStamp: false);
      final index = _elements.indexWhere((e) => e.id == shape.id);
      if (index >= 0) {
        final next = List<NotebookElement>.from(_elements);
        next[index] = shape;
        _elements = next;
      }
    });
  }

  void _rotateElement(String id, double angle) {
    final index = _elements.indexWhere((e) => e.id == id);
    if (index < 0) return;
    final item = _elements[index];
    final next = switch (item) {
      TextElement e when !e.locked => e.copyWith(rotation: angle),
      ShapeElement e => e.copyWith(rotation: angle),
      _ => item,
    };
    setState(() {
      _elements = List.of(_elements)..[index] = next;
    });
  }

  void _resizeFrom(String id, Offset delta, String corner) {
    final index = _elements.indexWhere((e) => e.id == id);
    if (index < 0) return;
    final item = _elements[index];
    if (item is! TextElement &&
        item is! ShapeElement &&
        item is! ImageElement) {
      return;
    }
    if (item is TextElement && item.locked) return;
    final json = item.toJson();
    final ratio =
        _notebook == null || _currentPage == null
            ? 1 / math.sqrt2
            : _pageRatio(_notebook!, _currentPage!);
    const paperWidth = 400.0;
    final paperHeight = 400 / ratio;
    final x = (json['x'] as num).toDouble() * paperWidth,
        y = (json['y'] as num).toDouble() * paperHeight;
    final width = (json['width'] as num).toDouble() * paperWidth,
        height = (json['height'] as num).toDouble() * paperHeight;
    final angle = (json['rotation'] as num? ?? 0).toDouble();
    final sx = corner.endsWith('Left') ? -1.0 : 1.0,
        sy = corner.startsWith('top') ? -1.0 : 1.0;
    final newWidth = (width + delta.dx * paperWidth * sx).clamp(
      2.0,
      paperWidth,
    );
    final newHeight = (height + delta.dy * paperHeight * sy).clamp(
      2.0,
      paperHeight,
    );
    Offset rotate(Offset p) => Offset(
      p.dx * math.cos(angle) - p.dy * math.sin(angle),
      p.dx * math.sin(angle) + p.dy * math.cos(angle),
    );
    final fixed =
        Offset(x + width / 2, y + height / 2) +
        rotate(Offset(-sx * width / 2, -sy * height / 2));
    final center =
        fixed - rotate(Offset(-sx * newWidth / 2, -sy * newHeight / 2));
    json['x'] =
        (center.dx - newWidth / 2).clamp(0, paperWidth - newWidth) / paperWidth;
    json['y'] =
        (center.dy - newHeight / 2).clamp(0, paperHeight - newHeight) /
        paperHeight;
    json['width'] = newWidth / paperWidth;
    json['height'] = newHeight / paperHeight;
    setState(
      () =>
          _elements = List.of(_elements)
            ..[index] = NotebookElement.fromJson(json),
    );
  }

  void _moveElement(String id, Offset delta) {
    final index = _elements.indexWhere((element) => element.id == id);
    if (index < 0) return;
    final element = _elements[index];
    final updated = switch (element) {
      TextElement value => value.copyWith(
        x: (value.x + delta.dx).clamp(0, 1 - value.width),
        y: (value.y + delta.dy).clamp(0, 1 - value.height),
      ),
      ImageElement value => value.copyWith(
        x: (value.x + delta.dx).clamp(0, 1 - value.width),
        y: (value.y + delta.dy).clamp(0, 1 - value.height),
      ),
      ShapeElement value => value.copyWith(
        x: (value.x + delta.dx).clamp(0, 1 - value.width),
        y: (value.y + delta.dy).clamp(0, 1 - value.height),
      ),
      StrokeElement value when value.points.isNotEmpty => _moveStroke(
        value,
        delta,
      ),
      _ => element,
    };
    setState(() {
      final next = List<NotebookElement>.from(_elements);
      next[index] = updated;
      _elements = next;
    });
  }

  void _resizeElement(String id, Offset delta) {
    final index = _elements.indexWhere((element) => element.id == id);
    if (index < 0) return;
    final element = _elements[index];
    final updated = switch (element) {
      TextElement value => value.copyWith(
        width: (value.width + delta.dx).clamp(
          math.min(.08, 1 - value.x),
          1 - value.x,
        ),
        height: (value.height + delta.dy).clamp(
          math.min(.05, 1 - value.y),
          1 - value.y,
        ),
      ),
      ImageElement value => value.copyWith(
        width: (value.width + delta.dx).clamp(
          math.min(.08, 1 - value.x),
          1 - value.x,
        ),
        height: (value.height + delta.dy).clamp(
          math.min(.05, 1 - value.y),
          1 - value.y,
        ),
      ),
      ShapeElement value => value.copyWith(
        width: (value.width + delta.dx).clamp(
          math.min(.05, 1 - value.x),
          1 - value.x,
        ),
        height: (value.height + delta.dy).clamp(
          math.min(.05, 1 - value.y),
          1 - value.y,
        ),
      ),
      _ => element,
    };
    setState(() {
      final next = List<NotebookElement>.from(_elements);
      next[index] = updated;
      _elements = next;
    });
  }

  Future<void> _insertImage() async {
    final currentPage = _currentPage;
    if (currentPage == null) return;
    try {
      final sourcePath = (await pickDocumentImage())?.path;
      if (sourcePath == null || !mounted) return;
      await checkDocumentImage(sourcePath);
      if (!mounted || !_pages.any((page) => page.id == currentPage.id)) return;
      final assetId = _uuid.v4();
      final repository = ref.read(notebookRepositoryProvider);
      final localPath = await repository.cacheImage(
        page: widget.page,
        notebookPageId: currentPage.id,
        sourcePath: sourcePath,
        assetId: assetId,
      );
      if (!mounted || !_pages.any((page) => page.id == currentPage.id)) return;
      _activatePage(currentPage.id);
      final storagePath = repository.imageStoragePath(
        page: widget.page,
        notebookPageId: currentPage.id,
        assetId: assetId,
        localPath: localPath,
      );
      final element = ImageElement(
        id: _uuid.v4(),
        assetId: assetId,
        localPath: localPath,
        storagePath: storagePath,
        x: .15,
        y: .2,
        width: .5,
        height: .3,
        zIndex: _nextZIndex,
      );
      _recordHistory();
      setState(() {
        _elements = [..._elements, element];
        _selectedElementId = element.id;
        _tool = NotebookTool.image;
      });
      _scheduleSave();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not insert this image; try another file'),
          ),
        );
      }
    }
  }

  void _deleteSelected() {
    final id = _selectedElementId;
    if (id != null) _deleteElement(id);
  }

  void _cacheCurrentPageElements() {
    final currentPageId = _currentPageId;
    if (currentPageId == null) return;
    final index = _pages.indexWhere((page) => page.id == currentPageId);
    if (index < 0) return;
    if (listEquals(_pages[index].elements, _elements)) return;
    final next = List<NotebookPage>.from(_pages);
    // The editor replaces elements when they change. Share the existing ink
    // points when switching pages instead of serializing them during a scroll.
    next[index] = next[index].copyWith(elements: List.unmodifiable(_elements));
    _pages = next;
  }

  /// Changes the editing target without moving the document viewport.
  ///
  /// Pending edits for the previous page are captured before the active page
  /// changes. The repository write remains serialized through [_saves], so
  /// quickly scrolling across pages cannot save one page's elements into
  /// another page.
  void _activatePage(String pageId) {
    if (pageId == _currentPageId || !_pages.any((page) => page.id == pageId)) {
      return;
    }
    _finishTextEditing();
    _endInteraction();
    if (_saves.hasPendingEdits) unawaited(_saves.flush());
    setState(() {
      _cacheCurrentPageElements();
      final page = _pages.firstWhere((value) => value.id == pageId);
      _currentPageId = page.id;
      _elements = List<NotebookElement>.from(
        _saves.pendingFor(page.id) ?? page.elements,
      );
      _selectedElementId = null;
    });
  }

  Future<void> _switchPage(String pageId, {bool scrollToPage = true}) async {
    _activatePage(pageId);
    if (scrollToPage) {
      await _pageNavigationController.animateToPage(pageId);
    }
  }

  void _activatePageForInteraction(String pageId) {
    if (pageId != _currentPageId) _activatePage(pageId);
  }

  Future<void> _addPage() async {
    final template = await _chooseTemplate(
      _notebook?.defaultPaperTemplate ?? PaperTemplate.blank,
      title: 'New page template',
    );
    if (template == null || !mounted) return;
    if (!await _flushSave() || !mounted) return;
    final newPage = await ref
        .read(notebookRepositoryProvider)
        .createNotebookPage(page: widget.page, paperTemplate: template);
    if (!mounted) return;
    setState(() {
      _pages = [..._pages.where((page) => page.id != newPage.id), newPage];
      _currentPageId = newPage.id;
      _elements = const [];
      _selectedElementId = null;
      _undo.clear();
      _redo.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_pageNavigationController.animateToPage(newPage.id));
      }
    });
  }

  Future<void> _changeTemplate(String pageId) async {
    final page = _pages.where((page) => page.id == pageId).firstOrNull;
    if (page == null || page.backgroundType != NotebookBackgroundType.paper) {
      return;
    }
    final template = await _chooseTemplate(
      page.paperTemplate ?? PaperTemplate.blank,
      title: 'Paper template',
    );
    if (template == null || !mounted) return;
    if (!await _flushSave() || !mounted) return;
    await ref
        .read(notebookRepositoryProvider)
        .updatePageTemplate(
          page: widget.page,
          notebookPage: page,
          paperTemplate: template,
        );
  }

  Future<PaperTemplate?> _chooseTemplate(
    PaperTemplate initial, {
    required String title,
  }) => showDialog<PaperTemplate>(
    context: context,
    builder:
        (dialogContext) => SimpleDialog(
          title: Text(title),
          children:
              PaperTemplate.values
                  .map(
                    (template) => SimpleDialogOption(
                      onPressed: () => Navigator.pop(dialogContext, template),
                      child: Row(
                        children: [
                          Expanded(child: Text(template.label)),
                          if (template == initial) const Icon(Icons.check),
                        ],
                      ),
                    ),
                  )
                  .toList(),
        ),
  );

  Future<void> _deletePage(String pageId) async {
    final page = _pages.where((page) => page.id == pageId).firstOrNull;
    if (page == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: Text('Delete page ${page.pageNumber}?'),
            content: const Text(
              'Its drawing, text, and images will be removed',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Delete'),
              ),
            ],
          ),
    );
    if (confirmed != true || !mounted) return;
    if (!await _flushSave() || !mounted) return;
    try {
      await ref
          .read(notebookRepositoryProvider)
          .deleteNotebookPage(page: widget.page, notebookPage: page);
    } on StateError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  Future<void> _showPageOrganizer() async {
    final ordered = List<NotebookPage>.from(_pages);
    final result = await showDialog<List<String>>(
      context: context,
      builder:
          (dialogContext) => StatefulBuilder(
            builder:
                (context, setDialogState) => AlertDialog(
                  title: const Text('Reorder pages'),
                  content: SizedBox(
                    width: 360,
                    height: 420,
                    child: ReorderableListView.builder(
                      itemCount: ordered.length,
                      onReorder: (oldIndex, newIndex) {
                        setDialogState(() {
                          if (newIndex > oldIndex) newIndex--;
                          final moved = ordered.removeAt(oldIndex);
                          ordered.insert(newIndex, moved);
                        });
                      },
                      itemBuilder:
                          (context, index) => ListTile(
                            key: ValueKey(ordered[index].id),
                            leading: const Icon(Icons.drag_handle),
                            title: Text('Page ${index + 1}'),
                            subtitle: Text(
                              ordered[index].backgroundType ==
                                      NotebookBackgroundType.pdf
                                  ? 'PDF page ${ordered[index].pdfPageNumber}'
                                  : ordered[index].paperTemplate?.label ??
                                      'Paper',
                            ),
                          ),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed:
                          () => Navigator.pop(
                            dialogContext,
                            ordered.map((page) => page.id).toList(),
                          ),
                      child: const Text('Save order'),
                    ),
                  ],
                ),
          ),
    );
    if (result == null || !mounted) return;
    if (!await _flushSave() || !mounted) return;
    await ref
        .read(notebookRepositoryProvider)
        .reorderNotebookPages(
          page: widget.page,
          orderedPageIds: [
            ...result,
            ..._allPages
                .where((p) => NotebookPageSettings.of(p.elements).trashed)
                .map((p) => p.id),
          ],
        );
  }

  Future<void> _showPages() async {
    final notebook = _notebook;
    final currentPageId = _currentPageId;
    if (notebook == null || currentPageId == null || _pages.isEmpty) return;
    _cacheCurrentPageElements();
    await showJMBottomSheet<void>(
      useNotebookColors: true,
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder:
          (sheetContext) => NotebookPagesSheet(
            notebook: notebook,
            pages: List<NotebookPage>.unmodifiable(_pages),
            currentPageId: currentPageId,
            onPageSelected: _switchPage,
            onAddPage: _addPage,
            onReorderPages: _showPageOrganizer,
            onDeletePage: _deletePage,
            onChangeTemplate: _changeTemplate,
            onEditPage: (pageId) async {
              await _switchPage(pageId);
              if (mounted) setState(() => _readingMode = false);
            },
          ),
    );
  }

  Future<void> _showAudio() async {
    final notebook = _notebook;
    if (notebook == null) return;
    await GlassesRecordingHost.openAudioPanel(context, (connection) async {
      if (!mounted) return;
      await showJMBottomSheet<void>(
        useNotebookColors: true,
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder:
            (sheetContext) => NotebookAudioSheet(
              notebookId: notebook.pageId,
              connection: connection,
            ),
      );
    });
  }

  Future<void> _importPdf() async {
    if (_notebook?.importedPdfPath != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This notebook already has a PDF')),
      );
      return;
    }
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    final sourcePath = result?.files.single.path;
    if (sourcePath == null || !mounted) return;
    if (!await _flushSave() || !mounted) return;
    setState(() => _isImporting = true);
    try {
      await ref
          .read(notebookRepositoryProvider)
          .importPdf(page: widget.page, sourcePath: sourcePath);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not import PDF: $error')));
      }
    } finally {
      if (mounted) setState(() => _isImporting = false);
    }
  }

  Future<void> _showNotebookSettings() async {
    final notebook = _notebook;
    if (notebook == null) return;
    var size = notebook.size ?? 'A4';
    var orientation = notebook.orientation;
    var template = notebook.defaultPaperTemplate;
    final shouldSave = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => StatefulBuilder(
            builder:
                (context, setDialogState) => AlertDialog(
                  title: const Text('Notebook settings'),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DropdownButtonFormField<String>(
                        initialValue: size,
                        decoration: const InputDecoration(
                          labelText: 'Paper size',
                        ),
                        items:
                            const ['A4', 'A5', 'Letter']
                                .map(
                                  (value) => DropdownMenuItem(
                                    value: value,
                                    child: Text(value),
                                  ),
                                )
                                .toList(),
                        onChanged:
                            (value) =>
                                setDialogState(() => size = value ?? 'A4'),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<NotebookOrientation>(
                        initialValue: orientation,
                        decoration: const InputDecoration(
                          labelText: 'Orientation',
                        ),
                        items:
                            NotebookOrientation.values
                                .map(
                                  (value) => DropdownMenuItem(
                                    value: value,
                                    child: Text(
                                      value == NotebookOrientation.portrait
                                          ? 'Portrait'
                                          : 'Landscape',
                                    ),
                                  ),
                                )
                                .toList(),
                        onChanged:
                            (value) => setDialogState(
                              () =>
                                  orientation =
                                      value ?? NotebookOrientation.portrait,
                            ),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<PaperTemplate>(
                        initialValue: template,
                        decoration: const InputDecoration(
                          labelText: 'Default new-page paper',
                        ),
                        items:
                            PaperTemplate.values
                                .map(
                                  (value) => DropdownMenuItem(
                                    value: value,
                                    child: Text(value.label),
                                  ),
                                )
                                .toList(),
                        onChanged:
                            (value) => setDialogState(
                              () => template = value ?? PaperTemplate.blank,
                            ),
                      ),
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dialogContext, true),
                      child: const Text('Save'),
                    ),
                  ],
                ),
          ),
    );
    if (shouldSave != true || !mounted) return;
    await ref
        .read(notebookRepositoryProvider)
        .updateNotebookSettings(
          page: widget.page,
          size: size,
          orientation: orientation,
          defaultPaperTemplate: template,
        );
  }

  void _setTool(NotebookTool tool) {
    _finishTextEditing();
    setState(() {
      _readingMode = false;
      _tool = tool;
      if (isWritingTool(tool)) _lastWritingTool = tool;
      _color = _inkColors[tool] ?? Colors.black;
      if (!(tool == NotebookTool.text && _selected is TextElement) &&
          !(tool == NotebookTool.shape && _selected is ShapeElement) &&
          tool != NotebookTool.select) {
        _selectedElementId = null;
      }
    });
    if (tool == NotebookTool.image) _insertImage();
    if (tool == NotebookTool.element) _showElements();
  }

  void _setReadOnly(bool value) {
    _finishTextEditing();
    _endInteraction();
    setState(() {
      _readingMode = value;
      _selectedElementId = null;
    });
  }

  void _showToolSettings(NotebookTool tool, {bool thicknessOnly = false}) {
    if (tool == NotebookTool.eraser) {
      _setTool(tool);
      _showContextPanel(thicknessOnly ? 'eraser_advanced' : 'eraser_type');
      return;
    }
    if (!isWritingTool(tool)) {
      _showContextPanel(switch (tool) {
        NotebookTool.text => 'text_font',
        NotebookTool.shape => 'shape_stroke',
        NotebookTool.element => 'elements',
        NotebookTool.image => 'image',
        NotebookTool.laser => 'laser',
        _ => 'tools',
      });
      return;
    }
    _setTool(tool);
    showNotebookSheet<void>(
      context,
      NotebookToolSettingsSheet(
        tool: tool,
        options: _optionsFor(tool),
        thicknessOnly: thicknessOnly,
        onChanged: (options) {
          if (mounted) setState(() => _toolOptions[tool] = options);
        },
      ),
    );
  }

  void _showTools() => showNotebookSheet<void>(
    context,
    NotebookToolsSheet(
      selected: _tool,
      pen: _optionsFor(NotebookTool.pen).inkStyle.pen,
      onSelected:
          (tool) =>
              _setTool(tool == NotebookTool.pen ? _lastWritingTool : tool),
      rulerVisible: _rulerVisible,
      onRuler: () => setState(() => _rulerVisible = !_rulerVisible),
      onAudio: () {
        if (mounted) _showAudio();
      },
      onImageToText: () {
        if (mounted) unawaited(_imageToText());
      },
    ),
  );
  Future<void> _showAskAi() async {
    final notebook = _notebook;
    final page = _currentPage;
    if (notebook == null || page == null || _aiBusy || _ocrBusy) return;
    _finishTextEditing();
    _endInteraction();
    setState(() => _aiBusy = true);
    try {
      await ref
          .read(aiNotesFlowProvider)
          .run(
            context,
            documentId: widget.page.id,
            userId: widget.page.userId,
            title: widget.page.pageTitle ?? 'this document',
            onSave: (detailContext, result) async {
              if (!mounted ||
                  ref.read(currentUserProvider)?.id != widget.page.userId ||
                  result.documentId != widget.page.id) {
                throw const AiNotesException(
                  'This document or account is no longer open',
                );
              }
              if (!await _flushSave()) {
                throw const AiNotesException(
                  'Save your current page before adding the AI notes',
                );
              }
              if (!mounted) throw const AiNotesCancelled();
              if (_pages.any(
                (page) => page.elements.any(
                  (element) => element.id.startsWith('ai-${result.jobId}-'),
                ),
              )) {
                return;
              }
              Widget pagePicker(
                BuildContext sheetContext,
              ) => NotebookSettingsSheet(
                title: 'Choose a page',
                showBackButton: true,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: Text(
                      'Notes are added after existing content. Longer summaries continue on new pages after your selection.',
                    ),
                  ),
                  for (final target in _pages.where(
                    (page) =>
                        page.deletedAt == null &&
                        !NotebookPageSettings.of(page.elements).trashed,
                  ))
                    ListTile(
                      key: ValueKey('summary_target_${target.id}'),
                      leading: const Icon(Icons.description_outlined),
                      title: Text('Page ${target.pageNumber}'),
                      subtitle:
                          NotebookPageSettings.of(
                                target.elements,
                              ).outline.isEmpty
                              ? null
                              : Text(
                                NotebookPageSettings.of(
                                  target.elements,
                                ).outline,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                      trailing:
                          target.id == _currentPageId
                              ? const Icon(Icons.check_rounded)
                              : null,
                      onTap: () => Navigator.pop(sheetContext, target.id),
                    ),
                ],
              );
              Future<String?> choosePage() {
                if (!detailContext.mounted) throw const AiNotesCancelled();
                if (detailContext
                        .findAncestorWidgetOfExactType<JmSheetNavigator>() !=
                    null) {
                  return pushJmSheetPage<String>(detailContext, pagePicker);
                }
                return showNotebookSheet<String>(
                  detailContext,
                  Builder(builder: pagePicker),
                );
              }

              if (ref.read(currentUserProvider)?.id != widget.page.userId) {
                throw const AiNotesException(
                  'Your account changed. Reopen AI study notes.',
                );
              }
              final targetId = await choosePage();
              if (targetId == null || !mounted) throw const AiNotesCancelled();
              if (ref.read(currentUserProvider)?.id != widget.page.userId) {
                throw const AiNotesException(
                  'Your account changed. Reopen AI study notes.',
                );
              }
              final target =
                  _pages.where((page) => page.id == targetId).firstOrNull;
              if (target == null) {
                throw const AiNotesException(
                  'The selected page is no longer available.',
                );
              }
              final now = DateTime.now().toUtc();
              final prototype = NotebookPage.paper(
                id: 'layout',
                notebookId: widget.page.id,
                pageNumber: 1,
                paperTemplate: notebook.defaultPaperTemplate,
                now: now,
              );
              final content = layoutAiNotes(
                result,
                pageAspectRatio: notebookDisplayRatio(notebook, target),
                existingElements: target.elements,
                continuationAspectRatio: notebookDisplayRatio(
                  notebook,
                  prototype,
                ),
              );
              if (content.isEmpty) {
                throw const AiNotesException('The AI returned no notes to add');
              }
              final generated = [
                for (var i = 0; i < content.length; i++)
                  NotebookPage.paper(
                    id: _uuid.v5(
                      Namespace.url.value,
                      'jm-ai:${widget.page.id}:${result.jobId}:$i',
                    ),
                    notebookId: widget.page.id,
                    pageNumber: 0,
                    paperTemplate: notebook.defaultPaperTemplate,
                    now: now,
                  ).copyWith(elements: content[i]),
              ];
              final saved = await ref
                  .read(notebookRepositoryProvider)
                  .appendAiPages(
                    page: widget.page,
                    generated: generated,
                    aiResult: result,
                    targetPageId: targetId,
                  );
              if (result.sources.isNotEmpty) {
                unawaited(
                  ref
                      .read(syncCoordinatorProvider)
                      .synchronizeNow(widget.page.userId, manual: false),
                );
              }
              if (!mounted) return;
              setState(() {
                final ids = saved.map((p) => p.id).toSet();
                _pages = [..._pages.where((p) => !ids.contains(p.id)), ...saved]
                  ..sort((a, b) => a.pageNumber.compareTo(b.pageNumber));
                _currentPageId = saved.first.id;
                _elements = List.of(saved.first.elements);
                _selectedElementId = saved.first.elements.firstOrNull?.id;
                _readingMode = false;
                _tool = NotebookTool.select;
              });
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) {
                  unawaited(
                    _pageNavigationController.animateToPage(saved.first.id),
                  );
                }
              });
            },
          );
    } catch (error) {
      if (mounted) {
        _documentMessage(
          error is AiNotesException
              ? error.message
              : 'Could not open AI study notes',
        );
      }
    } finally {
      if (mounted) setState(() => _aiBusy = false);
    }
  }

  Future<void> _imageToText() async {
    if (_ocrBusy || _currentPage == null || _notebook == null) return;
    final targetId = _currentPageId;
    _finishTextEditing();
    _endInteraction();
    setState(() => _ocrBusy = true);
    try {
      final delta = await ref
          .read(imageToTextFlowProvider)
          .run(context, canvasText: true);
      if (!mounted || delta == null) return;
      if (targetId != _currentPageId) {
        _documentMessage(
          'The page changed; Scan again on the page where you want the text',
        );
        return;
      }
      final element = ocrCanvasTextBox(
        delta,
        id: 'ocr-${_uuid.v4()}',
        zIndex: _nextZIndex,
        pageAspectRatio: notebookDisplayRatio(_notebook!, _currentPage!),
      );
      if (element == null) return;
      _recordHistory();
      setState(() {
        _elements = [..._elements, element];
        _selectedElementId = element.id;
        _readingMode = false;
        _tool = NotebookTool.select;
      });
      _scheduleSave();
      _documentMessage('Text box added; Drag it to move or double-tap to edit');
    } catch (_) {
      if (mounted) {
        _documentMessage(
          'Could not read this image; try a clearer photo or another image',
        );
      }
    } finally {
      if (mounted) setState(() => _ocrBusy = false);
    }
  }

  Future<void> _editSheet(Widget sheet) async {
    final wasEditing = _editingTextId != null;
    if (!wasEditing) _beginInteraction();
    await showNotebookSheet<void>(context, sheet);
    if (mounted && !wasEditing) _endInteraction();
  }

  void _showContextPanel(String action) {
    if (action == 'laser') {
      showNotebookSheet<void>(
        context,
        NotebookLaserSheet(
          mode: _laserMode,
          onChanged: (mode) {
            if (mounted) setState(() => _laserMode = mode);
          },
        ),
      );
      return;
    }
    if (action == 'eraser_type' || action == 'eraser_advanced') {
      showNotebookSheet<void>(
        context,
        NotebookEraserSheet(
          options: _eraser,
          advanced: action == 'eraser_advanced',
          onChanged: (v) {
            if (mounted) setState(() => _eraser = v);
          },
          onClearPage: _clearPage,
        ),
      );
      return;
    }
    if (action == 'text_color') {
      _editSheet(
        NotebookColorSheet(
          title: 'Text Color',
          color: notebookColor(_textTarget.color),
          history: List.of(_colorHistory),
          onChanged: (color) {
            _rememberColor(color);
            _updateTextStyle(
              _textTarget.copyWith(color: notebookColorHex(color)),
            );
          },
        ),
      );
      return;
    }
    if (action == 'text_pin') {
      _beginInteraction();
      _updateTextStyle(_textTarget.copyWith(locked: !_textTarget.locked));
      if (_editingTextId == null) _endInteraction();
      return;
    }
    if (action.startsWith('text_')) {
      _editSheet(
        NotebookTextSettingsSheet(
          text: _textTarget,
          section: action.substring(5),
          onChanged: _updateTextStyle,
        ),
      );
      return;
    }
    if (action == 'shape_stroke') {
      _editSheet(
        NotebookShapeSettingsSheet(
          shape: _shapeTarget,
          onChanged: _updateShapeStyle,
        ),
      );
      return;
    }
    if (action == 'shape_color') {
      _editSheet(
        NotebookShapeColorSheet(
          shape: _shapeTarget,
          history: List.of(_colorHistory),
          onChanged: (shape) {
            _rememberColor(notebookColor(shape.strokeColor));
            _updateShapeStyle(shape);
          },
        ),
      );
      return;
    }
    if (action == 'elements') {
      _showElements();
      return;
    }
    if (action == 'image') {
      _insertImage();
      return;
    }
    _showTools();
  }

  void _rememberColor(Color color) {
    _colorHistory.removeWhere((c) => c.toARGB32() == color.toARGB32());
    _colorHistory.insert(0, color);
    if (_colorHistory.length > 21) _colorHistory.removeLast();
  }

  void _chooseShapeKind(String kind) {
    setState(() {
      _shapeDefaults = _shapeTarget.copyWith(
        shape: kind,
        connectorPoints: const [],
        flipX: false,
        flipY: false,
        isStamp: false,
        rotation: 0,
      );
      _selectedElementId = null;
    });
  }

  void _showElements() => showNotebookSheet<void>(
    context,
    NotebookElementsSheet(
      onSelected: (kind) {
        if (!mounted) return;
        if (kind == 'sticky') {
          final text = _textDefaults.copyWith(
            id: _uuid.v4(),
            text: '',
            x: .2,
            y: .25,
            width: .45,
            height: .2,
            zIndex: _nextZIndex,
            rotation: 0,
            locked: false,
            boxStyle: const NotebookTextBoxStyle(
              background: '#FFF09B',
              padding: 12,
              cornerRadius: 6,
            ),
          );
          _editText(text.id, draft: text);
        } else {
          _addShape(
            ShapeElement(
              id: _uuid.v4(),
              x: .35,
              y: .3,
              width: .18,
              height: .14,
              zIndex: _nextZIndex,
              shape: kind,
              isStamp: true,
              strokeColor: kind == 'heart' ? '#EE6175' : '#267CB7',
              strokeWidth: 3,
            ),
          );
        }
      },
    ),
  );
  Future<void> _clearPage() async {
    final pageId = _currentPageId;
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('Clear this page?'),
            content: const Text(
              'Remove all annotations on this page? The paper or PDF background stays; you can undo this',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Clear'),
              ),
            ],
          ),
    );
    if (confirmed != true || !mounted || pageId != _currentPageId) return;
    _finishTextEditing();
    _recordHistory();
    setState(() {
      _elements =
          _elements.where((e) => e.type == NotebookPageSettings.type).toList();
      _selectedElementId = null;
    });
    _scheduleSave();
  }

  void _copySelected({bool cut = false}) {
    _finishTextEditing();
    final selected = _selected;
    if (selected == null) return;
    _clipboard = NotebookElement.fromJson(selected.toJson());
    if (cut) {
      _deleteSelected();
    } else {
      setState(() {});
    }
  }

  void _paste({NotebookElement? source}) {
    _finishTextEditing();
    final original = source ?? _clipboard;
    if (original == null) return;
    final json =
        original.toJson()
          ..['id'] = _uuid.v4()
          ..['zIndex'] = _nextZIndex;
    if (json['x'] is num) {
      json['x'] = ((json['x'] as num).toDouble() + .03).clamp(
        0,
        1 - (json['width'] as num).toDouble(),
      );
    }
    if (json['y'] is num) {
      json['y'] = ((json['y'] as num).toDouble() + .03).clamp(
        0,
        1 - (json['height'] as num).toDouble(),
      );
    }
    var element = NotebookElement.fromJson(json);
    if (element is StrokeElement && element.points.isNotEmpty) {
      element = _moveStroke(element, const Offset(.03, .03));
    }
    _recordHistory();
    setState(() {
      _elements = [..._elements, element];
      _selectedElementId = element.id;
    });
    _scheduleSave();
  }

  void _showColors() {
    // The eraser and selection tools have no ink color of their own.
    final target =
        _tool == NotebookTool.pen ||
                _tool == NotebookTool.pencil ||
                _tool == NotebookTool.highlighter ||
                _tool == NotebookTool.shape
            ? _tool
            : NotebookTool.pen;
    _setTool(target);
    showNotebookSheet<void>(
      context,
      NotebookColorSheet(
        color: _color,
        history: List.of(_colorHistory),
        onChanged: (color) {
          if (!mounted) return;
          setState(() {
            _color = color;
            _inkColors[target] = color;
            _colorHistory.removeWhere((c) => c.toARGB32() == color.toARGB32());
            _colorHistory.insert(0, color);
            if (_colorHistory.length > 21) _colorHistory.removeLast();
          });
        },
      ),
    );
  }

  void _zoom(double factor) =>
      _pageNavigationController.zoomTo(_zoomScale * factor);

  Matrix4 _documentPageTransform(String pageId) {
    final page = _pageRenderKeys[pageId]?.currentContext?.findRenderObject();
    final viewport = _viewportKey.currentContext?.findRenderObject();
    var origin = Offset.zero;
    if (page is RenderBox && viewport is RenderBox) {
      origin =
          MatrixUtils.transformRect(
            page.getTransformTo(viewport),
            Offset.zero & page.size,
          ).topLeft;
    }
    return Matrix4.diagonal3Values(_zoomScale, _zoomScale, _zoomScale)
      ..setEntry(0, 3, math.min(0.0, origin.dx))
      ..setEntry(1, 3, math.min(0.0, origin.dy));
  }

  Future<void> _leave() async {
    final workspace = DocumentWorkspaceScope.maybeOf(context);
    if (workspace != null) {
      await workspace.goHome();
      return;
    }
    if (_isLeaving) return;
    _isLeaving = true;
    final saved = await _flushSave();
    if (!mounted) return;
    if (!saved) {
      _isLeaving = false;
      return;
    }
    setState(() => _canPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  void _showShareExport() {
    if (_isExporting || _exportHandoff) return;
    _finishTextEditing();
    _endInteraction();
    _cacheCurrentPageElements();
    final pageId = _currentPageId;
    showNotebookSheet<void>(
      context,
      NotebookShareSheet(
        onAction: (action) => unawaited(_documentAction(action, pageId)),
      ),
    );
  }

  void _showMore() {
    if (_isImporting) return;
    _finishTextEditing();
    _endInteraction();
    _cacheCurrentPageElements();
    final page = _currentPage;
    if (page == null || _notebook == null) return;
    showNotebookSheet<void>(
      context,
      NotebookMoreSheet(
        notebook: _notebook!,
        page: page,
        onOriginalQuickNote:
            widget.page.pageType == PageType.quicknote
                ? _showOriginalQuickNote
                : null,
        pageCount: _pages.length,
        canPaste: _clipboard != null,
        trashCount:
            _allPages
                .where((p) => NotebookPageSettings.of(p.elements).trashed)
                .length,
        onAction: (action) => unawaited(_documentAction(action, page.id)),
      ),
    );
  }

  Future<void> _showOriginalQuickNote() async {
    try {
      final note = await ref
          .read(textDocRepositoryProvider)
          .getOrCreateQuickNote(widget.page.id);
      final attachments = await QuickNoteAttachmentStorage().load(
        widget.page.id,
      );
      if (!mounted) return;
      await showNotebookSheet<void>(
        context,
        QuickNoteOriginalSheet(
          text: note.contentText,
          attachments: attachments,
          onOpen: (attachment) async {
            final result = await OpenFilex.open(attachment.path);
            if (result.type != ResultType.done) {
              _documentMessage(result.message);
            }
          },
        ),
      );
    } catch (_) {
      _documentMessage(
        'Could not open the original QuickNote; please try again',
      );
    }
  }

  void _documentMessage(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _documentAction(
    NotebookDocumentAction action,
    String? pageId,
  ) async {
    if (!mounted || pageId == null) return;
    try {
      switch (action) {
        case NotebookDocumentAction.share:
        case NotebookDocumentAction.exportPage:
        case NotebookDocumentAction.exportAll:
        case NotebookDocumentAction.print:
          await _exportDocument(action, pageId);
        case NotebookDocumentAction.mirrorScreen:
          _documentMessage(
            'The editor is ready; start screen mirroring from your device’s system controls',
          );
        case NotebookDocumentAction.mirrorPage:
        case NotebookDocumentAction.mirrorFull:
          _finishTextEditing();
          _endInteraction();
          _cacheCurrentPageElements();
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder:
                  (_) => NotebookPresentation(
                    notebook: _notebook!,
                    pages: List.of(_pages),
                    initialPage: pageId,
                    service: ref.read(notebookExportServiceProvider),
                    fullPage: action == NotebookDocumentAction.mirrorFull,
                    initialTransform: _documentPageTransform(pageId),
                  ),
            ),
          );
        case NotebookDocumentAction.search:
          if (!await _flushSave() || !mounted) return;
          _cacheCurrentPageElements();
          final selected = await showNotebookSheet<String>(
            context,
            NotebookSearchSheet(
              request: NotebookSearchRequest(
                page: widget.page,
                notebook: _notebook!,
                pages: _pages,
              ),
            ),
          );
          if (selected != null && mounted) await _switchPage(selected);
        case NotebookDocumentAction.goToPage:
          await showNotebookSheet<void>(
            context,
            NotebookPageBrowser(
              notebook: _notebook!,
              pages: List.of(_pages),
              onSelected: (id) => unawaited(_switchPage(id)),
            ),
          );
        case NotebookDocumentAction.addPage:
          await _addPage();
        case NotebookDocumentAction.favorite:
          await _switchPage(pageId, scrollToPage: false);
          final settings = NotebookPageSettings.of(_elements);
          _applyPageSettings(settings.copyWith(favorite: !settings.favorite));
        case NotebookDocumentAction.copyPage:
          if (!await _flushSave() || !mounted) return;
          _cacheCurrentPageElements();
          final source = _pages.firstWhere((p) => p.id == pageId);
          final copied = await ref
              .read(notebookRepositoryProvider)
              .copyNotebookPage(page: widget.page, source: source);
          if (!mounted) return;
          setState(() {
            final ordered = _pages.where((p) => p.id != copied.id).toList();
            final index = ordered.indexWhere((p) => p.id == source.id);
            ordered.insert(index < 0 ? ordered.length : index + 1, copied);
            _pages = [
              for (var i = 0; i < ordered.length; i++)
                ordered[i].copyWith(pageNumber: i + 1),
            ];
          });
          _activatePage(copied.id);
          _documentMessage('Page copied');
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              unawaited(_pageNavigationController.animateToPage(copied.id));
            }
          });
        case NotebookDocumentAction.rotate:
          await _rotatePage(pageId);
        case NotebookDocumentAction.outline:
          await _editOutline(pageId);
        case NotebookDocumentAction.template:
          await _changeTemplate(pageId);
        case NotebookDocumentAction.deleteItems:
          await _deleteSpecificItems(pageId);
        case NotebookDocumentAction.clear:
          await _switchPage(pageId, scrollToPage: false);
          if (mounted) await _clearPage();
        case NotebookDocumentAction.trash:
          await _trashPage(pageId);
        case NotebookDocumentAction.showTrash:
          await _showPageTrash();
        case NotebookDocumentAction.importPdf:
          await _importPdf();
        case NotebookDocumentAction.reorder:
          await _showPageOrganizer();
        case NotebookDocumentAction.settings:
          await _showNotebookSettings();
        case NotebookDocumentAction.paste:
          _paste();
        case NotebookDocumentAction.view:
          _showViewControls();
      }
    } catch (error) {
      _documentMessage('Could not complete this action: $error');
    }
  }

  Future<void> _exportDocument(
    NotebookDocumentAction action,
    String pageId,
  ) async {
    if (_isExporting || _exportHandoff || _notebook == null) return;
    _finishTextEditing();
    _endInteraction();
    _cacheCurrentPageElements();
    final notebook = _notebook!;
    final pages = List<NotebookPage>.of(
      action == NotebookDocumentAction.exportPage
          ? _pages.where((p) => p.id == pageId)
          : _pages,
    );
    final title =
        action == NotebookDocumentAction.exportPage
            ? '$_displayTitle - Page ${pages.first.pageNumber}'
            : _displayTitle;
    final service = ref.read(notebookExportServiceProvider);
    final control = NotebookExportControl();
    _exportControl = control;
    setState(() {
      _isExporting = true;
      _exportProgress = 'Preparing annotated PDF…';
    });
    try {
      final bytes = await service.buildPdf(
        title: title,
        notebook: notebook,
        pages: pages,
        control: control,
        onProgress: (count) {
          if (mounted && identical(_exportControl, control)) {
            setState(
              () =>
                  _exportProgress =
                      count == pages.length
                          ? 'Finalizing PDF…'
                          : 'Preparing PDF: $count / ${pages.length}',
            );
          }
        },
      );
      if (!mounted) return;
      control.check();
      // Preparing is finished before entering Android's share/save/print UI.
      // Its completion can depend on how long the user keeps that window open.
      setState(() => _isExporting = false);
      _exportHandoff = true;
      if (action == NotebookDocumentAction.share) {
        final size = MediaQuery.sizeOf(context);
        await service.share(
          bytes,
          title,
          Rect.fromLTWH(size.width - 100, 80, 40, 40),
        );
      } else if (action == NotebookDocumentAction.print) {
        await service.printPdf(bytes, title);
      } else {
        final saved = await service.save(bytes, title).onError<Exception>((
          error,
          stack,
        ) {
          _documentMessage('Could not save the PDF. Please try again.');
          return null;
        });
        if (saved != null) {
          _documentMessage('Annotated PDF exported');
        }
      }
    } on NotebookExportCancelled {
      // Cancellation leaves the notebook untouched and never opens sharing.
    } on TimeoutException {
      if (mounted) {
        _documentMessage(
          'PDF preparation took too long; try exporting fewer pages',
        );
      }
    } finally {
      if (identical(_exportControl, control)) {
        _exportControl = null;
        _exportHandoff = false;
        if (mounted) setState(() => _isExporting = false);
      }
    }
  }

  void _applyPageSettings(NotebookPageSettings settings) {
    _finishTextEditing();
    _endInteraction();
    _recordHistory();
    setState(() {
      _elements = settings.apply(_elements, _currentPageId!);
      _selectedElementId = null;
    });
    _scheduleSave();
  }

  Future<void> _rotatePage(String pageId) async {
    final turns = await showNotebookSheet<int>(
      context,
      NotebookSettingsSheet(
        title: 'Rotate Page',
        children: [
          ListTile(
            title: const Text('90° clockwise'),
            leading: const Icon(Icons.rotate_right),
            onTap: () => Navigator.pop(context, 1),
          ),
          ListTile(
            title: const Text('90° counterclockwise'),
            leading: const Icon(Icons.rotate_left),
            onTap: () => Navigator.pop(context, 3),
          ),
          ListTile(
            title: const Text('180°'),
            leading: const Icon(Icons.rotate_90_degrees_cw),
            onTap: () => Navigator.pop(context, 2),
          ),
        ],
      ),
    );
    if (turns == null || !mounted) return;
    await _switchPage(pageId, scrollToPage: false);
    if (!mounted) return;
    final settings = NotebookPageSettings.of(_elements);
    _applyPageSettings(
      settings.copyWith(quarterTurns: settings.quarterTurns + turns),
    );
    _pageNavigationController.zoomTo(1);
  }

  Future<void> _editOutline(String pageId) async {
    final page = _pages.firstWhere((p) => p.id == pageId);
    final controller = TextEditingController(
      text: NotebookPageSettings.of(page.elements).outline,
    );
    final value = await showDialog<String>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('Page outline'),
            content: TextField(
              controller: controller,
              autofocus: true,
              maxLength: 100,
              decoration: const InputDecoration(labelText: 'Heading'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, ''),
                child: const Text('Remove'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, controller.text.trim()),
                child: const Text('Save'),
              ),
            ],
          ),
    );
    // The closing route keeps its TextField alive through the exit animation.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    controller.dispose();
    if (value == null || !mounted) return;
    await _switchPage(pageId, scrollToPage: false);
    if (mounted) {
      _applyPageSettings(
        NotebookPageSettings.of(_elements).copyWith(outline: value),
      );
    }
  }

  String _annotationCategory(NotebookElement element) => switch (element) {
    StrokeElement e => switch (e.tool) {
      NotebookTool.pencil => 'Pencil',
      NotebookTool.highlighter => 'Highlighter',
      _ => 'Pen',
    },
    TextElement _ => 'Text',
    ImageElement _ => 'Images',
    ShapeElement e => e.isStamp ? 'Elements' : 'Shapes',
    _ => 'Other annotations',
  };

  Future<void> _deleteSpecificItems(String pageId) async {
    final page = _pages.firstWhere((p) => p.id == pageId);
    final counts = <String, int>{};
    for (final element in page.elements) {
      if (element.type == NotebookPageSettings.type) continue;
      final category = _annotationCategory(element);
      counts[category] = (counts[category] ?? 0) + 1;
    }
    final selected = <String>{};
    final confirmed = await showNotebookSheet<bool>(
      context,
      StatefulBuilder(
        builder:
            (context, update) => NotebookSettingsSheet(
              title: 'Delete Specific Items',
              children: [
                const Text(
                  'Choose the annotations to remove; the page background stays; you can undo this',
                ),
                const SizedBox(height: 12),
                if (counts.isEmpty) const Text('This page has no annotations'),
                for (final entry in counts.entries)
                  CheckboxListTile(
                    title: Text(entry.key),
                    subtitle: Text('${entry.value} items'),
                    value: selected.contains(entry.key),
                    onChanged:
                        (value) => update(() {
                          if (value == true) {
                            selected.add(entry.key);
                          } else {
                            selected.remove(entry.key);
                          }
                        }),
                  ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed:
                      selected.isEmpty
                          ? null
                          : () => Navigator.pop(context, true),
                  child: const Text('Delete Selected Items'),
                ),
              ],
            ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await _switchPage(pageId, scrollToPage: false);
    if (!mounted) return;
    _finishTextEditing();
    _recordHistory();
    setState(() {
      _elements =
          _elements
              .where(
                (e) =>
                    e.type == NotebookPageSettings.type ||
                    !selected.contains(_annotationCategory(e)),
              )
              .toList();
      _selectedElementId = null;
    });
    _scheduleSave();
  }

  Future<void> _trashPage(String pageId) async {
    if (_pages.length <= 1) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('Move page to Trash?'),
            content: const Text('You can restore it from More → Page Trash'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Move to Trash'),
              ),
            ],
          ),
    );
    if (confirmed != true || !mounted || _pages.length <= 1) return;
    await _switchPage(pageId, scrollToPage: false);
    if (!mounted) return;
    final destination = _pages.firstWhere((p) => p.id != pageId).id;
    _finishTextEditing();
    _endInteraction();
    final settings = NotebookPageSettings.of(_elements).copyWith(trashed: true);
    setState(() {
      _elements = settings.apply(_elements, pageId);
      _selectedElementId = null;
    });
    _scheduleSave();
    if (!await _flushSave() || !mounted) return;
    await _switchPage(destination);
    _documentMessage('Page moved to Trash');
  }

  Future<void> _showPageTrash() async {
    final trashed =
        _allPages
            .where((p) => NotebookPageSettings.of(p.elements).trashed)
            .toList();
    final restore = await showNotebookSheet<String>(
      context,
      NotebookSettingsSheet(
        title: 'Page Trash',
        children: [
          if (trashed.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Trash is empty'),
            ),
          for (final page in trashed)
            ListTile(
              leading: SizedBox(
                width: 38,
                height: 50,
                child: NotebookPageThumbnail(notebook: _notebook!, page: page),
              ),
              title: Text(
                NotebookPageSettings.of(page.elements).outline.isEmpty
                    ? 'Page ${page.pageNumber}'
                    : NotebookPageSettings.of(page.elements).outline,
              ),
              trailing: TextButton(
                onPressed: () => Navigator.pop(context, page.id),
                child: const Text('Restore'),
              ),
            ),
        ],
      ),
    );
    if (restore == null || !mounted) return;
    if (!await _flushSave() || !mounted) return;
    final page = _allPages.firstWhere((p) => p.id == restore);
    await ref
        .read(notebookRepositoryProvider)
        .updateElements(
          page: widget.page,
          notebookPageId: restore,
          elements: NotebookPageSettings.of(
            page.elements,
          ).copyWith(trashed: false).apply(page.elements, restore),
        );
    _documentMessage('Page restored');
  }

  @override
  Widget build(BuildContext context) {
    _applySearchDestination(ref.watch(searchDestinationProvider));
    _scheduleSelectionLayout();
    final workspace = DocumentWorkspaceScope.maybeOf(context);
    workspace?.register(widget.page.id, _flushSave);
    final notebookAsync = ref.watch(notebookProvider(widget.page));
    ref.listen<AsyncValue<String>>(notebookSyncErrorProvider, (_, next) {
      next.whenData((message) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(message)));
        }
      });
    });

    return PopScope(
      canPop: workspace != null || _canPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && workspace == null) _leave();
      },
      child: Scaffold(
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(46),
          child: DocumentHeader(
            iconColor: Colors.white,
            backgroundColor:
                _readingMode ? const Color(0xFF1E2951) : documentNavy,
            activeTabColor:
                _readingMode ? notebookReadOnlyBar : documentTabBlue,
            pageId: widget.page.id,
            title: _displayTitle,
            titleSearchQuery:
                _searchHighlight?.title == true ? _searchHighlight!.query : '',
            onHome: _leave,
            actions: [
              if (!_readingMode) ...[
                IconButton(
                  key: const ValueKey('editor_undo'),
                  tooltip: 'Undo',
                  onPressed: _undo.isEmpty ? null : _undoEdit,
                  color: Colors.white,
                  disabledColor: Colors.white30,
                  icon: const Icon(Icons.undo_rounded, size: 21),
                ),
                IconButton(
                  key: const ValueKey('editor_redo'),
                  tooltip: 'Redo',
                  onPressed: _redo.isEmpty ? null : _redoEdit,
                  color: Colors.white,
                  disabledColor: Colors.white30,
                  icon: const Icon(Icons.redo_rounded, size: 21),
                ),
              ],
            ],
          ),
        ),
        body: Column(
          children: [
            if (_saves.error != null)
              TextButton(
                onPressed: _flushSave,
                child: const Text('Retry save'),
              ),
            Expanded(
              child: notebookAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error:
                    (error, _) =>
                        Center(child: Text('Could not load notebook: $error')),
                data: (snapshot) {
                  _adoptSnapshot(snapshot);
                  final notebook = _notebook ?? snapshot.notebook;
                  final pages = _pages.isEmpty ? snapshot.pages : _pages;
                  final currentPage = _currentPage ?? pages.firstOrNull;
                  if (currentPage == null) {
                    return const Center(child: Text('Notebook has no pages'));
                  }
                  return Column(
                    children: [
                      NotebookNavigationBar(
                        readOnly: _readingMode,
                        tool: _tool,
                        pen: _optionsFor(NotebookTool.pen).inkStyle.pen,
                        onPages: _showPages,
                        onShare: _showShareExport,
                        onMore: _showMore,
                        onAskAi: _showAskAi,
                        onToggleReadOnly: () => _setReadOnly(!_readingMode),
                        onTools: _showTools,
                        onSelect: () => _setTool(NotebookTool.select),
                        onCurrentTool: () => _showToolSettings(_tool),
                      ),
                      TweenAnimationBuilder<double>(
                        tween: Tween(end: _readingMode ? 0.0 : 1.0),
                        duration:
                            MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : documentTransition,
                        curve: Curves.easeOutCubic,
                        builder:
                            (_, amount, child) =>
                                amount == 0
                                    ? const SizedBox.shrink()
                                    : ClipRect(
                                      child: Align(
                                        alignment: Alignment.topCenter,
                                        heightFactor: amount,
                                        child: IgnorePointer(
                                          ignoring: _readingMode,
                                          child: child,
                                        ),
                                      ),
                                    ),
                        child:
                            !isWritingTool(_tool)
                                ? NotebookModeToolbar(
                                  tool: _tool,
                                  text: _textTarget,
                                  shape: _shapeTarget,
                                  eraser: _eraser,
                                  onReadOnly: () => _setReadOnly(true),
                                  onAction: _showContextPanel,
                                  onEraserSize:
                                      (size) => setState(
                                        () =>
                                            _eraser = _eraser.copyWith(
                                              size: size,
                                            ),
                                      ),
                                  onShapeKind: _chooseShapeKind,
                                )
                                : NotebookToolbar(
                                  tool: _tool,
                                  pen:
                                      _optionsFor(
                                        NotebookTool.pen,
                                      ).inkStyle.pen,
                                  color: _color,
                                  onToolChanged: _setTool,
                                  onReadOnly: () => _setReadOnly(true),
                                  onToolSettings: _showToolSettings,
                                  onThickness:
                                      () => _showToolSettings(
                                        _tool,
                                        thicknessOnly: true,
                                      ),
                                  onColor: _showColors,
                                ),
                      ),
                      if (_isExporting) ...[
                        const LinearProgressIndicator(),
                        Padding(
                          padding: const EdgeInsets.all(4),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(child: Text(_exportProgress)),
                              TextButton(
                                onPressed: () => _exportControl?.cancel(),
                                child: const Text('Cancel'),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (_ocrBusy) const LinearProgressIndicator(),
                      Expanded(child: _canvasArea(notebook, pages)),
                      if (_editingTextId != null)
                        NotebookTextEditingBar(
                          text: _textTarget,
                          onChanged: _updateTextStyle,
                          onSave: () => _finishTextEditing(),
                          onCancel: () => _finishTextEditing(save: false),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _canvasArea(
    Notebook notebook,
    List<NotebookPage> pages,
  ) => LayoutBuilder(
    builder: (context, constraints) {
      _scheduleSelectionLayout();
      return Stack(
        key: _viewportKey,
        clipBehavior: Clip.hardEdge,
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification is ScrollUpdateNotification &&
                  notification.dragDetails != null &&
                  (notification.scrollDelta ?? 0) != 0) {
                _fadeSearchHighlight();
              }
              return false;
            },
            child: NotebookContinuousPages(
              key: const ValueKey('notebook_edge_to_edge_canvas'),
              pages: pages,
              prepareNearbyPages: _readingMode,
              pageAspectRatio: (page) => notebookDisplayRatio(notebook, page),
              activePageId: _currentPageId ?? pages.first.id,
              navigationController: _pageNavigationController,
              onVisiblePageChanged:
                  (pageId) =>
                      unawaited(_switchPage(pageId, scrollToPage: false)),
              pageOverlay:
                  (page) =>
                      _searchHighlight?.sheetId == page.id &&
                              _searchHighlight!.notebookTextId == null &&
                              _searchHighlight!.bounds.isNotEmpty
                          ? FadeTransition(
                            opacity: _searchHighlightOpacity,
                            child: SearchRegionHighlight(
                              bounds: _searchHighlight!.bounds,
                            ),
                          )
                          : null,
              pageBuilder:
                  (context, page, isActive) => RotatedBox(
                    quarterTurns:
                        NotebookPageSettings.of(page.elements).quarterTurns,
                    child: KeyedSubtree(
                      key: _pageRenderKey(page.id),
                      child: NotebookCanvas(
                        key: ValueKey('notebook_page_canvas_${page.id}'),
                        gestureSession: _gestureSession,
                        compactZoom: true,
                        cacheSavedInk: true,
                        textSearchHighlight: _textSearchHighlight(
                          page.id,
                          isActive ? _elements : page.elements,
                        ),
                        onViewportPinchStart:
                            _pageNavigationController.beginPinch,
                        onViewportPinchUpdate: (scale, focalPoint) {
                          _fadeSearchHighlight();
                          return _pageNavigationController.updatePinch(
                            scale,
                            focalPoint,
                          );
                        },
                        onViewportPinchEnd: _pageNavigationController.endPinch,
                        eraserSize: _eraserSize,
                        eraserOptions: _eraser,
                        onEraserFinished: () {
                          if (_eraser.autoDeselect) _setTool(_lastWritingTool);
                        },
                        shapeTemplate: _shapeTarget,
                        onConnectorChanged: (shape) {
                          setState(
                            () =>
                                _elements =
                                    _elements
                                        .map(
                                          (e) => e.id == shape.id ? shape : e,
                                        )
                                        .toList(),
                          );
                        },
                        onShapeCompleted: (shape) {
                          _activatePageForInteraction(page.id);
                          _addShape(shape);
                        },
                        editingTextId: isActive ? _editingTextId : null,
                        onTextChanged: _updateTextContent,
                        onRotateElement: _rotateElement,
                        onResizeFrom: _resizeFrom,
                        ruler:
                            _rulerVisible && isActive && !_readingMode
                                ? _rulerFor(page.id)
                                : null,
                        onHideRuler:
                            () => setState(() => _rulerVisible = false),
                        laserMode: _laserMode,
                        viewportScale: _zoomScale,
                        onViewportPan: (delta) {
                          if (delta != Offset.zero) _fadeSearchHighlight();
                          _pageNavigationController.dragBy(delta);
                        },
                        onViewportPanEnd: _pageNavigationController.endDrag,
                        background: NotebookBackground(
                          notebook: notebook,
                          page: page,
                        ),
                        readOnly: _readingMode,
                        strokeWidth: _optionsFor(_tool).width,
                        inkStyle: _optionsFor(_tool).inkStyle,
                        reduceLatency: _optionsFor(_tool).reduceLatency,
                        drawAndHold: _optionsFor(_tool).drawAndHold,
                        straightHighlighter: _optionsFor(_tool).straightLine,
                        onPageInteraction: () {
                          _pageNavigationController.stopScrolling();
                          if (!_readingMode) {
                            _activatePageForInteraction(page.id);
                          }
                        },
                        onScroll: (delta) {
                          if (delta != 0) _fadeSearchHighlight();
                          _pageNavigationController.scrollBy(delta);
                        },
                        elements: isActive ? _elements : page.elements,
                        tool: _tool,
                        color: _color,
                        selectedElementId: isActive ? _selectedElementId : null,
                        onStrokeCompleted: (stroke) {
                          _activatePageForInteraction(page.id);
                          _addStroke(stroke);
                        },
                        onInkErased: (elements) {
                          _activatePageForInteraction(page.id);
                          _replaceErasedInk(elements);
                        },
                        onCanvasTap: (point) {
                          _activatePageForInteraction(page.id);
                          _canvasTapped(point);
                        },
                        onSelectElement: (elementId) {
                          _activatePageForInteraction(page.id);
                          setState(() => _selectedElementId = elementId);
                        },
                        onEditText: (elementId) {
                          _activatePageForInteraction(page.id);
                          unawaited(_editText(elementId));
                        },
                        onSelectionGestureChanged: (active) {
                          if (_selectionGestureActive == active) return;
                          setState(() => _selectionGestureActive = active);
                          if (active) _selectionBounds.value = null;
                          _scheduleSelectionLayout();
                        },
                        onInteractionStart: () {
                          _activatePageForInteraction(page.id);
                          _beginInteraction();
                        },
                        onMoveElement: (elementId, delta) {
                          _activatePageForInteraction(page.id);
                          _moveElement(elementId, delta);
                        },
                        onResizeElement: (elementId, delta) {
                          _activatePageForInteraction(page.id);
                          _resizeElement(elementId, delta);
                        },
                        onInteractionEnd: _endInteraction,
                        onInteractionCancel: _cancelInteraction,
                      ),
                    ),
                  ),
            ),
          ),
          if (!_readingMode &&
              !_selectionGestureActive &&
              _selected != null &&
              _editingTextId == null)
            ValueListenableBuilder<Rect?>(
              valueListenable: _selectionBounds,
              builder: (context, bounds, _) {
                if (bounds == null || _selected == null) {
                  return const SizedBox.shrink();
                }
                final rect = notebookSelectionToolbarRect(
                  bounds,
                  constraints.biggest,
                  bottomInset: MediaQuery.paddingOf(context).bottom,
                  bottomClearance:
                      _selected is TextElement ||
                              (_selected is ShapeElement &&
                                  !isNotebookConnector(
                                    (_selected as ShapeElement).shape,
                                  ))
                          ? 32
                          : 0,
                );
                return Positioned.fromRect(
                  rect: rect,
                  child: NotebookSelectionToolbar(
                    element: _selected!,
                    onAction: _selectionAction,
                  ),
                );
              },
            ),
        ],
      );
    },
  );

  void _scheduleSelectionLayout() {
    if (_selectionLayoutPending) return;
    if ((_readingMode || _selectedElementId == null) &&
        _selectionBounds.value == null) {
      return;
    }
    _selectionLayoutPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _selectionLayoutPending = false;
      if (!mounted) return;
      final item = _selected;
      final viewport = _viewportKey.currentContext?.findRenderObject();
      final page =
          _pageRenderKeys[_currentPageId]?.currentContext?.findRenderObject();
      if (_readingMode ||
          _selectionGestureActive ||
          _editingTextId != null ||
          item == null ||
          viewport is! RenderBox ||
          page is! RenderBox ||
          !page.hasSize ||
          !viewport.hasSize) {
        _selectionBounds.value = null;
        return;
      }
      final json = item.toJson();
      Rect rect;
      if (item is StrokeElement && item.points.isNotEmpty) {
        rect = Rect.fromLTRB(
          item.points.map((p) => p.x).reduce(math.min) * page.size.width,
          item.points.map((p) => p.y).reduce(math.min) * page.size.height,
          item.points.map((p) => p.x).reduce(math.max) * page.size.width,
          item.points.map((p) => p.y).reduce(math.max) * page.size.height,
        );
      } else if (json['x'] is num) {
        rect = Rect.fromLTWH(
          (json['x'] as num).toDouble() * page.size.width,
          (json['y'] as num).toDouble() * page.size.height,
          (json['width'] as num).toDouble() * page.size.width,
          (json['height'] as num).toDouble() * page.size.height,
        );
        final rotation = (json['rotation'] as num? ?? 0).toDouble();
        final transform =
            Matrix4.identity()
              ..translateByDouble(rect.center.dx, rect.center.dy, 0, 1)
              ..rotateZ(rotation)
              ..translateByDouble(-rect.center.dx, -rect.center.dy, 0, 1);
        rect = MatrixUtils.transformRect(transform, rect);
      } else {
        _selectionBounds.value = null;
        return;
      }
      final transform = page.getTransformTo(viewport);
      final visible = MatrixUtils.transformRect(transform, rect);
      _selectionBounds.value =
          visible.inflate(8).overlaps(Offset.zero & viewport.size)
              ? visible
              : null;
    });
  }

  void _selectionAction(String action) {
    final item = _selected;
    if (item == null) return;
    switch (action) {
      case 'color':
        _showContextPanel(item is TextElement ? 'text_color' : 'shape_color');
      case 'size':
        _showContextPanel('text_size');
      case 'font':
        _showContextPanel('text_font');
      case 'stroke' || 'pattern' || 'arrows':
        _showContextPanel('shape_stroke');
      case 'edit':
        _editText(item.id);
      case 'delete':
        _deleteSelected();
      case 'copy':
        _copySelected();
      case 'cut':
        _copySelected(cut: true);
      case 'duplicate':
        _paste(source: item);
      case 'rotate':
        final angle =
            item is TextElement
                ? item.rotation
                : item is ShapeElement
                ? item.rotation
                : 0.0;
        _beginInteraction();
        _rotateElement(item.id, angle + math.pi / 12);
        _endInteraction();
      case 'deselect':
        setState(() => _selectedElementId = null);
      case 'connector':
        _showConnectorTypes();
      case 'more':
        _showSelectionOptions();
    }
  }

  void _showSelectionOptions() => showNotebookSheet<void>(
    context,
    NotebookSettingsSheet(
      title: 'Selection',
      children: [
        for (final option in [
          ('copy', 'Copy', Icons.copy_outlined),
          ('cut', 'Cut', Icons.content_cut),
          ('duplicate', 'Duplicate', Icons.control_point_duplicate),
          if (_selected is TextElement || _selected is ShapeElement)
            ('rotate', 'Rotate 15°', Icons.rotate_right),
          if (_selected is TextElement) ...[
            ('text_format', 'Text Format', Icons.format_bold),
            ('text_box', 'Text Box Style', Icons.crop_square_rounded),
            (
              'text_pin',
              _textTarget.locked ? 'Unpin text box' : 'Pin text box',
              Icons.push_pin_outlined,
            ),
          ],
          ('deselect', 'Deselect', Icons.close),
        ])
          ListTile(
            leading: Icon(option.$3),
            title: Text(option.$2),
            onTap: () {
              Navigator.pop(context);
              if (option.$1.startsWith('text_')) {
                _showContextPanel(option.$1);
              } else {
                _selectionAction(option.$1);
              }
            },
          ),
      ],
    ),
  );

  void _showConnectorTypes() {
    final item = _selected;
    if (item is! ShapeElement) return;
    showNotebookSheet<void>(
      context,
      NotebookSettingsSheet(
        title: 'Connector Type',
        children: [
          for (final kind in ['line', 'elbow', 'curve'])
            ListTile(
              leading: SizedBox.square(
                dimension: 26,
                child: CustomPaint(
                  painter: NotebookShapePainter(
                    ShapeElement(
                      id: 'icon',
                      shape: kind,
                      x: 0,
                      y: 0,
                      width: 1,
                      height: 1,
                      zIndex: 0,
                      strokeColor: '#FFFFFF',
                    ),
                  ),
                ),
              ),
              title: Text(notebookShapeLabel(kind)),
              trailing:
                  item.shape == kind
                      ? const Icon(Icons.check, color: Colors.lightBlue)
                      : null,
              onTap: () {
                Navigator.pop(context);
                final size = Size(
                  notebookReferenceWidth,
                  notebookReferenceWidth /
                      _pageRatio(_notebook!, _currentPage!),
                );
                var points = connectorScenePoints(item, size);
                if (kind == 'elbow') {
                  final orthogonal = <Offset>[points.first];
                  for (final point in points.skip(1)) {
                    final previous = orthogonal.last;
                    if ((previous.dx - point.dx).abs() > .1 &&
                        (previous.dy - point.dy).abs() > .1) {
                      orthogonal.add(Offset(point.dx, previous.dy));
                    }
                    orthogonal.add(point);
                  }
                  points = orthogonal;
                }
                final updated = connectorFromScenePoints(
                  item.copyWith(shape: kind),
                  points,
                  size,
                );
                _recordHistory();
                setState(
                  () =>
                      _elements =
                          _elements
                              .map((e) => e.id == item.id ? updated : e)
                              .toList(),
                );
                _scheduleSave();
              },
            ),
        ],
      ),
    );
  }

  void _showViewControls() {
    if (_pages.isEmpty) return;
    showNotebookSheet<void>(
      context,
      StatefulBuilder(
        builder: (context, refresh) {
          final index = _pages.indexWhere((p) => p.id == _currentPageId);
          return NotebookSettingsSheet(
            title: 'View controls',
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  IconButton(
                    tooltip: 'Previous page',
                    icon: const Icon(Icons.chevron_left),
                    onPressed:
                        index > 0
                            ? () async {
                              await _switchPage(_pages[index - 1].id);
                              if (context.mounted) refresh(() {});
                            }
                            : null,
                  ),
                  Expanded(
                    child: Text(
                      'Page ${index + 1} of ${_pages.length}',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next page',
                    icon: const Icon(Icons.chevron_right),
                    onPressed:
                        index < _pages.length - 1
                            ? () async {
                              await _switchPage(_pages[index + 1].id);
                              if (context.mounted) refresh(() {});
                            }
                            : null,
                  ),
                ],
              ),
              AnimatedBuilder(
                animation: _pageNavigationController,
                builder:
                    (context, _) => Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        IconButton(
                          tooltip: 'Zoom out',
                          onPressed: () => _zoom(.8),
                          icon: const Icon(Icons.remove),
                        ),
                        TextButton(
                          onPressed: () => _pageNavigationController.zoomTo(1),
                          child: Tooltip(
                            message: 'Reset zoom',
                            child: Text('${(_zoomScale * 100).round()}%'),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Zoom in',
                          onPressed: () => _zoom(1.25),
                          icon: const Icon(Icons.add),
                        ),
                      ],
                    ),
              ),
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Pinch with two fingers to zoom; open Pages to jump to any page',
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

List<NotebookElement> _cloneElements(List<NotebookElement> elements) => elements
    .map((element) => NotebookElement.fromJson(element.toJson()))
    .toList(growable: false);

double _pageRatio(Notebook notebook, NotebookPage page) =>
    notebookSceneRatio(notebook, page);

StrokeElement _moveStroke(StrokeElement stroke, Offset delta) {
  final left = stroke.points.map((p) => p.x).reduce(math.min);
  final right = stroke.points.map((p) => p.x).reduce(math.max);
  final top = stroke.points.map((p) => p.y).reduce(math.min);
  final bottom = stroke.points.map((p) => p.y).reduce(math.max);
  final dx = delta.dx.clamp(-left, 1 - right);
  final dy = delta.dy.clamp(-top, 1 - bottom);
  return StrokeElement(
    id: stroke.id,
    tool: stroke.tool,
    color: stroke.color,
    width: stroke.width,
    opacity: stroke.opacity,
    inkStyle: stroke.inkStyle,
    zIndex: stroke.zIndex,
    points:
        stroke.points
            .map(
              (p) =>
                  NotebookPoint(x: p.x + dx, y: p.y + dy, pressure: p.pressure),
            )
            .toList(),
  );
}
