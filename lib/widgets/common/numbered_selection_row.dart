import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import 'source_order_badge.dart';

class NumberedSelectionRow extends StatelessWidget {
  const NumberedSelectionRow({
    super.key,
    required this.position,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.trailing,
  });

  final int position;
  final String title;
  final VoidCallback? onTap;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Semantics(
    checked: position > 0,
    value: position > 0 ? 'Selection $position' : null,
    child: InkWell(
      onTap: onTap,
      splashFactory: NoSplash.splashFactory,
      overlayColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.pressed) ? Colors.transparent : null,
      ),
      child: Column(
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 68),
            child: Row(
              children: [
                ExcludeSemantics(child: SourceOrderBadge(position)),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                if (trailing != null) ...[const SizedBox(width: 8), trailing!],
              ],
            ),
          ),
          Divider(height: 1, indent: 44, color: AppColors.borderOf(context)),
        ],
      ),
    ),
  );
}
