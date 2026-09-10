import 'dart:math' as math;
import 'package:flutter/material.dart';

const notebookReferenceWidth = 400.0;
const notebookMinimumZoom = .25;
const notebookMaximumZoom = 5.0;

Color notebookWorkspaceColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF17191D)
        : const Color(0xFFE5E8EE);

/// Above fit-width, zoom around the fingers and constrain panning to paper.
/// Below fit-width, center the complete paper. Continuous pages reclaim its
/// unused height so zooming out reveals the page edges and neighboring pages.
void transformNotebookView(
  TransformationController controller,
  Size size, {
  required double scale,
  required Offset sceneAnchor,
  required Offset focalPoint,
  bool compactPage = false,
}) {
  if (!scale.isFinite || size.isEmpty) return;
  final zoom = scale.clamp(notebookMinimumZoom, notebookMaximumZoom);
  final offset = focalPoint - sceneAnchor * zoom;
  final x =
      zoom < 1
          ? size.width * (1 - zoom) / 2
          : offset.dx.clamp(math.min(0.0, size.width * (1 - zoom)), 0.0);
  final y =
      zoom < 1
          ? (compactPage ? 0.0 : size.height * (1 - zoom) / 2)
          : offset.dy.clamp(math.min(0.0, size.height * (1 - zoom)), 0.0);
  controller.value =
      Matrix4.identity()
        ..setEntry(0, 0, zoom)
        ..setEntry(1, 1, zoom)
        ..setEntry(2, 2, zoom)
        ..setEntry(0, 3, x.toDouble())
        ..setEntry(1, 3, y.toDouble());
}
