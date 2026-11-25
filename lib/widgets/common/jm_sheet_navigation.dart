import 'package:flutter/cupertino.dart' show CupertinoPageTransition;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;

import '../../theme/app_theme.dart';

const _travelTime = Duration(milliseconds: 330);
const _returnTime = Duration(milliseconds: 280);

/// A two-page view for sheets that own live state such as a recording session.
/// Keep both pages mounted during motion so Back can reverse an unfinished push.
class JmSheetDetailTransition extends StatefulWidget {
  const JmSheetDetailTransition({super.key, required this.list, this.detail});

  final Widget list;
  final Widget? detail;

  @override
  State<JmSheetDetailTransition> createState() =>
      _JmSheetDetailTransitionState();
}

class _JmSheetDetailTransitionState extends State<JmSheetDetailTransition>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    value: widget.detail == null ? 0 : 1,
  )..addStatusListener(_statusChanged);
  Widget? _leaving;

  void _statusChanged(AnimationStatus status) {
    if (!status.isAnimating) setState(() => _leaving = null);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    _controller.duration = reduced ? Duration.zero : _travelTime;
    _controller.reverseDuration = reduced ? Duration.zero : _returnTime;
  }

  @override
  void didUpdateWidget(JmSheetDetailTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.detail == null && widget.detail != null) {
      _leaving = null;
      _controller.forward();
    } else if (oldWidget.detail != null && widget.detail == null) {
      _leaving = oldWidget.detail;
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final detail = widget.detail ?? _leaving;
    return ClipRect(
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Visibility(
            visible: !_controller.isCompleted,
            maintainState: true,
            child: ExcludeFocus(
              excluding: widget.detail != null,
              child: IgnorePointer(
                ignoring: widget.detail != null,
                child: ExcludeSemantics(
                  excluding: widget.detail != null,
                  child: CupertinoPageTransition(
                    primaryRouteAnimation: kAlwaysCompleteAnimation,
                    secondaryRouteAnimation: _controller,
                    linearTransition: false,
                    child: widget.list,
                  ),
                ),
              ),
            ),
          ),
          if (detail != null)
            IgnorePointer(
              ignoring: widget.detail == null,
              child: CupertinoPageTransition(
                primaryRouteAnimation: _controller,
                secondaryRouteAnimation: kAlwaysDismissedAnimation,
                linearTransition: false,
                child: ColoredBox(
                  color: AppColors.secondaryToolbarOf(context),
                  child: detail,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SheetPageRoute<T> extends PageRouteBuilder<T> {
  _SheetPageRoute(WidgetBuilder builder, bool reduced, {this.onRootPop})
    : super(
        transitionDuration: reduced ? Duration.zero : _travelTime,
        reverseTransitionDuration: reduced ? Duration.zero : _returnTime,
        pageBuilder: (context, _, __) {
          final bounds =
              context.dependOnInheritedWidgetOfExactType<_SheetHeight>()!;
          // The overlay gives outgoing routes the incoming page's height.
          // Let each page keep its own layout while the sheet clips and resizes.
          return OverflowBox(
            alignment: Alignment.bottomCenter,
            minHeight: 0,
            maxHeight: bounds.maxHeight,
            fit: OverflowBoxFit.deferToChild,
            child: SizedBox(
              width: double.infinity,
              child: Builder(builder: builder),
            ),
          );
        },
        transitionsBuilder:
            (context, animation, secondary, child) => CupertinoPageTransition(
              primaryRouteAnimation: animation,
              secondaryRouteAnimation: secondary,
              linearTransition: false,
              child: child,
            ),
      );

  final ValueChanged<T?>? onRootPop;

  @override
  bool didPop(T? result) {
    final close = onRootPop;
    if (close == null || willHandlePopInternally) return super.didPop(result);
    // Popping the initial page dismisses the containing modal. Keep this
    // page in its navigator for the duration of the modal's exit animation.
    close(result);
    return false;
  }
}

Future<T?> pushJmSheetPage<T>(BuildContext context, WidgetBuilder builder) =>
    Navigator.of(context).push<T>(
      _SheetPageRoute(builder, MediaQuery.disableAnimationsOf(context)),
    );

class JmSheetNavigator extends StatefulWidget {
  const JmSheetNavigator({super.key, required this.initialBuilder});
  final WidgetBuilder initialBuilder;

  @override
  State<JmSheetNavigator> createState() => _JmSheetNavigatorState();
}

class _JmSheetNavigatorState extends State<JmSheetNavigator> {
  final _navigator = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(
      builder:
          (context, bounds) => _SheetHeight(
            maxHeight: bounds.maxHeight,
            // Unbounded vertical space lets the Navigator's active route size
            // its overlay. Each page still observes the modal's height limit.
            child: ClipRect(
              child: AnimatedSize(
                duration: reduced ? Duration.zero : _returnTime,
                curve: Curves.easeOutCubic,
                alignment: Alignment.bottomCenter,
                clipBehavior: Clip.none,
                child: OverflowBox(
                  fit: OverflowBoxFit.deferToChild,
                  minHeight: 0,
                  maxHeight: double.infinity,
                  child: NavigatorPopHandler<Object?>(
                    onPopWithResult:
                        (result) => _navigator.currentState!.maybePop(result),
                    child: Navigator(
                      // The animated sheet clips both pages to its current
                      // height, including the part of a taller outgoing page.
                      clipBehavior: Clip.none,
                      key: _navigator,
                      onGenerateRoute:
                          (_) => _SheetPageRoute<Object?>(
                            (context) => widget.initialBuilder(context),
                            reduced,
                            onRootPop: (result) {
                              if (ModalRoute.isCurrentOf(context) == true) {
                                Navigator.of(context).pop(result);
                              }
                            },
                          ),
                    ),
                  ),
                ),
              ),
            ),
          ),
    );
  }
}

class _SheetHeight extends InheritedWidget {
  const _SheetHeight({required this.maxHeight, required super.child});
  final double maxHeight;

  @override
  bool updateShouldNotify(_SheetHeight oldWidget) =>
      oldWidget.maxHeight != maxHeight;
}
