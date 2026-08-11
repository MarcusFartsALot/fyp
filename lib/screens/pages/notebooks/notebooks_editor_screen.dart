import 'dart:async';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../data/notebook_element.dart';
import '../../../data/notebook_model.dart';
import '../../../data/notebook_page_model.dart';
import '../../../data/page_model.dart';
import '../../../providers/providers.dart';
import '../../../repositories/notebook_repository.dart';
import '../../../widgets/notebook/notebook_background.dart';
import '../../../widgets/notebook/notebook_canvas.dart';
import '../../../widgets/notebook/notebook_toolbar.dart';

class NotebooksEditorScreen extends ConsumerStatefulWidget {
  const NotebooksEditorScreen({super.key, required this.page});

  final NotePage page;

  @override
  ConsumerState<NotebooksEditorScreen> createState() =>
      _NotebooksEditorScreenState();
}

class _NotebooksEditorScreenState
    extends ConsumerState<NotebooksEditorScreen> {
  static const Uuid _uuid = Uuid();

  final TransformationController _transformationController =
      TransformationController();
  Timer? _saveDebounce;
  Future<void> _saveQueue = Future<void>.value();
  Notebook? _notebook;
  List<NotebookPage> _pages = [];
  List<NotebookElement> _elements = [];
  final List<List<NotebookElement>> _undo = [];
  final List<List<NotebookElement>> _redo = [];
  String? _currentPageId;
  String? _selectedElementId;
  String? _snapshotSignature;
  NotebookTool _tool = NotebookTool.pen;
  Color _color = Colors.black;
  bool _hasPendingEdits = false;
  bool _isImporting = false;
  int _editGeneration = 0;

  NotebookPage? get _currentPage {
    final id = _currentPageId;
    if (id == null) return null;
    for (final page in _pages) {
      if (page.id == id) return page;
    }
    return null;
  }

  int get _nextZIndex =>
      _elements.fold<int>(
        0,
        (highest, element) => math.max(highest, element.zIndex),
      ) +
      1;

  @override
  void dispose() {
    _saveDebounce?.cancel();
    _transformationController.dispose();
    super.dispose();
  }

  void _adoptSnapshot(NotebookSnapshot snapshot) {
    final signature = '${snapshot.notebook.updatedAt.toIso8601String()}:'
        '${snapshot.pages.map((page) => '${page.id}:${page.revision}:${page.pageNumber}').join('|')}';
    if (_snapshotSignature == signature) return;
    _snapshotSignature = signature;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final previousPageId = _currentPageId;
      setState(() {
        _notebook = snapshot.notebook;
        _pages = List<NotebookPage>.from(snapshot.pages);
        _currentPageId = snapshot.pages.any((page) => page.id == previousPageId)
            ? previousPageId
            : snapshot.pages.firstOrNull?.id;
        if (!_hasPendingEdits) {
          _elements = List<NotebookElement>.from(
            _currentPage?.elements ?? const [],
          );
        }
      });
    });
  }

  void _recordHistory() {
    _undo.add(_cloneElements(_elements));
    if (_undo.length > 80) _undo.removeAt(0);
    _redo.clear();
  }

  void _undoEdit() {
    if (_undo.isEmpty) return;
    setState(() {
      _redo.add(_cloneElements(_elements));
      _elements = _undo.removeLast();
      _selectedElementId = null;
    });
    _scheduleSave();
  }

  void _redoEdit() {
    if (_redo.isEmpty) return;
    setState(() {
      _undo.add(_cloneElements(_elements));
      _elements = _redo.removeLast();
      _selectedElementId = null;
    });
    _scheduleSave();
  }

  void _scheduleSave() {
    _hasPendingEdits = true;
    _editGeneration++;
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 500), _persistElements);
  }

  void _persistElements() {
    final notebookPageId = _currentPageId;
    if (notebookPageId == null) return;
    final elements = _cloneElements(_elements);
    final generation = _editGeneration;
    _saveQueue = _saveQueue.then(
      (_) => ref.read(notebookRepositoryProvider).updateElements(
            page: widget.page,
            notebookPageId: notebookPageId,
            elements: elements,
          ),
      onError: (_, __) => ref.read(notebookRepositoryProvider).updateElements(
            page: widget.page,
            notebookPageId: notebookPageId,
            elements: elements,
          ),
    );
    _saveQueue.then<void>(
      (_) {
        if (_editGeneration == generation) _hasPendingEdits = false;
      },
      onError: (_, __) {
        if (_editGeneration == generation) _hasPendingEdits = false;
      },
    );
  }

  Future<void> _flushSave() async {
    _saveDebounce?.cancel();
    if (_hasPendingEdits) _persistElements();
    await _saveQueue;
  }

  void _addStroke(StrokeElement stroke) {
    _recordHistory();
    setState(() {
      _elements = [..._elements, stroke];
      _selectedElementId = null;
    });
    _scheduleSave();
  }

  void _eraseElement(String id) {
    if (!_elements.any((element) => element.id == id)) return;
    _recordHistory();
    setState(() {
      _elements = _elements.where((element) => element.id != id).toList();
      if (_selectedElementId == id) _selectedElementId = null;
    });
    _scheduleSave();
  }

  void _canvasTapped(Offset point) {
    if (_tool == NotebookTool.text) {
      final element = TextElement(
        id: _uuid.v4(),
        x: point.dx.clamp(0, .65),
        y: point.dy.clamp(0, .83),
        width: .32,
        height: .12,
        zIndex: _nextZIndex,
      );
      _recordHistory();
      setState(() {
        _elements = [..._elements, element];
        _selectedElementId = element.id;
        _tool = NotebookTool.select;
      });
      _editText(element.id);
      return;
    }
    if (_tool == NotebookTool.shape) {
      final element = ShapeElement(
        id: _uuid.v4(),
        x: point.dx.clamp(0, .7),
        y: point.dy.clamp(0, .8),
        width: .25,
        height: .15,
        strokeColor: _colorToHex(_color),
        zIndex: _nextZIndex,
      );
      _recordHistory();
      setState(() {
        _elements = [..._elements, element];
        _selectedElementId = element.id;
        _tool = NotebookTool.select;
      });
      _scheduleSave();
    }
  }

  Future<void> _editText(String id) async {
    final index = _elements.indexWhere((element) => element.id == id);
    if (index < 0 || _elements[index] is! TextElement) return;
    final current = _elements[index] as TextElement;
    final controller = TextEditingController(text: current.text);
    var fontSize = current.fontSize;
    var bold = current.bold;
    var italic = current.italic;
    var underline = current.underline;
    final updated = await showDialog<TextElement>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Edit text box'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: controller,
                  autofocus: true,
                  minLines: 3,
                  maxLines: 8,
                  style: TextStyle(
                    fontSize: fontSize,
                    fontWeight: bold ? FontWeight.bold : FontWeight.normal,
                    fontStyle: italic ? FontStyle.italic : FontStyle.normal,
                    decoration: underline
                        ? TextDecoration.underline
                        : TextDecoration.none,
                  ),
                  decoration: const InputDecoration(hintText: 'Enter text'),
                ),
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Bold',
                      isSelected: bold,
                      onPressed: () => setDialogState(() => bold = !bold),
                      icon: const Icon(Icons.format_bold),
                    ),
                    IconButton(
                      tooltip: 'Italic',
                      isSelected: italic,
                      onPressed: () => setDialogState(() => italic = !italic),
                      icon: const Icon(Icons.format_italic),
                    ),
                    IconButton(
                      tooltip: 'Underline',
                      isSelected: underline,
                      onPressed: () =>
                          setDialogState(() => underline = !underline),
                      icon: const Icon(Icons.format_underline),
                    ),
                    Expanded(
                      child: Slider(
                        value: fontSize,
                        min: 10,
                        max: 42,
                        divisions: 16,
                        label: fontSize.round().toString(),
                        onChanged: (value) =>
                            setDialogState(() => fontSize = value),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                dialogContext,
                current.copyWith(
                  text: controller.text,
                  fontSize: fontSize,
                  bold: bold,
                  italic: italic,
                  underline: underline,
                ),
              ),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (updated == null || !mounted) return;
    _recordHistory();
    setState(() {
      final next = List<NotebookElement>.from(_elements);
      next[index] = updated;
      _elements = next;
    });
    _scheduleSave();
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
          width: (value.width + delta.dx).clamp(.08, 1 - value.x),
          height: (value.height + delta.dy).clamp(.05, 1 - value.y),
        ),
      ImageElement value => value.copyWith(
          width: (value.width + delta.dx).clamp(.08, 1 - value.x),
          height: (value.height + delta.dy).clamp(.05, 1 - value.y),
        ),
      ShapeElement value => value.copyWith(
          width: (value.width + delta.dx).clamp(.05, 1 - value.x),
          height: (value.height + delta.dy).clamp(.05, 1 - value.y),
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
    final result = await FilePicker.platform.pickFiles(type: FileType.image);
    final sourcePath = result?.files.single.path;
    if (sourcePath == null) return;
    final assetId = _uuid.v4();
    final repository = ref.read(notebookRepositoryProvider);
    final localPath = await repository.cacheImage(
      page: widget.page,
      notebookPageId: currentPage.id,
      sourcePath: sourcePath,
      assetId: assetId,
    );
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
      _tool = NotebookTool.select;
    });
    _scheduleSave();
  }

  void _deleteSelected() {
    final id = _selectedElementId;
    if (id != null) _eraseElement(id);
  }

  Future<void> _switchPage(String pageId) async {
    if (pageId == _currentPageId) return;
    await _flushSave();
    final page = _pages.firstWhere((value) => value.id == pageId);
    if (!mounted) return;
    setState(() {
      _currentPageId = page.id;
      _elements = List<NotebookElement>.from(page.elements);
      _selectedElementId = null;
      _undo.clear();
      _redo.clear();
      _hasPendingEdits = false;
      _transformationController.value = Matrix4.identity();
    });
  }

  Future<void> _addPage() async {
    final template = await _chooseTemplate(
      _notebook?.defaultPaperTemplate ?? PaperTemplate.blank,
      title: 'New page template',
    );
    if (template == null || !mounted) return;
    await _flushSave();
    final newPage = await ref
        .read(notebookRepositoryProvider)
        .createNotebookPage(page: widget.page, paperTemplate: template);
    if (!mounted) return;
    setState(() {
      _pages = [..._pages, newPage];
      _currentPageId = newPage.id;
      _elements = const [];
      _selectedElementId = null;
      _undo.clear();
      _redo.clear();
      _hasPendingEdits = false;
      _transformationController.value = Matrix4.identity();
    });
  }

  Future<void> _changeTemplate() async {
    final page = _currentPage;
    if (page == null || page.backgroundType != NotebookBackgroundType.paper) {
      return;
    }
    final template = await _chooseTemplate(
      page.paperTemplate ?? PaperTemplate.blank,
      title: 'Paper template',
    );
    if (template == null || !mounted) return;
    await ref.read(notebookRepositoryProvider).updatePageTemplate(
          page: widget.page,
          notebookPage: page,
          paperTemplate: template,
        );
  }

  Future<PaperTemplate?> _chooseTemplate(
    PaperTemplate initial, {
    required String title,
  }) =>
      showDialog<PaperTemplate>(
        context: context,
        builder: (dialogContext) => SimpleDialog(
          title: Text(title),
          children: PaperTemplate.values
              .map((template) => SimpleDialogOption(
                    onPressed: () => Navigator.pop(dialogContext, template),
                    child: Row(
                      children: [
                        Expanded(child: Text(template.label)),
                        if (template == initial) const Icon(Icons.check),
                      ],
                    ),
                  ))
              .toList(),
        ),
      );

  Future<void> _deleteCurrentPage() async {
    final page = _currentPage;
    if (page == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete notebook page?'),
        content: const Text('Its drawing, text, and images will be removed.'),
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
    await _flushSave();
    try {
      await ref.read(notebookRepositoryProvider).deleteNotebookPage(
            page: widget.page,
            notebookPage: page,
          );
    } on StateError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message)),
        );
      }
    }
  }

  Future<void> _showPageOrganizer() async {
    final ordered = List<NotebookPage>.from(_pages);
    final result = await showDialog<List<String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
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
              itemBuilder: (context, index) => ListTile(
                key: ValueKey(ordered[index].id),
                leading: const Icon(Icons.drag_handle),
                title: Text('Page ${index + 1}'),
                subtitle: Text(
                  ordered[index].backgroundType == NotebookBackgroundType.pdf
                      ? 'PDF page ${ordered[index].pdfPageNumber}'
                      : ordered[index].paperTemplate?.label ?? 'Paper',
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
              onPressed: () => Navigator.pop(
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
    await ref.read(notebookRepositoryProvider).reorderNotebookPages(
          page: widget.page,
          orderedPageIds: result,
        );
  }

  Future<void> _importPdf() async {
    if (_notebook?.importedPdfPath != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This notebook already has a PDF.')),
      );
      return;
    }
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    final sourcePath = result?.files.single.path;
    if (sourcePath == null) return;
    await _flushSave();
    setState(() => _isImporting = true);
    try {
      await ref.read(notebookRepositoryProvider).importPdf(
            page: widget.page,
            sourcePath: sourcePath,
          );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not import PDF: $error')),
        );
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
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Notebook settings'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: size,
                decoration: const InputDecoration(labelText: 'Paper size'),
                items: const ['A4', 'A5', 'Letter']
                    .map((value) => DropdownMenuItem(
                          value: value,
                          child: Text(value),
                        ))
                    .toList(),
                onChanged: (value) =>
                    setDialogState(() => size = value ?? 'A4'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<NotebookOrientation>(
                initialValue: orientation,
                decoration: const InputDecoration(labelText: 'Orientation'),
                items: NotebookOrientation.values
                    .map((value) => DropdownMenuItem(
                          value: value,
                          child: Text(
                            value == NotebookOrientation.portrait
                                ? 'Portrait'
                                : 'Landscape',
                          ),
                        ))
                    .toList(),
                onChanged: (value) => setDialogState(
                  () => orientation = value ?? NotebookOrientation.portrait,
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<PaperTemplate>(
                initialValue: template,
                decoration:
                    const InputDecoration(labelText: 'Default new-page paper'),
                items: PaperTemplate.values
                    .map((value) => DropdownMenuItem(
                          value: value,
                          child: Text(value.label),
                        ))
                    .toList(),
                onChanged: (value) => setDialogState(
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
    await ref.read(notebookRepositoryProvider).updateNotebookSettings(
          page: widget.page,
          size: size,
          orientation: orientation,
          defaultPaperTemplate: template,
        );
  }

  void _setTool(NotebookTool tool) {
    if (tool == NotebookTool.image) {
      _insertImage();
      return;
    }
    setState(() {
      _tool = tool;
      if (tool != NotebookTool.select) _selectedElementId = null;
    });
  }

  void _zoom(double factor) {
    final currentScale = _transformationController.value.getMaxScaleOnAxis();
    final target = (currentScale * factor).clamp(.5, 5.0);
    _transformationController.value =
        Matrix4.diagonal3Values(target, target, 1);
  }

  Future<void> _leave() async {
    await _flushSave();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final notebookAsync = ref.watch(notebookProvider(widget.page));
    ref.listen<AsyncValue<String>>(notebookSyncErrorProvider, (_, next) {
      next.whenData((message) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(message)));
        }
      });
    });

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Save and go back',
            onPressed: _leave,
            icon: const Icon(Icons.arrow_back),
          ),
          title: Text(widget.page.displayTitle),
          actions: [
            if (_isImporting)
              const Padding(
                padding: EdgeInsets.all(14),
                child: SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            PopupMenuButton<String>(
              onSelected: (value) {
                if (value == 'import') _importPdf();
                if (value == 'organize') _showPageOrganizer();
                if (value == 'settings') _showNotebookSettings();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'import', child: Text('Import PDF')),
                PopupMenuItem(value: 'organize', child: Text('Reorder pages')),
                PopupMenuItem(
                  value: 'settings',
                  child: Text('Notebook settings'),
                ),
              ],
            ),
          ],
        ),
        body: notebookAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) =>
              Center(child: Text('Could not load notebook: $error')),
          data: (snapshot) {
            _adoptSnapshot(snapshot);
            final notebook = _notebook ?? snapshot.notebook;
            final pages = _pages.isEmpty ? snapshot.pages : _pages;
            final currentPage = _currentPage ?? pages.firstOrNull;
            if (currentPage == null) {
              return const Center(child: Text('Notebook has no pages.'));
            }
            return Column(
              children: [
                NotebookToolbar(
                  tool: _tool,
                  color: _color,
                  canUndo: _undo.isNotEmpty,
                  canRedo: _redo.isNotEmpty,
                  hasSelection: _selectedElementId != null,
                  onToolChanged: _setTool,
                  onColorChanged: (color) => setState(() => _color = color),
                  onUndo: _undoEdit,
                  onRedo: _redoEdit,
                  onDelete: _deleteSelected,
                  onZoomIn: () => _zoom(1.25),
                  onZoomOut: () => _zoom(.8),
                ),
                Expanded(child: _canvasArea(notebook, currentPage)),
                _pageBar(currentPage, pages),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _canvasArea(Notebook notebook, NotebookPage page) => ColoredBox(
        color: const Color(0xFFE5E7EB),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final aspectRatio =
                page.backgroundType == NotebookBackgroundType.pdf
                    ? page.canvasWidth / page.canvasHeight
                    : notebook.orientation == NotebookOrientation.portrait
                        ? 1 / math.sqrt2
                        : math.sqrt2;
            var width = constraints.maxWidth - 32;
            var height = width / aspectRatio;
            if (height > constraints.maxHeight - 32) {
              height = constraints.maxHeight - 32;
              width = height * aspectRatio;
            }
            return Center(
              child: InteractiveViewer(
                transformationController: _transformationController,
                minScale: .5,
                maxScale: 5,
                panEnabled: _tool == NotebookTool.select,
                scaleEnabled: _tool == NotebookTool.select,
                boundaryMargin: const EdgeInsets.all(300),
                clipBehavior: Clip.none,
                child: SizedBox(
                  width: width,
                  height: height,
                  child: Material(
                    elevation: 5,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: NotebookBackground(
                            notebook: notebook,
                            page: page,
                          ),
                        ),
                        Positioned.fill(
                          child: NotebookCanvas(
                            elements: _elements,
                            tool: _tool,
                            color: _color,
                            selectedElementId: _selectedElementId,
                            onStrokeCompleted: _addStroke,
                            onEraseElement: _eraseElement,
                            onCanvasTap: _canvasTapped,
                            onSelectElement: (id) =>
                                setState(() => _selectedElementId = id),
                            onEditText: _editText,
                            onInteractionStart: _recordHistory,
                            onMoveElement: _moveElement,
                            onResizeElement: _resizeElement,
                            onInteractionEnd: _scheduleSave,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );

  Widget _pageBar(NotebookPage current, List<NotebookPage> pages) {
    final index = pages.indexWhere((page) => page.id == current.id);
    return SafeArea(
      top: false,
      child: Material(
        elevation: 5,
        color: Theme.of(context).colorScheme.surface,
        child: SizedBox(
          height: 58,
          child: Row(
            children: [
              IconButton(
                tooltip: 'Previous page',
                onPressed:
                    index > 0 ? () => _switchPage(pages[index - 1].id) : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text(
                  'Page ${index + 1} of ${pages.length}',
                  textAlign: TextAlign.center,
                ),
              ),
              IconButton(
                tooltip: 'Next page',
                onPressed: index < pages.length - 1
                    ? () => _switchPage(pages[index + 1].id)
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
              if (current.backgroundType == NotebookBackgroundType.paper)
                IconButton(
                  tooltip: 'Change paper template',
                  onPressed: _changeTemplate,
                  icon: const Icon(Icons.grid_on_outlined),
                ),
              IconButton(
                tooltip: 'Add page',
                onPressed: _addPage,
                icon: const Icon(Icons.note_add_outlined),
              ),
              IconButton(
                tooltip: 'Delete page',
                onPressed: _deleteCurrentPage,
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

List<NotebookElement> _cloneElements(List<NotebookElement> elements) => elements
    .map((element) => NotebookElement.fromJson(element.toJson()))
    .toList(growable: false);

String _colorToHex(Color color) =>
    '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';
