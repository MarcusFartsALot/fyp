import 'package:flutter/material.dart';
import '../../data/models.dart';

Future<T?> showAppearanceSheet<T>(BuildContext context, Widget child) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => child,
    );

class _PickerFrame extends StatelessWidget {
  const _PickerFrame({
    required this.title,
    required this.subtitle,
    required this.child,
  });
  final String title, subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .8,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            child,
          ],
        ),
      ),
    ),
  );
}

class ThemePickerSheet extends StatelessWidget {
  const ThemePickerSheet({super.key, required this.current});
  final AppThemeMode current;

  @override
  Widget build(BuildContext context) => _PickerFrame(
    title: 'Theme',
    subtitle: 'Choose your look, or follow your phone’s appearance.',
    child: LayoutBuilder(
      builder: (context, constraints) {
        final stacked =
            constraints.maxWidth < 300 ||
            MediaQuery.textScalerOf(context).scale(14) > 21;
        Widget choice(AppThemeMode mode) => _Choice(
          key: ValueKey('theme_choice_${mode.name}'),
          label: mode.label,
          selected: mode == current,
          onTap: () => Navigator.pop(context, mode),
          child:
              stacked
                  ? Row(
                    children: [
                      SizedBox(
                        width: 76,
                        height: 92,
                        child: _ThemePreview(mode: mode),
                      ),
                      const SizedBox(width: 16),
                      Expanded(child: Text(mode.label)),
                      const SizedBox(width: 12),
                      _ChoiceMark(selected: mode == current),
                    ],
                  )
                  : Column(
                    children: [
                      SizedBox(height: 106, child: _ThemePreview(mode: mode)),
                      const SizedBox(height: 12),
                      Expanded(
                        child: Text(
                          mode.label,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _ChoiceMark(selected: mode == current),
                    ],
                  ),
        );
        return stacked
            ? Column(
              children: [
                for (final mode in AppThemeMode.values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: choice(mode),
                  ),
              ],
            )
            : IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < AppThemeMode.values.length; i++) ...[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(child: choice(AppThemeMode.values[i])),
                  ],
                ],
              ),
            );
      },
    ),
  );
}

class _ThemePreview extends StatelessWidget {
  const _ThemePreview({required this.mode});
  final AppThemeMode mode;

  @override
  Widget build(BuildContext context) {
    final dark = mode == AppThemeMode.dark;
    final background = dark ? const Color(0xFF10141D) : const Color(0xFFF0F4FA);
    final paper = dark ? const Color(0xFF303B4D) : Colors.white;
    final ink = dark ? const Color(0xFF90AFFF) : const Color(0xFF1F438F);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: mode == AppThemeMode.system ? null : background,
        gradient:
            mode == AppThemeMode.system
                ? const LinearGradient(
                  colors: [Color(0xFFF0F4FA), Color(0xFF202938)],
                )
                : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            dark
                ? Icons.dark_mode_outlined
                : mode == AppThemeMode.light
                ? Icons.light_mode_outlined
                : Icons.brightness_auto_outlined,
            size: 18,
            color: ink,
          ),
          const Spacer(),
          Container(
            height: 24,
            decoration: BoxDecoration(
              color: paper,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
          const SizedBox(height: 6),
          FractionallySizedBox(
            widthFactor: .7,
            child: Container(height: 5, color: ink.withValues(alpha: .55)),
          ),
          const SizedBox(height: 5),
          FractionallySizedBox(
            widthFactor: .45,
            child: Container(height: 5, color: ink.withValues(alpha: .25)),
          ),
        ],
      ),
    );
  }
}

class TextSizePickerSheet extends StatelessWidget {
  const TextSizePickerSheet({super.key, required this.current});
  final UiTextScale current;

  @override
  Widget build(BuildContext context) => _PickerFrame(
    title: 'Text size',
    subtitle:
        'Adjust text throughout the app. Your phone’s font size is the starting point.',
    child: Column(
      children: [
        for (final scale in [
          UiTextScale.small,
          UiTextScale.medium,
          UiTextScale.large,
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _Choice(
              key: ValueKey('text_size_choice_${scale.name}'),
              label: scale.label,
              selected: current == scale,
              onTap: () => Navigator.pop(context, scale),
              child: Row(
                children: [
                  SizedBox(
                    width: 64,
                    child: Text(
                      'Aa',
                      textScaler: TextScaler.noScaling,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 24 * scale.factor,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          scale.label,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          switch (scale) {
                            UiTextScale.small => 'A little more on each screen',
                            UiTextScale.medium =>
                              'Match your phone’s text size',
                            UiTextScale.large => 'A little easier to read',
                          },
                          style: Theme.of(
                            context,
                          ).textTheme.bodySmall?.copyWith(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  _ChoiceMark(selected: current == scale),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.child,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      child: Material(
        color:
            selected
                ? colors.primary.withValues(alpha: .08)
                : colors.surfaceContainerHighest.withValues(alpha: .4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: selected ? colors.primary : Colors.transparent,
            width: 1.5,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.all(12), child: child),
        ),
      ),
    );
  }
}

class _ChoiceMark extends StatelessWidget {
  const _ChoiceMark({required this.selected});
  final bool selected;
  @override
  Widget build(BuildContext context) => Icon(
    selected ? Icons.check_circle_rounded : Icons.circle_outlined,
    size: 22,
    color:
        selected
            ? Theme.of(context).colorScheme.primary
            : Theme.of(context).colorScheme.outline,
  );
}
