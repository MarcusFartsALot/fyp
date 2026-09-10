import 'package:flutter/material.dart';
import '../../../data/page_model.dart';
import '../notebooks/notebooks_editor_screen.dart';

/// QuickNote uses the full notebook editor. Its repository initializes the
/// first sheet as narrow ruled without showing the notebook creation dialog.
class QuickNoteEditorScreen extends StatelessWidget {
  const QuickNoteEditorScreen({super.key, required this.page});
  final NotePage page;
  @override
  Widget build(BuildContext context) => NotebooksEditorScreen(page: page);
}
