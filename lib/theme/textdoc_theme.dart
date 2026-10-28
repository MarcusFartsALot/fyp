import 'package:flutter/material.dart';

/// Shared by the editable document and its scaled, read-only library preview.
TextStyle textDocTitleStyle(BuildContext context) => TextStyle(
  fontSize: 38,
  fontWeight: FontWeight.bold,
  color: Theme.of(context).colorScheme.onSurface,
);
