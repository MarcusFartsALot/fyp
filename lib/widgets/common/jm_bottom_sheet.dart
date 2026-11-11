import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

/// Shared modal surface and motion for the library, editors and settings.
Future<T?> showJMBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool showDragHandle = false,
  bool enableDrag = true,
  bool isDismissible = true,
  bool useRootNavigator = false,
  Color? backgroundColor,
}) {
  final reduced = MediaQuery.disableAnimationsOf(context);
  return showModalBottomSheet<T>(
    context: context,
    useSafeArea: true,
    useRootNavigator: useRootNavigator,
    isScrollControlled: isScrollControlled,
    showDragHandle: showDragHandle,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    backgroundColor: backgroundColor ?? AppColors.surfaceOf(context),
    barrierColor: Colors.black54,
    constraints: const BoxConstraints(maxWidth: 640),
    clipBehavior: Clip.antiAlias,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadii.sheet)),
    ),
    sheetAnimationStyle:
        reduced
            ? AnimationStyle.noAnimation
            : const AnimationStyle(
              duration: Duration(milliseconds: 260),
              reverseDuration: Duration(milliseconds: 200),
            ),
    builder: (context) {
      final child = builder(context);
      final animation = ModalRoute.of(context)?.animation;
      if (reduced || animation == null) return child;
      return FadeTransition(
        opacity: animation.drive(Tween(begin: .75, end: 1.0)),
        child: child,
      );
    },
  );
}
