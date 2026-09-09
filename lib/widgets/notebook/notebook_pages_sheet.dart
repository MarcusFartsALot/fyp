import 'package:flutter/material.dart';

import '../../data/notebook_model.dart';
import '../../data/notebook_element.dart';
import '../../data/notebook_page_model.dart';
import '../../data/notebook_page_settings.dart';
import '../../theme/app_theme.dart';
import '../common/jm_surface_card.dart';
import 'notebook_background.dart';
import 'notebook_canvas.dart';

enum NotebookPagesMenuAction { reorder, editPage, changeTemplate, deletePage }

/// Page management panel for the notebook editor.
///
/// The panel intentionally exposes only Pages and Audio destinations. The
/// unused outline/middle destination from the visual reference is omitted.
class NotebookPagesSheet extends StatefulWidget {
  const NotebookPagesSheet({
    super.key,
    required this.notebook,
    required this.pages,
    required this.currentPageId,
    required this.onPageSelected,
    required this.onAddPage,
    required this.onReorderPages,
    required this.onDeletePage,
    required this.onChangeTemplate,
    required this.onEditPage,
    this.onAudioPressed,
  });

  final Notebook notebook;
  final List<NotebookPage> pages;
  final String currentPageId;
  final Future<void> Function(String pageId) onPageSelected;
  final VoidCallback onAddPage;
  final VoidCallback onReorderPages;
  final ValueChanged<String> onDeletePage;
  final ValueChanged<String> onChangeTemplate;
  final ValueChanged<String> onEditPage;
  final VoidCallback? onAudioPressed;

  @override
  State<NotebookPagesSheet> createState() => _NotebookPagesSheetState();
}

class _NotebookPagesSheetState extends State<NotebookPagesSheet> {
  late String _selectedPageId = widget.currentPageId;
  bool _isSwitchingPage = false;

  NotebookPage get _selectedPage => widget.pages.firstWhere(
    (page) => page.id == _selectedPageId,
    orElse: () => widget.pages.first,
  );

  Future<void> _selectPage(String pageId) async {
    if (_isSwitchingPage || pageId == _selectedPageId) return;
    setState(() => _isSwitchingPage = true);
    try {
      await widget.onPageSelected(pageId);
      if (mounted) setState(() => _selectedPageId = pageId);
    } finally {
      if (mounted) setState(() => _isSwitchingPage = false);
    }
  }

