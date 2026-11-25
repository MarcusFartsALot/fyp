import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import 'jm_bottom_sheet.dart';

class NotebookDraggableSheet extends StatelessWidget {
  const NotebookDraggableSheet({
    super.key,
    required this.body,
    this.header,
    this.panelKey,
    this.handleKey,
    this.initiallyExpanded = false,
    this.allowDismiss = true,
  });

  final Widget body;
  final Widget? header;
  final Key? panelKey, handleKey;
  final bool initiallyExpanded, allowDismiss;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: LayoutBuilder(
      builder:
          (context, available) => DraggableScrollableSheet(
            expand: false,
            initialChildSize: initiallyExpanded ? .92 : .5,
            minChildSize: allowDismiss ? 0 : .5,
            snapSizes: const [.5],
            maxChildSize: .92,
            snap: true,
            snapAnimationDuration:
                MediaQuery.disableAnimationsOf(context)
                    ? const Duration(milliseconds: 1)
                    : const Duration(milliseconds: 220),
            shouldCloseOnMinExtent: allowDismiss,
            builder: (context, scrollController) {
              final content = _content(context, scrollController);
              return LayoutBuilder(
                builder: (context, sheet) {
                  final progress = ((sheet.maxHeight / available.maxHeight -
                              .5) /
                          (.92 - .5))
                      .clamp(0.0, 1.0);
                  final inset = 8.0 * (1.0 - progress);
                  // Below half height, slide the panel offscreen at its compact size.
                  final panelHeight = sheet.maxHeight.clamp(
                    available.maxHeight * .5,
                    available.maxHeight,
                  );
                  return ClipRect(
                    child: OverflowBox(
                      alignment: Alignment.topCenter,
                      minHeight: panelHeight,
                      maxHeight: panelHeight,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(inset, 0, inset, inset),
                        child: Material(
                          color: AppColors.secondaryToolbarOf(context),
                          clipBehavior: Clip.antiAlias,
                          borderRadius: BorderRadius.vertical(
                            top: const Radius.circular(32),
                            bottom: Radius.circular(32 * (1.0 - progress)),
                          ),
                          key: panelKey,
                          child: content,
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
    ),
  );

  Widget _content(BuildContext context, ScrollController scrollController) =>
      Column(
        children: [
          ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(
              dragDevices: {
                ...ScrollConfiguration.of(context).dragDevices,
                PointerDeviceKind.mouse,
              },
            ),
            child: SingleChildScrollView(
              controller: scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.only(bottom: header == null ? 14 : 0),
                    child: NotebookSheetHandle(key: handleKey),
                  ),
                  if (header != null) header!,
                ],
              ),
            ),
          ),
          Expanded(child: body),
        ],
      );
}
