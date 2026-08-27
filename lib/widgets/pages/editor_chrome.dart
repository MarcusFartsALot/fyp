import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

enum JMEditorMenuAction { rename, exportPdf, exportText }

enum JMEditorToolbarMode { primary, formatting, lists, annotations }

/// Compact editor app bar inspired by the supplied mobile-note references.
/// All controls use the same one-pixel border token as the rest of J&M.
class JMEditorTopBar extends StatelessWidget implements PreferredSizeWidget {
  const JMEditorTopBar({
    super.key,
    required this.onBack,
    required this.onUndo,
    required this.onRedo,
    required this.canUndo,
    required this.canRedo,
    this.onShare,
    this.onMenuSelected,
    this.moreMenu,
    this.enabled = true,
    this.keyboardVisible = false,
    this.onDoneEditing,
  }) : assert(
          onMenuSelected != null || moreMenu != null,
          'Provide either onMenuSelected or moreMenu.',
        );

  final VoidCallback onBack;
  final VoidCallback onUndo;
  final VoidCallback onRedo;
  final VoidCallback? onShare;
  final ValueChanged<JMEditorMenuAction>? onMenuSelected;

  /// Replaces the default TextDoc/QuickNote menu while retaining the shared
  /// bordered action-group styling.
  final Widget? moreMenu;
  final bool canUndo;
  final bool canRedo;
  final bool enabled;
  final bool keyboardVisible;
  final VoidCallback? onDoneEditing;

  @override
  Size get preferredSize => const Size.fromHeight(68);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      automaticallyImplyLeading: false,
      toolbarHeight: preferredSize.height,
      leadingWidth: 58,
      leading: Padding(
        padding: const EdgeInsets.only(left: 12),
        child: _EditorTopAction(
          key: const ValueKey('editor_back'),
          icon: Icons.arrow_back_ios_new_rounded,
          tooltip: 'Save and go back',
          onPressed: onBack,
        ),
      ),
      title: const SizedBox.shrink(),
      actions: [
        _EditorTopAction(
          key: const ValueKey('editor_undo'),
          icon: Icons.undo_rounded,
          tooltip: 'Undo',
          onPressed: enabled && canUndo ? onUndo : null,
        ),
        const SizedBox(width: 4),
        _EditorTopAction(
          key: const ValueKey('editor_redo'),
          icon: Icons.redo_rounded,
          tooltip: 'Redo',
          onPressed: enabled && canRedo ? onRedo : null,
        ),
        const SizedBox(width: 4),
        _EditorShareMoreGroup(
          enabled: enabled,
          onShare: onShare,
          onMenuSelected: onMenuSelected,
          moreMenu: moreMenu,
        ),
        if (keyboardVisible && onDoneEditing != null) ...[
          const SizedBox(width: 4),
          _EditorTopAction(
            key: const ValueKey('editor_done'),
            icon: Icons.check_rounded,
            tooltip: 'Done editing',
            emphasized: true,
            onPressed: onDoneEditing,
          ),
        ],
        const SizedBox(width: 10),
      ],
    );
  }
}

