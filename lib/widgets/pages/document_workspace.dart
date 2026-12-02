import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../data/page_model.dart';
import 'glasses_recording_host.dart';
import '../search/search_match_widgets.dart';

const documentNavy = Color(0xFF203260);
const documentTabBlue = Color(0xFF284C7C);
const documentTransition = Duration(milliseconds: 260);
const documentFadeCurve = Curves.easeOutCubic;
const documentTabRadius = BorderRadius.vertical(top: Radius.circular(11));
typedef DocumentSaveGuard = Future<bool> Function();

/// One authenticated session's open documents. Editors stay mounted while
/// Home or another tab is visible, preserving undo, selection and viewport state.
class DocumentWorkspace extends StatefulWidget {
  const DocumentWorkspace({
    super.key,
    required this.userId,
    required this.child,
    required this.pageId,
    required this.resolvePage,
    required this.editorBuilder,
    required this.onHome,
    required this.onOpen,
  });
  final String userId;
  final String? pageId;
  final Widget child;
  final Future<NotePage?> Function(String id) resolvePage;
  final Widget Function(NotePage page) editorBuilder;
  final VoidCallback onHome;
  final ValueChanged<NotePage> onOpen;

  @override
  State<DocumentWorkspace> createState() => DocumentWorkspaceState();
}

class _OpenDocument {
  _OpenDocument(this.page, this.editor);
  NotePage page;
  final Widget editor;
  DocumentSaveGuard? save;
  ValueChanged<NotePage>? onMetadata;
}

class DocumentWorkspaceState extends State<DocumentWorkspace> {
  final List<_OpenDocument> _documents = [];
  String? _activeId;
  String? _previousId;
  _OpenDocument? _closingDocument;
  String? _error;
  int _request = 0;
  bool _busy = false;
  List<NotePage> get pages =>
      _documents.map((d) => d.page).toList(growable: false);
  String? get activeId => _activeId;

  @override
  void initState() {
    super.initState();
    _resolveRoute();
  }

