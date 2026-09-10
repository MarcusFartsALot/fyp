import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/notebook_page_model.dart';
import '../../theme/app_theme.dart';
import 'notebook_view_transform.dart';

typedef NotebookPageBuilder =
    Widget Function(BuildContext context, NotebookPage page, bool isActive);

/// Navigation handle for the continuous notebook page stack.
///
/// It deliberately exposes page IDs instead of pixel offsets so page reorders
/// and different viewport sizes cannot make callers scroll to the wrong page.
class NotebookPageNavigationController {
  _NotebookContinuousPagesState? _state;

  bool get isAttached => _state != null;

  Future<void> animateToPage(
    String pageId, {
    Duration duration = const Duration(milliseconds: 320),
    Curve curve = Curves.easeOutCubic,
  }) async {
    await _state?._animateToPage(pageId, duration: duration, curve: curve);
  }

  void jumpToPage(String pageId) => _state?._jumpToPage(pageId);

  void scrollBy(double delta) => _state?._scrollBy(delta);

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
    this.navigationController,
    this.onVisiblePageChanged,
    this.pageGap = 16,
    this.pageAspectRatio,
    this.transformationForPage,
  });

  final List<NotebookPage> pages;
  final String activePageId;
  final NotebookPageBuilder pageBuilder;
  final NotebookPageNavigationController? navigationController;
  final ValueChanged<String>? onVisiblePageChanged;
  final double pageGap;
  final double Function(NotebookPage)? pageAspectRatio;
  final TransformationController Function(String pageId)? transformationForPage;

  @override
  State<NotebookContinuousPages> createState() =>
      _NotebookContinuousPagesState();
}

class _NotebookContinuousPagesState extends State<NotebookContinuousPages> {
  final ScrollController _scrollController = ScrollController();
  List<double> _pageHeights = [];
  List<double> _pageOffsets = [];

  void _scrollBy(double delta) {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    _scrollController.jumpTo(
      (position.pixels + delta).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    widget.navigationController?._attach(this);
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
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _animateToPage(
    String pageId, {
    required Duration duration,
    required Curve curve,
  }) async {
    await _waitUntilLaidOut();
    if (!mounted || !_scrollController.hasClients) return;
    final index = widget.pages.indexWhere((page) => page.id == pageId);
    if (index < 0) return;
    await _scrollController.animateTo(
      _offsetForIndex(index),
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

  double _offsetForIndex(int index) {
    final desired = _pageOffsets[index];
    if (!_scrollController.hasClients) return desired;
    return desired.clamp(
      _scrollController.position.minScrollExtent,
      _scrollController.position.maxScrollExtent,
    );
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification is! ScrollEndNotification ||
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
    builder:
        (context, constraints) => AnimatedBuilder(
          animation: Listenable.merge([
            if (widget.transformationForPage != null)
              for (final page in widget.pages)
                widget.transformationForPage!(page.id),
          ]),
          builder: (context, _) {
            final activeIndex = widget.pages.indexWhere(
              (p) => p.id == widget.activePageId,
            );
            final previousHeight =
                activeIndex >= 0 && activeIndex < _pageHeights.length
                    ? _pageHeights[activeIndex]
                    : null;
            final scales = [
              for (final page in widget.pages)
                (widget.transformationForPage
                            ?.call(page.id)
                            .value
                            .getMaxScaleOnAxis() ??
                        1.0)
                    .clamp(notebookMinimumZoom, 1.0),
            ];
            final baseHeights =
                widget.pages.map((page) {
                  final ratio = widget.pageAspectRatio?.call(page);
                  return ratio == null || !ratio.isFinite || ratio <= 0
                      ? constraints.maxHeight
                      : constraints.maxWidth / ratio;
                }).toList();
            _pageHeights = [
              for (var i = 0; i < baseHeights.length; i++)
                baseHeights[i] * scales[i],
            ];
            final overview = scales.any((scale) => scale < 1);
            final topInset =
                scales.isEmpty
                    ? 0.0
                    : 16.0 * ((1 - scales.first) / .25).clamp(0.0, 1.0);
            var offset = topInset;
            _pageOffsets =
                _pageHeights.map((height) {
                  final start = offset;
                  offset += height + widget.pageGap;
                  return start;
                }).toList();
            if (activeIndex >= 0 &&
                previousHeight != null &&
                _pageHeights[activeIndex] < previousHeight &&
                _pageHeights[activeIndex] < constraints.maxHeight) {
              // When a page becomes small enough to fit, reveal its top gutter too.
              final pageId = widget.activePageId;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted ||
                    !_scrollController.hasClients ||
                    widget.activePageId != pageId) {
                  return;
                }
                final index = widget.pages.indexWhere(
                  (page) => page.id == pageId,
                );
                if (index < 0 || index >= _pageOffsets.length) return;
                final gutter = math.min(
                  16.0,
                  (constraints.maxHeight - _pageHeights[index]) / 2,
                );
                final position = _scrollController.position;
                final target = (_pageOffsets[index] - gutter).clamp(
                  position.minScrollExtent,
                  position.maxScrollExtent,
                );
                if (_scrollController.offset > target) {
                  _scrollController.jumpTo(target);
                }
              });
            }
            return ColoredBox(
              key: const ValueKey('notebook_workspace_background'),
              color: notebookWorkspaceColor(context),
              child: NotificationListener<ScrollNotification>(
                onNotification: _handleScrollNotification,
                child: ListView.separated(
                  key: const ValueKey('notebook_continuous_page_list'),
                  controller: _scrollController,
                  padding: EdgeInsets.only(
                    top: topInset,
                    bottom:
                        _pageHeights.isEmpty
                            ? 0
                            : math.max(
                              overview ? 16 : 0,
                              constraints.maxHeight -
                                  topInset -
                                  _pageHeights.last,
                            ),
                  ),
                  physics: const ClampingScrollPhysics(),
                  itemCount: widget.pages.length,
                  separatorBuilder:
                      (context, index) => SizedBox(
                        key: ValueKey('notebook_page_gap_$index'),
                        height: widget.pageGap,
                        child:
                            overview
                                ? null
                                : Center(
                                  child: Divider(
                                    height: 1,
                                    thickness: 1,
                                    color: AppColors.borderOf(context),
                                  ),
                                ),
                      ),
                  itemBuilder: (context, index) {
                    final page = widget.pages[index];
                    return SizedBox(
                      key: ValueKey('notebook_continuous_page_${page.id}'),
                      height: _pageHeights[index],
                      child: ClipRect(
                        child: OverflowBox(
                          alignment: Alignment.topLeft,
                          minWidth: constraints.maxWidth,
                          maxWidth: constraints.maxWidth,
                          minHeight: baseHeights[index],
                          maxHeight: baseHeights[index],
                          child: SizedBox(
                            width: constraints.maxWidth,
                            height: baseHeights[index],
                            child: widget.pageBuilder(
                              context,
                              page,
                              page.id == widget.activePageId,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            );
          },
        ),
  );
}
