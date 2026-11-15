import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../data/notebook_page_model.dart';
import 'notebook_view_transform.dart';

typedef NotebookPageBuilder =
    Widget Function(BuildContext context, NotebookPage page, bool isActive);

/// Navigation handle for the continuous notebook page stack.
///
/// It deliberately exposes page IDs instead of pixel offsets so page reorders
/// and different viewport sizes cannot make callers scroll to the wrong page.
class NotebookPageNavigationController extends ChangeNotifier {
  _NotebookContinuousPagesState? _state;

  double get scale => _state?._documentScale ?? 1;
  void zoomTo(double scale) => _state?._zoomTo(scale);
  void dragBy(Offset viewportDelta) => _state?._dragBy(viewportDelta);
  void endDrag(double velocity) => _state?._endDrag(velocity);
  void stopScrolling() => _state?._stopScrolling();
  void _changed() => notifyListeners();

  Future<void> animateToPage(
    String pageId, {
    double? matchY,
    Duration duration = const Duration(milliseconds: 320),
    Curve curve = Curves.easeOutCubic,
  }) async {
    await _state?._animateToPage(
      pageId,
      matchY: matchY,
      duration: duration,
      curve: curve,
    );
  }

  void jumpToPage(String pageId) => _state?._jumpToPage(pageId);

  void scrollBy(double delta) => _state?._scrollBy(delta);

  double? beginPinch(Offset globalFocalPoint) =>
      _state?._beginPinch(globalFocalPoint);
  bool updatePinch(double scale, [Offset? globalFocalPoint]) =>
      _state?._updatePinch(scale, globalFocalPoint) ?? false;
  void endPinch() => _state?._endPinch();

  void _attach(_NotebookContinuousPagesState state) => _state = state;

  void _detach(_NotebookContinuousPagesState state) {
    if (identical(_state, state)) _state = null;
  }
}

/// Renders every notebook page in document order as one vertically scrolling
/// document, with a visible gutter between page surfaces.
class NotebookContinuousPages extends StatefulWidget {
  const NotebookContinuousPages({
    super.key,
    required this.pages,
    required this.activePageId,
    required this.pageBuilder,
    this.pageOverlay,
    this.navigationController,
    this.onVisiblePageChanged,
    this.pageGap = 16,
    this.pageAspectRatio,
    this.prepareNearbyPages = false,
  });

  final List<NotebookPage> pages;
  final String activePageId;
  final NotebookPageBuilder pageBuilder;
  final Widget? Function(NotebookPage page)? pageOverlay;
  final NotebookPageNavigationController? navigationController;
  final ValueChanged<String>? onVisiblePageChanged;
  final double pageGap;
  final double Function(NotebookPage)? pageAspectRatio;
  final bool prepareNearbyPages;

  @override
  State<NotebookContinuousPages> createState() =>
      _NotebookContinuousPagesState();
}

