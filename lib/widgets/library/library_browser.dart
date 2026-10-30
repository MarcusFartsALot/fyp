import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../data/library_item.dart';
import 'library_preview.dart';
import 'folder_artwork.dart';
import 'favourite_star.dart';

/// Shared Documents/Favourites presentation; actions stay in the screen/repositories.
class LibraryBrowser extends StatefulWidget {
  const LibraryBrowser({
    super.key,
    required this.userId,
    required this.items,
    required this.onOpen,
    required this.onRename,
    required this.onDelete,
    required this.onFavourite,
    required this.onCreate,
    required this.onRefresh,
    required this.onCloud,
    required this.onProfile,
    this.onSearch,
    this.favouritesOnly = false,
    this.loading = false,
    this.error,
    this.profileName = '',
    this.avatarUrl,
    this.notification,
    this.online = true,
    this.folderName,
    this.onBack,
    this.folderActions,
  });
  final String? folderName;
  final VoidCallback? onBack;
  final Widget? folderActions;
  final String userId;
  final List<LibraryItem> items;
  final bool favouritesOnly, loading, online;
  final String? error, avatarUrl, notification;
  final String profileName;
  final ValueChanged<LibraryItem> onOpen, onRename, onDelete;
  final Future<void> Function(LibraryItem, bool) onFavourite;
  final VoidCallback onCreate, onCloud, onProfile;
  final VoidCallback? onSearch;
  final Future<void> Function() onRefresh;

  @override
  State<LibraryBrowser> createState() => _LibraryBrowserState();
}

class _LibraryBrowserState extends State<LibraryBrowser> {
  LibraryFilter _filter = LibraryFilter.all;
  LibrarySort _sort = LibrarySort.modified;
  bool _descending = true, _grid = true, _searching = false, _selecting = false;
  bool _saving = false;
  int _preferenceRevision = 0;
  String _query = '';
  final _search = TextEditingController();
  final _selected = <String>{};
  final _notifications = <String>[];
  String get _preferenceKey => 'library_view_v1_${widget.userId}';

  @override
  void initState() {
    super.initState();
    if (widget.notification != null) _notifications.add(widget.notification!);
    _restorePreferences();
  }

