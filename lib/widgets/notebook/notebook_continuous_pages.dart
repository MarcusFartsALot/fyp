import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/notebook_page_model.dart';
import '../../theme/app_theme.dart';

typedef NotebookPageBuilder = Widget Function(
  BuildContext context,
  NotebookPage page,
  bool isActive,
);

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
  });

  final List<NotebookPage> pages;
  final String activePageId;
  final NotebookPageBuilder pageBuilder;
  final NotebookPageNavigationController? navigationController;
  final ValueChanged<String>? onVisiblePageChanged;
  final double pageGap;

  @override
  State<NotebookContinuousPages> createState() =>
      _NotebookContinuousPagesState();
}

class _NotebookContinuousPagesState extends State<NotebookContinuousPages> {
  final ScrollController _scrollController = ScrollController();
  double _pageExtent = 0;

  double get _itemExtent => _pageExtent + widget.pageGap;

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
    final index = widget.pages.indexWhere((page) => page.id == pageId);
    if (index < 0) return;
    await _waitUntilLaidOut();
    if (!mounted || !_scrollController.hasClients) return;
    await _scrollController.animateTo(
      _offsetForIndex(index),
      duration: duration,
      curve: curve,
    );
  }

  void _jumpToPage(String pageId) {
    final index = widget.pages.indexWhere((page) => page.id == pageId);
    if (index < 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients || _pageExtent <= 0) {
        return;
      }
      _scrollController.jumpTo(_offsetForIndex(index));
    });
  }

  Future<void> _waitUntilLaidOut() async {
    if (_pageExtent > 0 && _scrollController.hasClients) return;
    final completer = Completer<void>();
    WidgetsBinding.instance.addPostFrameCallback((_) => completer.complete());
    await completer.future;
  }

  double _offsetForIndex(int index) {
    final desired = index * _itemExtent;
    if (!_scrollController.hasClients) return desired;
    return desired.clamp(
      _scrollController.position.minScrollExtent,
      _scrollController.position.maxScrollExtent,
    );
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification is! ScrollEndNotification ||
        widget.pages.isEmpty ||
        _itemExtent <= 0) {
      return false;
    }
    final index = (notification.metrics.pixels / _itemExtent)
        .round()
        .clamp(0, widget.pages.length - 1);
    final pageId = widget.pages[index].id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onVisiblePageChanged?.call(pageId);
    });
    return false;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          _pageExtent = constraints.maxHeight;
          return ColoredBox(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: NotificationListener<ScrollNotification>(
              onNotification: _handleScrollNotification,
              child: ListView.separated(
                key: const ValueKey('notebook_continuous_page_list'),
                controller: _scrollController,
                padding: EdgeInsets.zero,
                physics: const ClampingScrollPhysics(),
                itemCount: widget.pages.length,
                separatorBuilder: (context, index) => SizedBox(
                  key: ValueKey('notebook_page_gap_$index'),
                  height: widget.pageGap,
                  child: Center(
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
                    height: _pageExtent,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        border: Border.symmetric(
                          horizontal: BorderSide(
                            color: AppColors.borderOf(context),
                          ),
                        ),
                      ),
                      child: widget.pageBuilder(
                        context,
                        page,
                        page.id == widget.activePageId,
                      ),
                    ),
                  );
                },
              ),
            ),
          );
        },
      );
}
