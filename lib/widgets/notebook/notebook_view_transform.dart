import 'dart:math' as math;

import 'package:flutter/material.dart';

const notebookReferenceWidth = 400.0;

/// Zooms around the point under the fingers and keeps paper in the viewport.
void transformNotebookView(
  TransformationController controller,
  Size size, {
  required double scale,
  required Offset sceneAnchor,
  required Offset focalPoint,
}) {
  final zoom = scale.clamp(1.0, 5.0);
  final offset = focalPoint - sceneAnchor * zoom;
  controller.value =
      Matrix4.identity()
        ..setEntry(0, 0, zoom)
        ..setEntry(1, 1, zoom)
        ..setEntry(
          0,
          3,
          offset.dx.clamp(math.min(0.0, size.width * (1 - zoom)), 0.0),
        )
        ..setEntry(
          1,
          3,
          offset.dy.clamp(math.min(0.0, size.height * (1 - zoom)), 0.0),
        );
}