  @override
  void didUpdateWidget(covariant LibraryBrowser oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.favouritesOnly != widget.favouritesOnly) {
      _selecting = false;
      _selected.clear();
    }
    _selected.removeWhere(
      (key) => !widget.items.any((item) => item.key == key),
    );
    if (widget.notification != null &&
        widget.notification != oldWidget.notification) {
      _notifications.add(widget.notification!);
    }
  }

  Future<void> _restorePreferences() async {
    final revision = _preferenceRevision;
    try {
      final prefs = await SharedPreferences.getInstance();
      final values = prefs.getStringList(_preferenceKey);
      if (!mounted ||
          revision != _preferenceRevision ||
          values == null ||
          values.length != 4) {
        return;
      }
      setState(() {
        _grid = values[0] == 'grid';
        _sort = LibrarySort.values.firstWhere(
          (v) => v.name == values[1],
          orElse: () => LibrarySort.modified,
        );
        _descending = values[2] == 'desc';
        _filter = LibraryFilter.values.firstWhere(
          (v) => v.name == values[3],
          orElse: () => LibraryFilter.all,
        );
        if (widget.folderName != null && _filter == LibraryFilter.folders) {
          _filter = LibraryFilter.all;
        }
      });
    } catch (_) {
      /* Use the default view when preferences are unavailable. */
    }
  }

  Future<void> _persistPreferences() async {
    _preferenceRevision++;
    final values = [
      _grid ? 'grid' : 'list',
      _sort.name,
      _descending ? 'desc' : 'asc',
      _filter.name,
    ];
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_preferenceKey, values);
    } catch (_) {
      /* A view preference must never prevent document access. */
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toggleSelection(LibraryItem item) => setState(() {
    _selecting = true;
    if (!_selected.add(item.key)) _selected.remove(item.key);
  });

  Future<void> _setFavourite(LibraryItem item, bool value) async {
    try {
      await widget.onFavourite(item, value);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save this favourite. Please try again.'),
          ),
        );
      }
    }
  }

  Future<void> _starSelected(bool value) async {
    setState(() => _saving = true);
    final items =
        widget.items.where((item) => _selected.contains(item.key)).toList();
    try {
      for (final item in items) {
        await widget.onFavourite(item, value);
      }
      if (mounted) {
        setState(() {
          _selected.clear();
          _selecting = false;
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Some favourites could not be saved. Please try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showNotifications() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder:
          (context) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Notifications',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 24),
                  if (_notifications.isEmpty) ...[
                    const Icon(Icons.notifications_none_rounded, size: 40),
                    const SizedBox(height: 12),
                    const Text('You’re all caught up'),
                    const SizedBox(height: 20),
                  ] else
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final message in _notifications.reversed)
                            ListTile(
                              leading: const Icon(Icons.cloud_outlined),
                              title: Text(message),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
    );
  }

  PopupMenuEntry<String> _menuRow(
    String value,
    String label, {
    IconData? icon,
    bool checked = false,
  }) => PopupMenuItem(
    value: value,
    child: Row(
      children: [
        SizedBox(
          width: 24,
          child: checked ? const Icon(Icons.check, size: 20) : null,
        ),
        if (icon != null) ...[Icon(icon, size: 21), const SizedBox(width: 12)],
        Flexible(child: Text(label)),
      ],
    ),
  );

  Widget _viewMenu() => PopupMenuButton<String>(
    tooltip: 'View and sort',
    icon: Icon(
      _grid ? Icons.grid_view_rounded : Icons.format_list_bulleted_rounded,
    ),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    onSelected: (value) {
      setState(() {
        if (value == 'select') {
          _selecting = true;
        } else if (value == 'grid' || value == 'list') {
          _grid = value == 'grid';
        } else {
          final sort = LibrarySort.values.byName(value);
          if (_sort == sort) {
            _descending = !_descending;
          } else {
            _sort = sort;
            _descending =
                sort == LibrarySort.created || sort == LibrarySort.modified;
          }
        }
      });
      _persistPreferences();
    },
    itemBuilder:
        (_) => [
          _menuRow('select', 'Select Items', icon: Icons.check_circle_outline),
          const PopupMenuDivider(),
          _menuRow('grid', 'Grid', icon: Icons.grid_view, checked: _grid),
          _menuRow(
            'list',
            'List',
            icon: Icons.format_list_bulleted,
            checked: !_grid,
          ),
          const PopupMenuDivider(),
          for (final entry
              in const {
                LibrarySort.created: 'Date Created',
                LibrarySort.modified: 'Last Modified',
                LibrarySort.name: 'Name',
                LibrarySort.type: 'Type',
              }.entries)
            _menuRow(
              entry.key.name,
              entry.value,
              checked: _sort == entry.key,
              icon:
                  _sort == entry.key
                      ? (_descending
                          ? Icons.arrow_downward
                          : Icons.arrow_upward)
                      : null,
            ),
        ],
  );

  Widget _itemMenu(LibraryItem item) => PopupMenuButton<String>(
    tooltip: 'Options for ${item.name}',
    padding: EdgeInsets.zero,
    icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 22),
    onSelected: (action) {
      switch (action) {
        case 'star':
          _setFavourite(item, !item.favourite);
        case 'rename':
          widget.onRename(item);
        case 'delete':
          widget.onDelete(item);
      }
    },
    itemBuilder:
        (_) => [
          PopupMenuItem(
            value: 'star',
            child: Text(
              item.favourite ? 'Remove from Favourites' : 'Add to Favourites',
            ),
          ),
          const PopupMenuItem(value: 'rename', child: Text('Rename')),
          const PopupMenuItem(value: 'delete', child: Text('Delete')),
        ],
  );

  Widget _star(LibraryItem item, {bool compact = false}) {
    final label =
        item.favourite
            ? 'Remove ${item.name} from Favourites'
            : 'Add ${item.name} to Favourites';
    final icon =
        compact
            ? FavouriteStar(active: item.favourite)
            : Icon(
              item.favourite ? Icons.star_rounded : Icons.star_border_rounded,
              color: item.favourite ? const Color(0xfff05a36) : null,
              size: 23,
            );
    if (compact) {
      // Thumbnail taps belong to the document except for the visible star.
      // Keep the normal larger button for the separate list-view action.
      return Tooltip(
        message: label,
        child: Semantics(
          button: true,
          toggled: item.favourite,
          child: InkResponse(
            onTap: () => _setFavourite(item, !item.favourite),
            radius: 14,
            containedInkWell: true,
            highlightShape: BoxShape.circle,
            child: icon,
          ),
        ),
      );
    }
    return IconButton(
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      padding: const EdgeInsets.all(5),
      alignment: Alignment.topRight,
      tooltip: label,
      onPressed: () => _setFavourite(item, !item.favourite),
      icon: icon,
    );
  }

  Widget _tile(LibraryItem item) {
    final created =
        (_sort == LibrarySort.modified ? item.updatedAt : item.createdAt)
            .toLocal();
    final now = DateTime.now();
    final date =
        DateUtils.isSameDay(created, now)
            ? 'Today'
            : DateFormat.yMd().format(created);
    final selected = _selected.contains(item.key);
    final title = Text(
      item.name,
      maxLines: _grid ? 2 : 3,
      overflow: TextOverflow.ellipsis,
      textAlign: _grid ? TextAlign.center : TextAlign.start,
      style: Theme.of(
        context,
      ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
    );
    final dateText = Semantics(
      label: '${_sort == LibrarySort.modified ? 'Modified' : 'Created'} $date',
      child: Text(
        date,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
    return Semantics(
      selected: _selecting ? selected : null,
      child: InkWell(
        key: ValueKey(item.key),
        borderRadius: BorderRadius.circular(16),
        onTap:
            _selecting
                ? () => _toggleSelection(item)
                : () => widget.onOpen(item),
        onLongPress: () => _toggleSelection(item),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: EdgeInsets.symmetric(
            horizontal: _grid ? 3 : 10,
            vertical: 12,
          ),
          decoration: BoxDecoration(
            color:
                selected
                    ? Theme.of(
                      context,
                    ).colorScheme.primary.withValues(alpha: .12)
                    : null,
            borderRadius: BorderRadius.circular(16),
          ),
          child:
              _grid
                  ? Column(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: AspectRatio(
                              key: ValueKey('library_artwork_${item.key}'),
                              aspectRatio: libraryArtworkAspectRatio(item),
                              child: LayoutBuilder(
                                builder:
                                    (context, artwork) => Stack(
                                      fit: StackFit.expand,
                                      alignment: Alignment.topRight,
                                      children: [
                                        LibraryPreview(item: item),
                                        if (_selecting)
                                          Align(
                                            alignment: Alignment.topRight,
                                            child: Icon(
                                              selected
                                                  ? Icons.check_circle
                                                  : Icons
                                                      .radio_button_unchecked,
                                              color:
                                                  Theme.of(
                                                    context,
                                                  ).colorScheme.primary,
                                            ),
                                          )
                                        else
                                          Positioned(
                                            // Folders have a raised tab above the
                                            // front cover; place the star on the cover.
                                            top:
                                                item.folder == null
                                                    ? 5
                                                    : artwork.maxHeight * .23 +
                                                        5,
                                            right: 5,
                                            child: _star(item, compact: true),
                                          ),
                                      ],
                                    ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: SizedBox(
                              height:
                                  MediaQuery.textScalerOf(context).scale(
                                    Theme.of(
                                          context,
                                        ).textTheme.titleSmall?.fontSize ??
                                        14,
                                  ) *
                                  (Theme.of(
                                        context,
                                      ).textTheme.titleSmall?.height ??
                                      1.3) *
                                  2,
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: title,
                              ),
                            ),
                          ),
                          if (!_selecting)
                            SizedBox(
                              width: 24,
                              height: 30,
                              child: _itemMenu(item),
                            ),
                        ],
                      ),
                      dateText,
                    ],
                  )
                  : Row(
                    children: [
                      LibraryRowPreview(item: item),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            title,
                            const SizedBox(height: 4),
                            dateText,
                          ],
                        ),
                      ),
                      if (_selecting)
                        Checkbox(
                          value: selected,
                          onChanged: (_) => _toggleSelection(item),
                        )
                      else ...[
                        _itemMenu(item),
                        _star(item),
                      ],
                    ],
                  ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final visible = visibleLibraryItems(
      userId: widget.userId,
      items: widget.items,
      filter:
          widget.folderName != null && _filter == LibraryFilter.folders
              ? LibraryFilter.all
              : _filter,
      sort: _sort,
      descending: _descending,
      favouritesOnly: widget.favouritesOnly,
      query: _query,
    );
    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (widget.onBack != null)
                      IconButton(
                        tooltip: 'Back',
                        onPressed: widget.onBack,
                        icon: const Icon(Icons.arrow_back_rounded),
                      ),
                    const Spacer(),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Container(
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerHighest.withValues(
                            alpha: .55,
                          ),
                          borderRadius: BorderRadius.circular(40),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Search',
                              icon: const Icon(Icons.search_rounded),
                              onPressed:
                                  widget.onSearch ??
                                  () => setState(() {
                                    _searching = !_searching;
                                    if (!_searching) {
                                      _query = '';
                                      _search.clear();
                                    }
                                  }),
                            ),
                            IconButton(
                              tooltip: 'Notifications',
                              icon: const Icon(
                                Icons.notifications_none_rounded,
                              ),
                              onPressed: _showNotifications,
                            ),
                            IconButton(
                              tooltip: 'Google profile',
                              onPressed: widget.onProfile,
                              icon: CircleAvatar(
                                radius: 17,
                                backgroundColor: colors.primary,
                                foregroundColor: colors.onPrimary,
                                child: ClipOval(
                                  child:
                                      widget.avatarUrl != null
                                          ? Image.network(
                                            widget.avatarUrl!,
                                            width: 34,
                                            height: 34,
                                            fit: BoxFit.cover,
                                            errorBuilder:
                                                (_, __, ___) => const Icon(
                                                  Icons.person,
                                                  size: 22,
                                                ),
                                          )
                                          : Text(
                                            widget.profileName.trim().isEmpty
                                                ? '?'
                                                : widget.profileName
                                                    .trim()
                                                    .characters
                                                    .first
                                                    .toUpperCase(),
                                          ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.folderName ??
                            (widget.favouritesOnly
                                ? 'Favourites'
                                : 'Documents'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.headlineLarge
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (widget.folderActions != null) widget.folderActions!,
                  ],
                ),
                if (_searching)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: TextField(
                      controller: _search,
                      autofocus: true,
                      decoration: const InputDecoration(
                        hintText: 'Search documents and folders',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (value) => setState(() => _query = value),
                    ),
                  ),
                const SizedBox(height: 18),
                if (_selecting)
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('${_selected.length} selected'),
                      IconButton(
                        tooltip: 'Favourite selected',
                        onPressed:
                            _saving || _selected.isEmpty
                                ? null
                                : () => _starSelected(true),
                        icon: const Icon(Icons.star_outline),
                      ),
                      IconButton(
                        tooltip: 'Unfavourite selected',
                        onPressed:
                            _saving || _selected.isEmpty
                                ? null
                                : () => _starSelected(false),
                        icon: const Icon(Icons.star_border_purple500),
                      ),
                      TextButton(
                        onPressed:
                            _saving
                                ? null
                                : () => setState(() {
                                  _selecting = false;
                                  _selected.clear();
                                }),
                        child: const Text('Done'),
                      ),
                    ],
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: PopupMenuButton<LibraryFilter>(
                          tooltip: 'Filter documents and folders',
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(24),
                          ),
                          onSelected: (value) {
                            setState(() => _filter = value);
                            _persistPreferences();
                          },
                          itemBuilder:
                              (_) => [
                                for (final filter in LibraryFilter.values.where(
                                  (f) =>
                                      widget.folderName == null ||
                                      f != LibraryFilter.folders,
                                ))
                                  PopupMenuItem(
                                    value: filter,
                                    child: Row(
                                      children: [
                                        SizedBox(
                                          width: 28,
                                          child:
                                              _filter == filter
                                                  ? const Icon(
                                                    Icons.check,
                                                    size: 20,
                                                  )
                                                  : null,
                                        ),
                                        Text(switch (filter) {
                                          LibraryFilter.all => 'All',
                                          LibraryFilter.documents =>
                                            'Documents',
                                          LibraryFilter.folders => 'Folders',
                                        }),
                                      ],
                                    ),
                                  ),
                              ],
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Row(
                              children: [
                                const Icon(Icons.filter_list_rounded),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    switch (_filter) {
                                      LibraryFilter.all => 'All',
                                      LibraryFilter.documents => 'Documents',
                                      LibraryFilter.folders => 'Folders',
                                    },
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: widget.onCreate,
                        icon: const Icon(Icons.add, size: 20),
                        style: FilledButton.styleFrom(
                          textStyle: Theme.of(context).textTheme.labelLarge,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                        ),
                        label: const Text('New'),
                      ),
                      _viewMenu(),
                      Container(
                        height: 25,
                        width: 1,
                        color: colors.outlineVariant,
                      ),
                      IconButton(
                        tooltip: 'Cloud & Backup Status',
                        onPressed: widget.onCloud,
                        icon: Icon(
                          widget.online
                              ? Icons.cloud_done_outlined
                              : Icons.cloud_off_outlined,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                final columns = (constraints.maxWidth /
                        (scale > 1.3 ? 170 : 120))
                    .floor()
                    .clamp(2, 6);
                return RefreshIndicator(
                  onRefresh: widget.onRefresh,
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      if (widget.loading && widget.items.isEmpty)
                        const SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (widget.error != null && widget.items.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text('Could not load your library.'),
                                TextButton(
                                  onPressed: widget.onRefresh,
                                  child: const Text('Retry'),
                                ),
                              ],
                            ),
                          ),
                        )
                      else if (visible.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (widget.folderName != null && _query.isEmpty)
                                  const SizedBox(
                                    width: 112,
                                    height: 102,
                                    child: FittedBox(
                                      child: EmptyFolderArtwork(),
                                    ),
                                  )
                                else
                                  Icon(
                                    widget.favouritesOnly
                                        ? Icons.star_border_rounded
                                        : Icons.folder_open_rounded,
                                    size: 52,
                                    color: colors.primary,
                                  ),
                                const SizedBox(height: 16),
                                Text(
                                  _query.isNotEmpty
                                      ? 'No matching items'
                                      : widget.favouritesOnly
                                      ? 'Your favourites live here'
                                      : widget.folderName != null
                                      ? 'This folder is empty'
                                      : 'No items here yet',
                                  textAlign: TextAlign.center,
                                  style:
                                      Theme.of(context).textTheme.titleMedium,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  widget.favouritesOnly
                                      ? 'Tap a star on a document or folder to save it here.'
                                      : widget.folderName != null
                                      ? 'Create a new document with New'
                                      : 'Create a document or folder with New.',
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                        )
                      else
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                          sliver:
                              _grid
                                  ? SliverGrid(
                                    gridDelegate:
                                        SliverGridDelegateWithFixedCrossAxisCount(
                                          crossAxisCount: columns,
                                          mainAxisExtent: 175 + 45 * scale,
                                          crossAxisSpacing: 8,
                                          mainAxisSpacing: 16,
                                        ),
                                    delegate: SliverChildBuilderDelegate(
                                      (context, index) => _tile(visible[index]),
                                      childCount: visible.length,
                                    ),
                                  )
                                  : SliverList(
                                    delegate: SliverChildBuilderDelegate(
                                      (context, index) => Column(
                                        children: [
                                          _tile(visible[index]),
                                          Divider(
                                            height: 1,
                                            color: colors.outlineVariant
                                                .withValues(alpha: .5),
                                          ),
                                        ],
                                      ),
                                      childCount: visible.length,
                                    ),
                                  ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