  void _closeThen(VoidCallback action) {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) navigator.pop();
    action();
  }

  void _handleMenu(NotebookPagesMenuAction action) {
    _handlePageAction(action, _selectedPageId);
  }

  void _handlePageAction(NotebookPagesMenuAction action, String pageId) {
    switch (action) {
      case NotebookPagesMenuAction.reorder:
        _closeThen(widget.onReorderPages);
        return;
      case NotebookPagesMenuAction.changeTemplate:
        _closeThen(() => widget.onChangeTemplate(pageId));
        return;
      case NotebookPagesMenuAction.deletePage:
        if (widget.pages.length > 1) {
          _closeThen(() => widget.onDeletePage(pageId));
        }
        return;
      case NotebookPagesMenuAction.editPage:
        _closeThen(() => widget.onEditPage(pageId));
        return;
    }
  }

  Future<void> _showPageActions(NotebookPage page, int index) async {
    final action = await showModalBottomSheet<NotebookPagesMenuAction>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder:
          (menuContext) => SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    'Page ${index + 1}',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.edit_outlined),
                  title: const Text('Edit page'),
                  onTap:
                      () => Navigator.pop(
                        menuContext,
                        NotebookPagesMenuAction.editPage,
                      ),
                ),
                if (page.backgroundType == NotebookBackgroundType.paper)
                  ListTile(
                    leading: const Icon(Icons.texture),
                    title: const Text('Change paper template'),
                    onTap:
                        () => Navigator.pop(
                          menuContext,
                          NotebookPagesMenuAction.changeTemplate,
                        ),
                  ),
                ListTile(
                  leading: const Icon(Icons.delete_outline),
                  title: const Text('Delete page'),
                  enabled: widget.pages.length > 1,
                  textColor: Theme.of(context).colorScheme.error,
                  iconColor: Theme.of(context).colorScheme.error,
                  subtitle:
                      widget.pages.length <= 1
                          ? const Text(
                            'Keep at least one page in your notebook',
                          )
                          : null,
                  onTap:
                      () => Navigator.pop(
                        menuContext,
                        NotebookPagesMenuAction.deletePage,
                      ),
                ),
                ListTile(
                  leading: const Icon(Icons.close),
                  title: const Text('Cancel'),
                  onTap: () => Navigator.pop(menuContext),
                ),
              ],
            ),
          ),
    );
    if (action != null && mounted) _handlePageAction(action, page.id);
  }

  @override
  Widget build(BuildContext context) {
    final selectedPage = _selectedPage;
    return SafeArea(
      top: false,
      child: FractionallySizedBox(
        heightFactor: .72,
        alignment: Alignment.bottomCenter,
        child: JMSurfaceCard(
          key: const ValueKey('notebook_pages_sheet'),
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          padding: EdgeInsets.zero,
          radius: AppRadii.sheet,
          child: Column(
            children: [
              const SizedBox(height: 8),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.strongBorderOf(context),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 8, 4),
                child: Row(
                  children: [
                    PopupMenuButton<NotebookPagesMenuAction>(
                      key: const ValueKey('notebook_pages_more'),
                      tooltip: 'Page options',
                      onSelected: _handleMenu,
                      itemBuilder:
                          (_) => [
                            const PopupMenuItem(
                              value: NotebookPagesMenuAction.editPage,
                              child: Text('Edit page'),
                            ),
                            const PopupMenuItem(
                              value: NotebookPagesMenuAction.reorder,
                              child: Text('Reorder pages'),
                            ),
                            if (selectedPage.backgroundType ==
                                NotebookBackgroundType.paper)
                              const PopupMenuItem(
                                value: NotebookPagesMenuAction.changeTemplate,
                                child: Text('Change paper template'),
                              ),
                            PopupMenuItem(
                              value: NotebookPagesMenuAction.deletePage,
                              enabled: widget.pages.length > 1,
                              child: const Text('Delete current page'),
                            ),
                          ],
                      icon: const Icon(Icons.more_horiz_rounded),
                    ),
                    Expanded(
                      child: Text(
                        'Pages',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('notebook_pages_close'),
                      tooltip: 'Close pages',
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: _PagesModeSelector(
                  onAudioPressed:
                      widget.onAudioPressed == null
                          ? null
                          : () => _closeThen(widget.onAudioPressed!),
                ),
              ),
              Divider(height: 1, color: AppColors.borderOf(context)),
              Expanded(
                child: GridView.builder(
                  key: const ValueKey('notebook_page_grid'),
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 180,
                    mainAxisSpacing: 18,
                    crossAxisSpacing: 16,
                    childAspectRatio: .6,
                  ),
                  itemCount: widget.pages.length + 1,
                  itemBuilder: (context, index) {
                    if (index == widget.pages.length) {
                      return _AddPageTile(
                        onPressed: () => _closeThen(widget.onAddPage),
                      );
                    }
                    final page = widget.pages[index];
                    return _NotebookPageTile(
                      notebook: widget.notebook,
                      page: page,
                      pageIndex: index,
                      selected: page.id == _selectedPageId,
                      enabled: !_isSwitchingPage,
                      onPressed: () => _selectPage(page.id),
                      onOptions: () => _showPageActions(page, index),
                    );
                  },
                ),
              ),
              if (_isSwitchingPage) const LinearProgressIndicator(minHeight: 2),
            ],
          ),
        ),
      ),
    );
  }
}

class _PagesModeSelector extends StatelessWidget {
  const _PagesModeSelector({this.onAudioPressed});

