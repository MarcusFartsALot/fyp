import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

class NotebookSheetHandle extends StatelessWidget {
  const NotebookSheetHandle({super.key});

  @override
  Widget build(BuildContext context) => const Listener(
    behavior: HitTestBehavior.opaque,
    child: Padding(
      padding: EdgeInsets.only(top: 8),
      child: Center(
        child: SizedBox(
          width: 56,
          height: 4,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: Colors.grey,
              shape: StadiumBorder(),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Shared modal surface and motion for the library, editors and settings.
Future<T?> showJMBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool showDragHandle = false,
  bool enableDrag = true,
  bool isDismissible = true,
  bool useRootNavigator = false,
  bool useNotebookColors = false,
  Color? backgroundColor,
}) {
  final reduced = MediaQuery.disableAnimationsOf(context);
  return showModalBottomSheet<T>(
    context: context,
    useSafeArea: true,
    useRootNavigator: useRootNavigator,
    isScrollControlled: isScrollControlled,
    showDragHandle: showDragHandle && !useNotebookColors,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    backgroundColor: backgroundColor ?? AppColors.secondaryToolbarOf(context),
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
              duration: Duration(milliseconds: 320),
              reverseDuration: Duration(milliseconds: 250),
            ),
    builder: (context) {
      final theme = Theme.of(context);
      final child =
          useNotebookColors && theme.brightness == Brightness.dark
              ? Theme(
                data: _notebookSheetTheme(theme),
                child: Builder(builder: builder),
              )
              : builder(context);
      return showDragHandle && useNotebookColors
          ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const NotebookSheetHandle(),
              const SizedBox(height: 8),
              Flexible(child: child),
            ],
          )
          : child;
    },
  );
}

ThemeData _notebookSheetTheme(ThemeData theme) {
  const outer = AppColors.secondaryToolbarDark;
  const inner = AppColors.sheetOptionGroupDark;
  return theme.copyWith(
    canvasColor: inner,
    colorScheme: theme.colorScheme.copyWith(
      surface: outer,
      surfaceContainerLowest: outer,
      surfaceContainerLow: inner,
      surfaceContainer: inner,
      surfaceContainerHigh: inner,
      surfaceContainerHighest: inner,
      surfaceTint: Colors.transparent,
    ),
    chipTheme: theme.chipTheme.copyWith(backgroundColor: inner),
    inputDecorationTheme: theme.inputDecorationTheme.copyWith(fillColor: inner),
    popupMenuTheme: theme.popupMenuTheme.copyWith(color: inner),
    cardTheme: theme.cardTheme.copyWith(color: inner),
  );
}
