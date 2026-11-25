import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

class SheetOptionGroup extends StatelessWidget {
  const SheetOptionGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    const padding = 16.0;
    const leadingWidth = 32.0;
    const gap = 16.0;
    final background =
        AppColors.isDark(context) ? AppColors.sheetOptionGroupDark : Colors.white;
    return Material(
      color: background,
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(22),
      child: ListTileTheme.merge(
        visualDensity: VisualDensity.standard,
        contentPadding: const EdgeInsets.symmetric(horizontal: padding),
        minLeadingWidth: leadingWidth,
        horizontalTitleGap: gap,
        child: Column(
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0)
                const Divider(
                  height: 1,
                  indent: padding + leadingWidth + gap,
                  endIndent: padding,
                ),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}