  final VoidCallback? onAudioPressed;

  @override
  Widget build(BuildContext context) => Container(
    height: 44,
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: AppColors.subtleSurfaceOf(context),
      border: Border.all(color: AppColors.borderOf(context)),
      borderRadius: BorderRadius.circular(AppRadii.control),
    ),
    child: Row(
      children: [
        Expanded(
          child: Material(
            color: AppColors.surfaceOf(context),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.small),
              side: BorderSide(color: AppColors.borderOf(context)),
            ),
            child: const SizedBox.expand(
              child: Tooltip(
                message: 'Pages',
                child: Icon(Icons.description_outlined),
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: IconButton(
            key: const ValueKey('notebook_audio_tab'),
            tooltip: 'Recorded audio',
            onPressed: onAudioPressed,
            icon: const Icon(Icons.mic_none_rounded),
          ),
        ),
      ],
    ),
  );
}

class _NotebookPageTile extends StatelessWidget {
  const _NotebookPageTile({
    required this.notebook,
    required this.page,
    required this.pageIndex,
    required this.selected,
    required this.enabled,
    required this.onPressed,
    required this.onOptions,
  });

  final Notebook notebook;
  final NotebookPage page;
  final int pageIndex;
  final bool selected;
  final bool enabled;
  final VoidCallback onPressed;
  final VoidCallback onOptions;

  double get _aspectRatio => notebookDisplayRatio(notebook, page);

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    label: 'Page ${pageIndex + 1}',
    child: InkWell(
      key: ValueKey('notebook_page_${page.id}'),
      onTap: enabled ? onPressed : null,
      onLongPress: enabled ? onOptions : null,
      borderRadius: BorderRadius.circular(AppRadii.small),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: _aspectRatio,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppRadii.small),
                    border: Border.all(
                      color:
                          selected
                              ? Theme.of(context).colorScheme.primary
                              : AppColors.borderOf(context),
                      width: selected ? 2 : 1,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      IgnorePointer(
                        child: RotatedBox(
                          quarterTurns:
                              NotebookPageSettings.of(
                                page.elements,
                              ).quarterTurns,
                          child: NotebookCanvas(
                            key: ValueKey('notebook_page_preview_${page.id}'),
                            elements: page.elements,
                            tool: NotebookTool.select,
                            color: Colors.black,
                            selectedElementId: null,
                            readOnly: true,
                            background: NotebookBackground(
                              notebook: notebook,
                              page: page,
                            ),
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
                      Align(
                        alignment: Alignment.topRight,
                        child: Padding(
                          padding: const EdgeInsets.all(5),
                          child: Icon(
                            selected
                                ? Icons.check_circle
                                : Icons.circle_outlined,
                            size: 18,
                            color:
                                selected
                                    ? Theme.of(context).colorScheme.primary
                                    : AppColors.secondaryTextOf(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${pageIndex + 1}',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color:
                        selected ? Theme.of(context).colorScheme.primary : null,
                  ),
                ),
              ),
              IconButton(
                key: ValueKey('notebook_page_options_${page.id}'),
                tooltip: 'Page ${pageIndex + 1} options',
                visualDensity: VisualDensity.compact,
                onPressed: enabled ? onOptions : null,
                icon: const Icon(Icons.more_horiz, size: 20),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _AddPageTile extends StatelessWidget {
  const _AddPageTile({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Add page',
    child: InkWell(
      key: const ValueKey('notebook_add_page_tile'),
      onTap: onPressed,
      borderRadius: BorderRadius.circular(AppRadii.small),
      child: Column(
        children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.subtleSurfaceOf(context),
                borderRadius: BorderRadius.circular(AppRadii.small),
                border: Border.all(
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              alignment: Alignment.center,
              child: Icon(
                Icons.add_rounded,
                color: Theme.of(context).colorScheme.primary,
                size: 30,
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text('Add', style: Theme.of(context).textTheme.labelLarge),
        ],
      ),
    ),
  );
}
