import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import '../../data/notebook_model.dart';
import '../../data/notebook_page_model.dart';
import '../../data/notebook_page_settings.dart';
import '../../data/notebook_element.dart';
import 'notebook_background.dart';
import 'notebook_canvas.dart';
import 'notebook_tool_sheets.dart';

enum NotebookDocumentAction {
  share,
  exportPage,
  exportAll,
  print,
  mirrorScreen,
  mirrorPage,
  mirrorFull,
  search,
  addPage,
  favorite,
  copyPage,
  rotate,
  outline,
  template,
  goToPage,
  deleteItems,
  clear,
  trash,
  showTrash,
  importPdf,
  reorder,
  settings,
  paste,
  view,
}

class NotebookDocumentRow extends StatelessWidget {
  const NotebookDocumentRow(
    this.title,
    this.icon, {
    super.key,
    this.subtitle,
    this.trailing,
    this.danger = false,
    this.onTap,
  });
  final String title;
  final IconData icon;
  final String? subtitle;
  final Widget? trailing;
  final bool danger;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => ListTile(
    enabled: onTap != null,
    onTap: onTap,
    leading: Icon(icon, color: danger ? Colors.redAccent : null),
    title: Text(
      title,
      style: TextStyle(color: danger ? Colors.redAccent : null),
    ),
    subtitle: subtitle == null ? null : Text(subtitle!),
    trailing: trailing,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
  );
}

Widget notebookDocumentGroup(List<Widget> rows) => Builder(
  builder:
      (context) => Container(
        margin: const EdgeInsets.only(bottom: 18),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: AppColors.sheetGroupOf(context),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) const Divider(height: 1, indent: 54, endIndent: 16),
              rows[i],
            ],
          ],
        ),
      ),
);
Widget notebookDocumentHeading(String title) => Padding(
  padding: const EdgeInsets.fromLTRB(14, 12, 0, 12),
  child: Text(
    title,
    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
  ),
);

class NotebookShareSheet extends StatelessWidget {
  const NotebookShareSheet({super.key, required this.onAction});
  final ValueChanged<NotebookDocumentAction> onAction;
  @override
  Widget build(BuildContext context) {
    Widget row(
      String title,
      IconData icon,
      NotebookDocumentAction action, {
      String? subtitle,
    }) => NotebookDocumentRow(
      title,
      icon,
      subtitle: subtitle,
      onTap: () {
        Navigator.pop(context);
        onAction(action);
      },
    );
    return NotebookSettingsSheet(
      title: 'Share and Export',
      children: [
        notebookDocumentHeading('Sharing'),
        notebookDocumentGroup([
          row(
            'Share…',
            Icons.people_outline,
            NotebookDocumentAction.share,
            subtitle: 'Send an annotated PDF',
          ),
        ]),
        notebookDocumentHeading('Export'),
        notebookDocumentGroup([
          row(
            'Export This Page',
            Icons.upload_file,
            NotebookDocumentAction.exportPage,
            subtitle: 'Save this page as a PDF',
          ),
          row(
            'Export All',
            Icons.copy_all_outlined,
            NotebookDocumentAction.exportAll,
            subtitle: 'Save all pages as a PDF',
          ),
          row('Print', Icons.print_outlined, NotebookDocumentAction.print),
        ]),
        notebookDocumentHeading('Presentation Mode'),
        const Padding(
          padding: EdgeInsets.fromLTRB(14, 0, 14, 12),
          child: Text(
            'Use your device’s screen mirroring to connect a display',
          ),
        ),
        notebookDocumentGroup([
          row(
            'Mirror Entire Screen',
            Icons.screen_share_outlined,
            NotebookDocumentAction.mirrorScreen,
            subtitle: 'Show the editor and its controls',
          ),
          row(
            'Mirror Presenter Page',
            Icons.cast,
            NotebookDocumentAction.mirrorPage,
            subtitle: 'Present the page with pinch and zoom',
          ),
          row(
            'Mirror Full Page',
            Icons.fit_screen,
            NotebookDocumentAction.mirrorFull,
            subtitle: 'Fit the whole page on screen',
          ),
        ]),
      ],
    );
  }
}