  @override
  void didUpdateWidget(DocumentWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageId != widget.pageId) _resolveRoute();
  }

  Future<void> _resolveRoute() async {
    final request = ++_request;
    final id = widget.pageId;
    _error = null;
    if (id == null) {
      setState(() {
        _activeId = null;
        _previousId = null;
        _closingDocument = null;
      });
      // Pages removed from Home must no longer be available in the tab strip.
      for (final document in List<_OpenDocument>.of(_documents)) {
        try {
          final page = await widget.resolvePage(document.page.id);
          if (!mounted || request != _request) return;
          if (page == null ||
              page.deletedAt != null ||
              page.userId != widget.userId) {
            setState(() => _documents.remove(document));
          } else {
            document.onMetadata?.call(page);
            setState(() => document.page = page);
          }
        } catch (_) {
          /* A temporary read failure must not discard an editor. */
        }
      }
      return;
    }
    try {
      final page = await widget.resolvePage(id);
      if (!mounted || request != _request) return;
      if (page == null ||
          page.id != id ||
          page.userId != widget.userId ||
          page.deletedAt != null) {
        throw StateError('This document is unavailable');
      }
      setState(() {
        final index = _documents.indexWhere((d) => d.page.id == id);
        if (index < 0) {
          _documents.add(_OpenDocument(page, widget.editorBuilder(page)));
        } else {
          _documents[index].onMetadata?.call(page);
          _documents[index].page = page;
        }
        if (_activeId != id) {
          _previousId = _activeId;
          _closingDocument = null;
        }
        _activeId = id;
      });
    } catch (_) {
      if (mounted && request == _request) {
        setState(() {
          _activeId = null;
          _previousId = null;
          _closingDocument = null;
          _error = 'Could not open this document';
        });
      }
    }
  }

  void register(
    String id,
    DocumentSaveGuard save, {
    ValueChanged<NotePage>? onMetadata,
  }) {
    for (final d in _documents) {
      if (d.page.id == id) {
        d.save = save;
        d.onMetadata = onMetadata;
      }
    }
  }

  void updateTitle(String id, String title) {
    final index = _documents.indexWhere((d) => d.page.id == id);
    if (index < 0 || _documents[index].page.pageTitle == title) return;
    setState(
      () =>
          _documents[index].page = _documents[index].page.copyWith(
            pageTitle: title,
          ),
    );
  }

  Future<bool> _save(String? id) async {
    FocusManager.instance.primaryFocus?.unfocus();
    for (final document in _documents) {
      if (document.page.id != id) continue;
      try {
        return await document.save?.call() ?? true;
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Could not save; your edits are still open'),
            ),
          );
        }
        return false;
      }
    }
    return true;
  }

  Future<void> goHome() async {
    if (_busy) return;
    _busy = true;
    try {
      if (await _save(_activeId) && mounted) widget.onHome();
    } finally {
      _busy = false;
    }
  }

  Future<void> select(String id) async {
    if (_busy || id == _activeId) return;
    _busy = true;
    try {
      if (!await _save(_activeId) || !mounted) return;
      final document = _documents.firstWhere((d) => d.page.id == id);
      // The editor is already mounted and belongs to this workspace. Start
      // its fade after saving, without waiting for the route's metadata read.
      setState(() {
        _closingDocument = null;
        _previousId = _activeId;
        _activeId = id;
      });
      widget.onOpen(document.page);
    } finally {
      _busy = false;
    }
  }

  Future<void> close(String id) async {
    if (_busy) return;
    _busy = true;
    try {
      if (!await _save(id) || !mounted) return;
      final index = _documents.indexWhere((d) => d.page.id == id);
      if (index < 0) return;
      final wasActive = id == _activeId;
      setState(() {
        final removed = _documents.removeAt(index);
        if (!wasActive) {
          if (id == _previousId) _closingDocument = removed;
          return;
        }
        _activeId =
            _documents.isEmpty
                ? null
                : _documents[math.min(index, _documents.length - 1)].page.id;
        _closingDocument = _activeId == null ? null : removed;
        _previousId = _closingDocument?.page.id;
      });
      if (wasActive) {
        if (_documents.isEmpty) {
          widget.onHome();
        } else {
          widget.onOpen(
            _documents[math.min(index, _documents.length - 1)].page,
          );
        }
      }
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context);
    final duration =
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : documentTransition;
    final openPage =
        _activeId == widget.pageId
            ? _documents
                .where((doc) => doc.page.id == _activeId)
                .firstOrNull
                ?.page
            : null;
    final workspace = BackButtonListener(
      onBackButtonPressed: () async {
        // Back callbacks can run during a route transition. Reuse the route
        // resolved during build rather than adding an inherited dependency then.
        if (!mounted || widget.pageId == null || route?.isCurrent == false) {
          return false;
        }
        await goHome();
        return true;
      },
      child: DocumentWorkspaceScope(
        workspace: this,
        revision: Object(),
        child: PopScope(
          canPop: widget.pageId == null,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && widget.pageId != null) unawaited(goHome());
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Keep the live library painted under the editor: fading over an
              // offstage/empty route exposes the window's black background.
              // Do not animate or pause the nested Navigator itself.
              IgnorePointer(
                ignoring: widget.pageId != null,
                child: ExcludeSemantics(
                  excluding: widget.pageId != null,
                  child: widget.child,
                ),
              ),
              // Paint the incoming editor last, regardless of tab creation order.
              // Stable pane keys keep every editor's undo and scroll state alive.
              for (final document in [
                ..._documents.where(
                  (d) => d.page.id != _activeId && d.page.id != _previousId,
                ),
                ..._documents.where((d) => d.page.id == _previousId),
                if (_closingDocument != null) _closingDocument!,
                ..._documents.where((d) => d.page.id == _activeId),
              ])
                _DocumentPane(
                  key: ValueKey('document_pane_${document.page.id}'),
                  id: document.page.id,
                  active:
                      _activeId == document.page.id && widget.pageId != null,
                  duration: duration,
                  keepOpaque:
                      widget.pageId != null && _previousId == document.page.id,
                  onShown: () {
                    if (mounted &&
                        _activeId == document.page.id &&
                        _previousId != null) {
                      setState(() {
                        _previousId = null;
                        _closingDocument = null;
                      });
                    }
                  },
                  child: document.editor,
                ),
              if (widget.pageId != null && _activeId == null && _error == null)
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: SafeArea(child: LinearProgressIndicator()),
                ),
              if (widget.pageId != null && _error != null)
                Scaffold(
                  appBar: AppBar(
                    backgroundColor: documentNavy,
                    foregroundColor: Colors.white,
                    leading: IconButton(
                      tooltip: 'Home',
                      onPressed: widget.onHome,
                      icon: const Icon(Icons.home_outlined),
                    ),
                  ),
                  body: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!),
                        TextButton(
                          onPressed: _resolveRoute,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return GlassesRecordingHost(page: openPage, child: workspace);
  }
}

class _DocumentPane extends StatefulWidget {
  const _DocumentPane({
    super.key,
    required this.id,
    required this.active,
    required this.duration,
    required this.child,
    this.keepOpaque = false,
    this.onShown,
  });
  final String id;
  final bool active;
  final Duration duration;
  final Widget child;
  final bool keepOpaque;
  final VoidCallback? onShown;
  @override
  State<_DocumentPane> createState() => _DocumentPaneState();
}

class _DocumentPaneState extends State<_DocumentPane>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation;
  late final CurvedAnimation _curve;
  @override
  void initState() {
    super.initState();
    _animation = AnimationController(vsync: this, duration: widget.duration)
      ..addStatusListener((status) {
        if (mounted) setState(() {});
        if (status == AnimationStatus.completed) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && widget.active && _animation.isCompleted) {
              widget.onShown?.call();
            }
          });
        }
      });
    _curve = CurvedAnimation(parent: _animation, curve: documentFadeCurve);
    if (widget.active) _animation.forward();
  }

  @override
  void didUpdateWidget(_DocumentPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    _animation.duration = widget.duration;
    if (widget.active != oldWidget.active) {
      if (widget.active) {
        // Resume an interrupted fade rather than flashing back to transparent.
        _animation.forward();
      } else {
        _animation.reverse();
      }
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Offstage(
    offstage: !widget.active && !widget.keepOpaque && _animation.isDismissed,
    child: IgnorePointer(
      ignoring: !widget.active,
      child: ExcludeSemantics(
        excluding: !widget.active,
        child: TickerMode(
          enabled: widget.active,
          child: FocusScope(
            canRequestFocus: widget.active,
            child: FadeTransition(
              key: ValueKey('document_fade_${widget.id}'),
              // Only the incoming editor fades. Fading both editors exposes
              // the library underneath and makes the shared tab bar ghost.
              opacity:
                  widget.keepOpaque ? const AlwaysStoppedAnimation(1) : _curve,
              child: RepaintBoundary(child: widget.child),
            ),
          ),
        ),
      ),
    ),
  );
}

class DocumentWorkspaceScope extends InheritedWidget {
  const DocumentWorkspaceScope({
    super.key,
    required this.workspace,
    required this.revision,
    required super.child,
  });
  final DocumentWorkspaceState workspace;
  final Object revision;
  static DocumentWorkspaceState? maybeOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<DocumentWorkspaceScope>()
          ?.workspace;
  @override
  bool updateShouldNotify(DocumentWorkspaceScope oldWidget) =>
      revision != oldWidget.revision;
}

/// The same blue, horizontally scrollable document tabs in every editor.
class DocumentHeader extends StatefulWidget {
  const DocumentHeader({
    super.key,
    required this.pageId,
    required this.title,
    required this.onHome,
    this.onTitle,
    this.titleSearchQuery = '',
    this.backgroundColor = documentNavy,
    this.activeTabColor = documentTabBlue,
    this.iconColor,
    this.actions = const [],
  });
  final String pageId, title;
  final String titleSearchQuery;
  final Color backgroundColor, activeTabColor;
  final Color? iconColor;
  final VoidCallback onHome;
  final VoidCallback? onTitle;
  final List<Widget> actions;
  @override
  State<DocumentHeader> createState() => _DocumentHeaderState();
}

class _DocumentHeaderState extends State<DocumentHeader> {
  final ScrollController _scroll = ScrollController();
  String _signature = '';
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final workspace = DocumentWorkspaceScope.maybeOf(context);
    final pages = workspace?.pages;
    final active = workspace?.activeId ?? widget.pageId;
    final count = pages?.length ?? 1;
    final duration =
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : documentTransition;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: widget.backgroundColor,
      ),
      child: Material(
        color: widget.backgroundColor,
        child: SafeArea(
          bottom: false,
          child: SizedBox(
            height: 46,
            child: Row(
              children: [
                IconButton(
                  key: const ValueKey('editor_back'),
                  tooltip: 'Home',
                  onPressed:
                      workspace == null ? widget.onHome : workspace.goHome,
                  icon: Icon(
                    Icons.home_outlined,
                    color: widget.iconColor ?? Colors.white70,
                    size: 23,
                  ),
                  constraints: const BoxConstraints.tightFor(
                    width: 44,
                    height: 44,
                  ),
                  padding: EdgeInsets.zero,
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final width =
                          count == 1
                              ? constraints.maxWidth
                              : math.max(
                                150.0,
                                math.min(220.0, constraints.maxWidth / 2),
                              );
                      final signature = '$active:$count:$width';
                      if (_signature != signature && widget.pageId == active) {
                        _signature = signature;
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (!mounted || !_scroll.hasClients) return;
                          final index =
                              pages?.indexWhere((p) => p.id == active) ?? 0;
                          final left = index * width;
                          final right = left + width;
                          final position = _scroll.position;
                          final visibleLeft = position.pixels;
                          final visibleRight =
                              visibleLeft + position.viewportDimension;
                          if (left >= visibleLeft && right <= visibleRight) {
                            return;
                          }
                          final offset = (left < visibleLeft
                                  ? left
                                  : right - position.viewportDimension)
                              .clamp(0.0, position.maxScrollExtent);
                          if (duration == Duration.zero) {
                            _scroll.jumpTo(offset);
                            return;
                          }
                          _scroll.animateTo(
                            offset,
                            duration: duration,
                            curve: documentFadeCurve,
                          );
                        });
                      }
                      return ListView.builder(
                        key: const ValueKey('document_tabs'),
                        controller: _scroll,
                        scrollDirection: Axis.horizontal,
                        itemExtent: width,
                        itemCount: count,
                        itemBuilder: (context, index) {
                          final id = pages?[index].id ?? widget.pageId;
                          final selected = active == id;
                          final title =
                              id == widget.pageId
                                  ? widget.title
                                  : pages![index].displayTitle;
                          final titleStyle = TextStyle(
                            fontSize: 14,
                            color: selected ? Colors.white : Colors.white60,
                          );
                          return Padding(
                            padding: const EdgeInsets.only(top: 5, right: 3),
                            child: Container(
                              key: ValueKey('document_tab_surface_$id'),
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                color:
                                    selected
                                        ? widget.activeTabColor
                                        : widget.backgroundColor,
                                borderRadius: documentTabRadius,
                              ),
                              child: Material(
                                type: MaterialType.transparency,
                                child: Semantics(
                                  selected: selected,
                                  child: InkWell(
                                    key: ValueKey('document_tab_$id'),
                                    borderRadius: documentTabRadius,
                                    onTap:
                                        selected
                                            ? widget.onTitle
                                            : () => workspace?.select(id),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Expanded(
                                          child: Padding(
                                            padding: const EdgeInsets.only(
                                              left: 12,
                                            ),
                                            child: Row(
                                              children: [
                                                Flexible(
                                                  child:
                                                      selected &&
                                                              id ==
                                                                  widget
                                                                      .pageId &&
                                                              widget
                                                                  .titleSearchQuery
                                                                  .isNotEmpty
                                                          ? SearchHighlightedText(
                                                            title,
                                                            widget
                                                                .titleSearchQuery,
                                                            maxLines: 1,
                                                            style: titleStyle,
                                                          )
                                                          : Text(
                                                            title,
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: titleStyle,
                                                          ),
                                                ),
                                                if (selected &&
                                                    widget.onTitle != null)
                                                  Icon(
                                                    Icons.keyboard_arrow_down,
                                                    size: 17,
                                                    color:
                                                        widget.iconColor ??
                                                        Colors.white70,
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        IconButton(
                                          key: ValueKey('close_document_$id'),
                                          tooltip: 'Close $title',
                                          onPressed:
                                              workspace == null
                                                  ? widget.onHome
                                                  : () => workspace.close(id),
                                          padding: EdgeInsets.zero,
                                          constraints:
                                              const BoxConstraints.tightFor(
                                                width: 36,
                                                height: 40,
                                              ),
                                          icon: Icon(
                                            Icons.close,
                                            size: 15,
                                            color:
                                                widget.iconColor ??
                                                Colors.white54,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
                ...widget.actions,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