class JMEditorTitle extends StatelessWidget {
  const JMEditorTitle({
    super.key,
    required this.title,
    required this.onTap,
  });

  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Rename $title',
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.small),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.edit_outlined,
                size: 18,
                color: AppColors.secondaryTextOf(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class JMEditorToolbarAction {
  const JMEditorToolbarAction({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.selected = false,
    this.iconColor,
    this.semanticKey,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool selected;
  final Color? iconColor;
  final Key? semanticKey;
}

/// A mode-aware command strip. When placed after an Expanded editor inside a
/// Scaffold body it is always laid out immediately above the software keyboard.
class JMEditorKeyboardToolbar extends StatelessWidget {
  const JMEditorKeyboardToolbar({
    super.key,
    required this.mode,
    required this.actions,
    required this.keyboardVisible,
    this.enabled = true,
  });

  final JMEditorToolbarMode mode;
  final List<JMEditorToolbarAction> actions;
  final bool keyboardVisible;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      bottom: !keyboardVisible,
      minimum: EdgeInsets.only(bottom: keyboardVisible ? 6 : 2),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        child: Container(
          key: ValueKey('editor_toolbar_${mode.name}'),
          height: 54,
          decoration: BoxDecoration(
            color: AppColors.surfaceOf(context),
            borderRadius: BorderRadius.circular(AppRadii.sheet),
            border: Border.all(color: AppColors.borderOf(context)),
          ),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            itemCount: actions.length,
            separatorBuilder: (_, __) => const SizedBox(width: 3),
            itemBuilder: (context, index) {
              final action = actions[index];
              return Tooltip(
                message: action.tooltip,
                child: IconButton(
                  key: action.semanticKey,
                  constraints: const BoxConstraints.tightFor(
                    width: 43,
                    height: 43,
                  ),
                  padding: EdgeInsets.zero,
                  style: IconButton.styleFrom(
                    backgroundColor: action.selected
                        ? AppColors.primarySoftOf(context)
                        : Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadii.control),
                    ),
                  ),
                  onPressed: enabled ? action.onPressed : null,
                  icon: Icon(
                    action.icon,
                    size: 23,
                    color: !enabled || action.onPressed == null
                        ? AppColors.disabledTextOf(context)
                        : action.iconColor ??
                            (action.selected
                                ? Theme.of(context).colorScheme.primary
                                : Theme.of(context).colorScheme.onSurface),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _EditorTopAction extends StatelessWidget {
  const _EditorTopAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.emphasized = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: emphasized
            ? Theme.of(context).colorScheme.primary
            : AppColors.subtleSurfaceOf(context),
        shape: CircleBorder(
          side: BorderSide(
            color: emphasized
                ? Theme.of(context).colorScheme.primary
                : AppColors.borderOf(context),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox.square(
            dimension: 40,
            child: Icon(
              icon,
              size: 22,
              color: onPressed == null
                  ? AppColors.disabledTextOf(context)
                  : emphasized
                      ? Theme.of(context).colorScheme.onPrimary
                      : Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

class _EditorShareMoreGroup extends StatelessWidget {
  const _EditorShareMoreGroup({
    required this.enabled,
    required this.onShare,
    required this.onMenuSelected,
    required this.moreMenu,
  });

  final bool enabled;
  final VoidCallback? onShare;
  final ValueChanged<JMEditorMenuAction>? onMenuSelected;
  final Widget? moreMenu;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: const ValueKey('editor_share_more_group'),
      color: AppColors.subtleSurfaceOf(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.sheet),
        side: BorderSide(color: AppColors.borderOf(context)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onShare != null)
            Tooltip(
              message: 'Share',
              child: InkWell(
                key: const ValueKey('editor_share'),
                onTap: enabled ? onShare : null,
                child: SizedBox.square(
                  dimension: 40,
                  child: Icon(
                    Icons.ios_share_rounded,
                    size: 22,
                    color: enabled
                        ? Theme.of(context).colorScheme.onSurface
                        : AppColors.disabledTextOf(context),
                  ),
                ),
              ),
            ),
          if (onShare != null)
            SizedBox(
              height: 24,
              child: VerticalDivider(
                width: 1,
                thickness: 1,
                color: AppColors.borderOf(context),
              ),
            ),
          if (moreMenu case final customMoreMenu?)
            customMoreMenu
          else
            PopupMenuButton<JMEditorMenuAction>(
              key: const ValueKey('editor_more'),
              tooltip: 'More options',
              enabled: enabled,
              onSelected: onMenuSelected,
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: JMEditorMenuAction.rename,
                  child: _EditorMenuLabel(
                    icon: Icons.edit_outlined,
                    label: 'Rename',
                  ),
                ),
                PopupMenuItem(
                  value: JMEditorMenuAction.exportPdf,
                  child: _EditorMenuLabel(
                    icon: Icons.picture_as_pdf_outlined,
                    label: 'Export PDF',
                  ),
                ),
                PopupMenuItem(
                  value: JMEditorMenuAction.exportText,
                  child: _EditorMenuLabel(
                    icon: Icons.description_outlined,
                    label: 'Export text',
                  ),
                ),
              ],
              child: SizedBox.square(
                dimension: 40,
                child: Icon(
                  Icons.more_horiz_rounded,
                  size: 22,
                  color: enabled
                      ? Theme.of(context).colorScheme.onSurface
                      : AppColors.disabledTextOf(context),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _EditorMenuLabel extends StatelessWidget {
  const _EditorMenuLabel({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 12),
          Text(label),
        ],
      );
}