class _NotebookContinuousPagesState extends State<NotebookContinuousPages>
    with SingleTickerProviderStateMixin {
  final ScrollController _scrollController = ScrollController();
  List<double> _pageHeights = [];
  List<double> _pageOffsets = [];
  late final AnimationController _returnAnimation;
  double _documentScale = 1;
  double _horizontalOffset = 0;
  double _topTranslation = 0;
  Size _viewportSize = Size.zero;
  int _scrollRevision = 0;
  double _returnFrom = 1;
  Offset _sceneAnchor = Offset.zero;
  Offset _focal = Offset.zero;
  bool _pinching = false;
  Drag? _userDrag;

  void _notifyViewport() => widget.navigationController?._changed();

  double _beginPinch(Offset globalFocalPoint) {
    _returnAnimation.stop();
    final box = context.findRenderObject()! as RenderBox;
    _focal = box.globalToLocal(globalFocalPoint);
    final scroll =
        _scrollController.hasClients ? _scrollController.offset : 0.0;
    _sceneAnchor = Offset(
      (_focal.dx - _horizontalOffset) / _documentScale,
      scroll + (_focal.dy - _topTranslation) / _documentScale,
    );
    _pinching = true;
    _stopScrolling();
    return _documentScale;
  }

  bool _updatePinch(double scale, Offset? globalFocalPoint) {
    if (!_pinching || !scale.isFinite) return false;
    if (globalFocalPoint != null) {
      _focal = (context.findRenderObject()! as RenderBox).globalToLocal(
        globalFocalPoint,
      );
    }
    _setZoom(scale.clamp(notebookMinimumZoom, notebookMaximumZoom));
    return true;
  }

  void _setZoom(double scale) {
    final desiredScroll = _sceneAnchor.dy - _focal.dy / scale;
    setState(() {
      _documentScale = scale;
      _horizontalOffset =
          scale < 1
              ? _viewportSize.width * (1 - scale) / 2
              : (_focal.dx - _sceneAnchor.dx * scale).clamp(
                _viewportSize.width * (1 - scale),
                0.0,
              );
      _topTranslation = scale < 1 ? math.max(0.0, -desiredScroll * scale) : 0.0;
    });
    final revision = ++_scrollRevision;
    void placeScroll() {
      if (!mounted ||
          revision != _scrollRevision ||
          !_scrollController.hasClients) {
        return;
      }
      final position = _scrollController.position;
      final offset = desiredScroll.clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if ((_scrollController.offset - offset).abs() > .01) {
        _scrollController.jumpTo(offset);
      }
    }

    placeScroll();
    // Magnifying changes the visible document height and therefore the scroll
    // bounds. Apply the same anchor once the new viewport has been laid out.
    WidgetsBinding.instance.addPostFrameCallback((_) => placeScroll());
    _notifyViewport();
  }

  void _zoomTo(double scale) {
    if (_viewportSize.isEmpty) return;
    final box = context.findRenderObject()! as RenderBox;
    _beginPinch(box.localToGlobal(_viewportSize.center(Offset.zero)));
    _setZoom(scale.clamp(1.0, notebookMaximumZoom));
    _pinching = false;
  }

  void _panHorizontally(double delta) {
    _returnAnimation.stop();
    ++_scrollRevision;
    final horizontalOffset =
        _documentScale > 1
            ? (_horizontalOffset + delta).clamp(
              _viewportSize.width * (1 - _documentScale),
              0.0,
            )
            : _horizontalOffset;
    if (horizontalOffset != _horizontalOffset) {
      setState(() => _horizontalOffset = horizontalOffset);
      _notifyViewport();
    }
  }

  void _dragBy(Offset delta) {
    _panHorizontally(delta.dx);
    if (delta.dy == 0 || !_scrollController.hasClients) return;
    final drag =
        _userDrag ??= _scrollController.position.drag(
          DragStartDetails(),
          () => _userDrag = null,
        );
    final dy = delta.dy / _documentScale;
    drag.update(
      DragUpdateDetails(
        delta: Offset(0, dy),
        primaryDelta: dy,
        globalPosition: Offset.zero,
      ),
    );
  }

  void _endDrag(double velocity) {
    final dy = velocity / _documentScale;
    _userDrag?.end(
      DragEndDetails(
        velocity: Velocity(pixelsPerSecond: Offset(0, dy)),
        primaryVelocity: dy,
      ),
    );
  }

  void _stopScrolling() {
    if (_scrollController.hasClients &&
        _scrollController.position.isScrollingNotifier.value) {
      _scrollController.jumpTo(_scrollController.offset);
    }
  }

  void _endPinch() {
    _pinching = false;
    if (_documentScale >= 1) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _setZoom(1);
      return;
    }
    _returnFrom = _documentScale;
    _returnAnimation.forward(from: 0);
  }

  void _scrollBy(double delta) {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final offset = (position.pixels + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (offset != position.pixels) _scrollController.jumpTo(offset);
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_notifyViewport);
    widget.navigationController?._attach(this);
    _returnAnimation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    )..addListener(() {
      final progress = Curves.easeOutCubic.transform(_returnAnimation.value);
      _setZoom(_returnFrom + (1 - _returnFrom) * progress);
    });
  }

  @override
  void didUpdateWidget(covariant NotebookContinuousPages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.navigationController != widget.navigationController) {
      oldWidget.navigationController?._detach(this);
      widget.navigationController?._attach(this);
    }
  }

  @override
  void dispose() {
    widget.navigationController?._detach(this);
    _returnAnimation.dispose();
    _scrollController.removeListener(_notifyViewport);
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _animateToPage(
    String pageId, {
    required double? matchY,
    required Duration duration,
    required Curve curve,
  }) async {
    await _waitUntilLaidOut();
    if (!mounted || !_scrollController.hasClients) return;
    if (matchY != null && _documentScale != 1) {
      _returnAnimation.stop();
      ++_scrollRevision;
      setState(() {
        _documentScale = 1;
        _horizontalOffset = 0;
        _topTranslation = 0;
      });
      _notifyViewport();
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || !_scrollController.hasClients) return;
    }
    final index = widget.pages.indexWhere((page) => page.id == pageId);
    if (index < 0) return;
    await _scrollController.animateTo(
      _offsetForIndex(index, matchY: matchY),
      duration: duration,
      curve: curve,
    );
  }

  void _jumpToPage(String pageId) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients || _pageHeights.isEmpty) {
        return;
      }
      final index = widget.pages.indexWhere((page) => page.id == pageId);
      if (index < 0) return;
      _scrollController.jumpTo(_offsetForIndex(index));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _waitUntilLaidOut() async {
    if (_pageHeights.length == widget.pages.length &&
        _scrollController.hasClients) {
      return;
    }
    final completer = Completer<void>();
    WidgetsBinding.instance.addPostFrameCallback((_) => completer.complete());
    await completer.future;
  }

  double _offsetForIndex(int index, {double? matchY}) {
    final viewport = _viewportSize.height / _documentScale;
    final withinPage =
        matchY == null
            ? 0.0
            : (matchY * _pageHeights[index] - viewport * .35).clamp(
              0.0,
              math.max(0.0, _pageHeights[index] - viewport),
            );
    final desired = _pageOffsets[index] + withinPage;
    if (!_scrollController.hasClients) return desired;
    return desired.clamp(
      _scrollController.position.minScrollExtent,
      _scrollController.position.maxScrollExtent,
    );
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (_pinching ||
        _returnAnimation.isAnimating ||
        notification is! ScrollEndNotification ||
        notification.depth != 0 ||
        widget.pages.isEmpty ||
        _pageOffsets.length != widget.pages.length) {
      return false;
    }
    final center =
        notification.metrics.pixels +
        notification.metrics.viewportDimension / 2;
    var index = _pageOffsets.lastIndexWhere((offset) => offset <= center);
    index = index.clamp(0, widget.pages.length - 1);
    final pageId = widget.pages[index].id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onVisiblePageChanged?.call(pageId);
    });
    return false;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // Keep each paper and PDF raster at its original layout size. The entire
      // list scales as one surface, including the gaps and neighboring pages.
      _pageHeights =
          widget.pages.map((page) {
            final ratio = widget.pageAspectRatio?.call(page);
            return ratio == null || !ratio.isFinite || ratio <= 0
                ? constraints.maxHeight
                : constraints.maxWidth / ratio;
          }).toList();
      var offset = 0.0;
      _pageOffsets =
          _pageHeights.map((height) {
            final start = offset;
            offset += height + widget.pageGap;
            return start;
          }).toList();
      _viewportSize = constraints.biggest;
      final expandedHeight = constraints.maxHeight / _documentScale;
      final normalBottom =
          _pageHeights.isEmpty
              ? 0.0
              : math.max(0.0, expandedHeight - _pageHeights.last);
      return ColoredBox(
        key: const ValueKey('notebook_workspace_background'),
        color: notebookWorkspaceColor(context),
        child: ClipRect(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: constraints.maxWidth,
            maxWidth: constraints.maxWidth,
            minHeight: expandedHeight,
            maxHeight: expandedHeight,
            child: Transform(
              key: const ValueKey('notebook_stack_transform'),
              transform:
                  Matrix4.identity()
                    ..setEntry(0, 0, _documentScale)
                    ..setEntry(1, 1, _documentScale)
                    ..setEntry(2, 2, _documentScale)
                    ..setEntry(0, 3, _horizontalOffset)
                    ..setEntry(1, 3, _topTranslation),
              child: NotificationListener<ScrollNotification>(
                onNotification: _handleScrollNotification,
                child: ListView.separated(
                  key: const ValueKey('notebook_continuous_page_list'),
                  controller: _scrollController,
                  cacheExtent:
                      widget.prepareNearbyPages &&
                              _documentScale >= 1 &&
                              TickerMode.of(context)
                          ? constraints.maxHeight * .75
                          : null,
                  // Keep the final page reachable at every magnification.
                  padding: EdgeInsets.only(bottom: normalBottom),
                  physics: const ClampingScrollPhysics(),
                  itemCount: widget.pages.length,
                  separatorBuilder:
                      (_, index) => SizedBox(
                        key: ValueKey('notebook_page_gap_$index'),
                        height: widget.pageGap,
                      ),
                  itemBuilder: (context, index) {
                    final page = widget.pages[index];
                    final overlay = widget.pageOverlay?.call(page);
                    final child = widget.pageBuilder(
                      context,
                      page,
                      page.id == widget.activePageId,
                    );
                    return SizedBox(
                      key: ValueKey('notebook_continuous_page_${page.id}'),
                      height: _pageHeights[index],
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          child,
                          if (overlay != null) IgnorePointer(child: overlay),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
