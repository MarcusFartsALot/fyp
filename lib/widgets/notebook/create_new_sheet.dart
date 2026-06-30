// lib/widgets/notebook/create_new_sheet.dart
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../theme/app_theme.dart';

/// Bottom sheet shown when the user taps "New" on the notebooks landing
/// screen. Visually mirrors the reference app's "Create New" sheet.
/// Only the "Notebook" action is currently wired up — everything else is
/// shown for layout/visual parity but is disabled (greyed out, no-op).
class CreateNewSheet extends StatelessWidget {
  const CreateNewSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const CreateNewSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final sheetColor = isDark ? const Color(0xFF1C1C1E) : Colors.white;
    final rowColor = isDark ? const Color(0xFF2C2C2E) : AppColors.surfaceVariant;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Container(
          decoration: BoxDecoration(
            color: sheetColor,
            borderRadius: BorderRadius.circular(24),
          ),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Grab handle
              Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: theme.dividerColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Text(
                'Create New',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 16),

              // Folder row (disabled — no folder concept yet)
              _SheetRow(
                icon: Icons.folder_outlined,
                label: 'Folder',
                color: rowColor,
                enabled: false,
              ),
              const SizedBox(height: 10),

              // Stacked list rows
              Container(
                decoration: BoxDecoration(
                  color: rowColor,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    _ListRow(
                      icon: Icons.edit_note_rounded,
                      label: 'QuickNote',
                      enabled: false,
                    ),
                    _divider(theme),
                    _ListRow(
                      icon: Icons.document_scanner_outlined,
                      label: 'Scan Documents',
                      enabled: false,
                    ),
                    _divider(theme),
                    _ListRow(
                      icon: Icons.folder_copy_outlined,
                      label: 'Study Set',
                      enabled: false,
                    ),
                    _divider(theme),
                    _ListRow(
                      icon: Icons.image_outlined,
                      label: 'Image',
                      enabled: false,
                    ),
                    _divider(theme),
                    _ListRow(
                      icon: Icons.camera_alt_outlined,
                      label: 'Take Photo',
                      enabled: false,
                      isLast: true,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // Grid row: Notebook / Text Doc / Whiteboard
              Row(
                children: [
                  Expanded(
                    child: _GridTile(
                      icon: Icons.menu_book_rounded,
                      label: 'Notebook',
                      color: rowColor,
                      enabled: true,
                      onTap: () {
                        Navigator.pop(context);
                        context.push('/notebooks/new');
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _GridTile(
                      icon: Icons.description_outlined,
                      label: 'Text Doc',
                      color: rowColor,
                      enabled: false,
                      badge: 'NEW',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _GridTile(
                      icon: Icons.dashboard_outlined,
                      label: 'Whiteboard',
                      color: rowColor,
                      enabled: false,
                      badge: 'NEW',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Grid row: Import / Quick Record
              Row(
                children: [
                  Expanded(
                    child: _GridTile(
                      icon: Icons.file_download_outlined,
                      label: 'Import',
                      color: rowColor,
                      enabled: false,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _GridTile(
                      icon: Icons.mic_none_rounded,
                      label: 'Quick Record',
                      color: rowColor,
                      enabled: false,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _divider(ThemeData theme) => Divider(
    height: 1,
    indent: 56,
    color: theme.dividerColor.withOpacity(0.5),
  );
}

class _SheetRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final bool enabled;
  final VoidCallback? onTap;

  const _SheetRow({
    required this.icon,
    required this.label,
    required this.color,
    required this.enabled,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = enabled
        ? theme.textTheme.bodyLarge?.color
        : theme.disabledColor;

    return Material(
      color: color,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(icon, size: 20, color: fg),
              const SizedBox(width: 14),
              Text(
                label,
                style: theme.textTheme.bodyLarge?.copyWith(color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ListRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool enabled;
  final bool isLast;
  final VoidCallback? onTap;

  const _ListRow({
    required this.icon,
    required this.label,
    required this.enabled,
    this.isLast = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = enabled
        ? theme.textTheme.bodyLarge?.color
        : theme.disabledColor;

    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.vertical(
        top: const Radius.circular(0),
        bottom: isLast ? const Radius.circular(16) : Radius.zero,
      ),
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Row(
            children: [
              Icon(icon, size: 20, color: fg),
              const SizedBox(width: 14),
              Text(
                label,
                style: theme.textTheme.bodyLarge?.copyWith(color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GridTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final bool enabled;
  final String? badge;
  final VoidCallback? onTap;

  const _GridTile({
    required this.icon,
    required this.label,
    required this.color,
    required this.enabled,
    this.badge,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = enabled
        ? theme.textTheme.bodyMedium?.color
        : theme.disabledColor;

    return Material(
      color: color,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: enabled ? onTap : null,
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Column(
                children: [
                  Icon(icon, size: 22, color: fg),
                  const SizedBox(height: 8),
                  Text(
                    label,
                    style: theme.textTheme.bodySmall?.copyWith(color: fg),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
            if (badge != null)
              Positioned(
                top: 4,
                right: 4,
                child: Container(
                  padding:
                  const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.warning.withOpacity(0.85),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    badge!,
                    style: const TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}