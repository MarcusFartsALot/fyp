import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/page_model.dart';
import '../../../providers/providers.dart';

class QuickNoteEditorScreen extends ConsumerStatefulWidget {
  const QuickNoteEditorScreen({super.key, required this.page});

  final NotePage page;

  @override
  ConsumerState<QuickNoteEditorScreen> createState() =>
      _QuickNoteEditorScreenState();
}

class _QuickNoteEditorScreenState
    extends ConsumerState<QuickNoteEditorScreen> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();
  Timer? _debounce;
  Future<void> _saveQueue = Future<void>.value();
  String? _lastQueuedContent;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_scheduleSave);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scheduleSave() {
    if (!_loaded) return;
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 400),
      () => _enqueueSave(_controller.text),
    );
  }

  void _enqueueSave(String content, {bool force = false}) {
    if (!_loaded || (!force && content == _lastQueuedContent)) return;
    _lastQueuedContent = content;
    _saveQueue = _saveQueue.then(
      (_) => _persistContent(content),
      onError: (_, __) => _persistContent(content),
    );
  }

  Future<void> _persistContent(String content) =>
      ref.read(textDocRepositoryProvider).updateQuickNote(
            pageId: widget.page.id,
            userId: widget.page.userId,
            contentText: content,
          );

  Future<void> _saveBeforeLeaving() async {
    if (!_loaded) return;
    _debounce?.cancel();
    final content = _controller.text;
    _enqueueSave(content, force: true);
    await _saveQueue;
    await _persistContent(content);
    _lastQueuedContent = content;
    ref.invalidate(quickNoteProvider(widget.page.id));
  }

  Future<void> _renamePage() async {
    final titleController =
        TextEditingController(text: widget.page.pageTitle ?? '');
    final title = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rename quick note'),
        content: TextField(controller: titleController, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, titleController.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (title != null) {
      await ref
          .read(textDocRepositoryProvider)
          .editPage(widget.page, pageTitle: title);
    }
    WidgetsBinding.instance
        .addPostFrameCallback((_) => titleController.dispose());
  }

  bool _dismissKeyboardOnPullDown(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical ||
        MediaQuery.viewInsetsOf(context).bottom == 0) {
      return false;
    }
    final isPullingDown = switch (notification) {
      ScrollUpdateNotification(:final dragDetails, :final scrollDelta) =>
        dragDetails != null && (scrollDelta ?? 0) < -2,
      OverscrollNotification(:final dragDetails, :final overscroll) =>
        dragDetails != null && overscroll < 0,
      _ => false,
    };
    if (isPullingDown) FocusManager.instance.primaryFocus?.unfocus();
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final quickNoteAsync = ref.watch(quickNoteProvider(widget.page.id));
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _saveBeforeLeaving();
        if (context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            tooltip: 'Save and go back',
            onPressed: () async {
              await _saveBeforeLeaving();
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
          title: Text(widget.page.displayTitle),
          actions: [
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: 'Rename',
              onPressed: _renamePage,
            ),
          ],
        ),
        body: quickNoteAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) =>
              Center(child: Text('Could not load quick note: $error')),
          data: (quickNote) {
            if (!_loaded) {
              _controller.text = quickNote.contentText;
              _controller.selection = TextSelection.collapsed(
                offset: _controller.text.length,
              );
              _lastQueuedContent = quickNote.contentText;
              _loaded = true;
            }
            return NotificationListener<ScrollNotification>(
              onNotification: _dismissKeyboardOnPullDown,
              child: SingleChildScrollView(
                controller: _scrollController,
                padding: const EdgeInsets.all(20),
                child: TextField(
                  controller: _controller,
                  focusNode: _focusNode,
                  minLines: 20,
                  maxLines: null,
                  keyboardType: TextInputType.multiline,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    hintText: 'Start writing...',
                    border: InputBorder.none,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
