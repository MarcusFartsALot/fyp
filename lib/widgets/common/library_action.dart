import 'package:flutter/material.dart';

/// Repository writes are asynchronous; surface local failures instead of
/// letting a button appear to do nothing. Cloud sync remains independent.
Future<void> runLibraryAction(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
  } catch (error, stack) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'library actions',
      ),
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Could not save this change on your device. Please retry. '
          'If it persists, share the debug console error.',
        ),
      ),
    );
  }
}
