import 'dart:math' as math;
import 'notebook_element.dart';
import 'notebook_model.dart';
import 'notebook_page_model.dart';

/// Stored in the existing version-tolerant elements payload so page properties
/// sync with annotations without requiring a new server schema.
class NotebookPageSettings {
  const NotebookPageSettings({
    this.favorite = false,
    this.outline = '',
    this.quarterTurns = 0,
    this.trashed = false,
  });
  static const type = 'page_settings';
  final bool favorite, trashed;
  final String outline;
  final int quarterTurns;
  factory NotebookPageSettings.of(List<NotebookElement> elements) {
    final raw = elements.where((e) => e.type == type).firstOrNull?.toJson();
    return NotebookPageSettings(
      favorite: raw?['favorite'] == true,
      outline: raw?['outline'] as String? ?? '',
      quarterTurns: ((raw?['quarterTurns'] as num?)?.toInt() ?? 0) % 4,
      trashed: raw?['trashed'] == true,
    );
  }
  NotebookPageSettings copyWith({
    bool? favorite,
    String? outline,
    int? quarterTurns,
    bool? trashed,
  }) => NotebookPageSettings(
    favorite: favorite ?? this.favorite,
    outline: outline ?? this.outline,
    quarterTurns: (quarterTurns ?? this.quarterTurns) % 4,
    trashed: trashed ?? this.trashed,
  );
  List<NotebookElement> apply(List<NotebookElement> elements, String pageId) =>
      [
        ...elements.where((e) => e.type != type),
        UnknownNotebookElement.fromJson({
          'id': 'page-settings-$pageId',
          'type': type,
          'zIndex': -1,
          'favorite': favorite,
          'outline': outline,
          'quarterTurns': quarterTurns,
          'trashed': trashed,
        }),
      ];
}

double notebookSceneRatio(Notebook notebook, NotebookPage page) {
  if (page.backgroundType == NotebookBackgroundType.pdf &&
      page.canvasWidth > 0 &&
      page.canvasHeight > 0) {
    return page.canvasWidth / page.canvasHeight;
  }
  final ratio = notebook.size == 'Letter' ? 8.5 / 11 : 1 / math.sqrt2;
  return notebook.orientation == NotebookOrientation.landscape
      ? 1 / ratio
      : ratio;
}

double notebookDisplayRatio(Notebook notebook, NotebookPage page) {
  final ratio = notebookSceneRatio(notebook, page);
  return NotebookPageSettings.of(page.elements).quarterTurns.isOdd
      ? 1 / ratio
      : ratio;
}