class NotebookMoreSheet extends StatelessWidget {
  const NotebookMoreSheet({
    super.key,
    required this.notebook,
    required this.page,
    required this.pageCount,
    required this.onAction,
    this.canPaste = false,
    this.trashCount = 0,
    this.onOriginalQuickNote,
  });
  final Notebook notebook;
  final NotebookPage page;
  final int pageCount, trashCount;
  final VoidCallback? onOriginalQuickNote;
  final bool canPaste;
  final ValueChanged<NotebookDocumentAction> onAction;
  @override
  Widget build(BuildContext context) {
    final settings = NotebookPageSettings.of(page.elements);
    void action(NotebookDocumentAction value) {
      Navigator.pop(context);
      onAction(value);
    }

    Widget row(
      String title,
      IconData icon,
      NotebookDocumentAction value, {
      String? subtitle,
      bool danger = false,
      bool enabled = true,
      Widget? trailing,
    }) => NotebookDocumentRow(
      title,
      icon,
      subtitle: subtitle,
      danger: danger,
      trailing: trailing,
      onTap: enabled ? () => action(value) : null,
    );
    return NotebookSettingsSheet(
      title: 'More',
      children: [
        notebookDocumentGroup([
          Row(
            children: [
              Expanded(
                child: TextButton.icon(
                  onPressed: () => action(NotebookDocumentAction.search),
                  icon: const Icon(Icons.search),
                  label: const Text('Search'),
                ),
              ),
              Expanded(
                child: TextButton.icon(
                  onPressed: () => action(NotebookDocumentAction.addPage),
                  icon: const Icon(Icons.note_add_outlined),
                  label: const Text('Add Page'),
                ),
              ),
            ],
          ),
        ]),
        notebookDocumentGroup([
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Page ${page.pageNumber}',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                SizedBox(
                  width: 48,
                  height: 64,
                  child: NotebookPageThumbnail(notebook: notebook, page: page),
                ),
              ],
            ),
          ),
          row(
            settings.favorite ? 'Remove from Favorites' : 'Add to Favorites',
            settings.favorite ? Icons.bookmark : Icons.bookmark_border,
            NotebookDocumentAction.favorite,
          ),
          row('Copy Page', Icons.content_copy, NotebookDocumentAction.copyPage),
          row(
            'Rotate Page',
            Icons.rotate_90_degrees_cw,
            NotebookDocumentAction.rotate,
            trailing: const Icon(Icons.chevron_right),
          ),
          row(
            settings.outline.isEmpty
                ? 'Add Page to Outline'
                : 'Edit Outline Entry',
            Icons.format_list_bulleted,
            NotebookDocumentAction.outline,
          ),
          row(
            'Change Template',
            Icons.palette_outlined,
            NotebookDocumentAction.template,
            enabled: page.backgroundType == NotebookBackgroundType.paper,
            subtitle:
                page.backgroundType == NotebookBackgroundType.pdf
                    ? 'This page uses the imported PDF background'
                    : null,
          ),
          row(
            'Go to Page',
            Icons.login,
            NotebookDocumentAction.goToPage,
            trailing: Text('(1 – $pageCount)'),
          ),
        ]),
        notebookDocumentHeading('Clear or Trash Page'),
        notebookDocumentGroup([
          row(
            'Delete Specific Items',
            Icons.filter_alt_outlined,
            NotebookDocumentAction.deleteItems,
          ),
          row(
            'Clear Page',
            Icons.clear_all,
            NotebookDocumentAction.clear,
            danger: true,
          ),
          row(
            'Move Page to Trash',
            Icons.delete_outline,
            NotebookDocumentAction.trash,
            danger: true,
            enabled: pageCount > 1,
            subtitle:
                pageCount <= 1
                    ? 'Keep at least one page in the notebook'
                    : null,
          ),
        ]),
        notebookDocumentHeading('Document'),
        if (onOriginalQuickNote != null)
          notebookDocumentGroup([
            NotebookDocumentRow(
              'Original QuickNote',
              Icons.history,
              subtitle: 'Previous text and attachments',
              onTap: () {
                Navigator.pop(context);
                onOriginalQuickNote!();
              },
            ),
          ]),
        notebookDocumentGroup([
          row(
            'Page Trash',
            Icons.restore_from_trash_outlined,
            NotebookDocumentAction.showTrash,
            trailing: Text('$trashCount'),
          ),
          row(
            'Import PDF',
            Icons.picture_as_pdf_outlined,
            NotebookDocumentAction.importPdf,
          ),
          row('Reorder pages', Icons.reorder, NotebookDocumentAction.reorder),
          row(
            'Notebook settings',
            Icons.settings_outlined,
            NotebookDocumentAction.settings,
          ),
          row('View controls', Icons.zoom_in, NotebookDocumentAction.view),
          if (canPaste)
            row('Paste', Icons.content_paste, NotebookDocumentAction.paste),
        ]),
      ],
    );
  }
}

class NotebookPageThumbnail extends StatelessWidget {
  const NotebookPageThumbnail({
    super.key,
    required this.notebook,
    required this.page,
  });
  final Notebook notebook;
  final NotebookPage page;
  @override
  Widget build(BuildContext context) => Center(
    child: AspectRatio(
      aspectRatio: notebookDisplayRatio(notebook, page),
      child: IgnorePointer(
        child: RotatedBox(
          quarterTurns: NotebookPageSettings.of(page.elements).quarterTurns,
          child: NotebookCanvas(
            elements: page.elements,
            tool: NotebookTool.select,
            color: Colors.black,
            selectedElementId: null,
            readOnly: true,
            background: NotebookBackground(notebook: notebook, page: page),
            onStrokeCompleted: (_) {},
            onInkErased: (_) {},
            onCanvasTap: (_) {},
            onSelectElement: (_) {},
            onEditText: (_) {},
            onInteractionStart: () {},
            onInteractionEnd: () {},
            onMoveElement: (_, __) {},
            onResizeElement: (_, __) {},
          ),
        ),
      ),
    ),
  );
}
