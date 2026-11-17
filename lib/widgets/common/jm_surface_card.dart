import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// The shared outlined surface used by folder, page, and settings modules.
class JMSurfaceCard extends StatelessWidget {
  const JMSurfaceCard({
    super.key,
    required this.child,
    this.onTap,
    this.margin = EdgeInsets.zero,
    this.padding = const EdgeInsets.all(16),
    this.color,
    this.borderColor,
    this.radius = AppRadii.card,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry margin;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final Color? borderColor;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(
        color: borderColor ?? AppColors.borderOf(context),
        width: 1,
      ),
    );

    return Padding(
      padding: margin,
      child: Material(
        color: color ?? AppColors.surfaceOf(context),
        surfaceTintColor: Colors.transparent,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: onTap == null
            ? Padding(padding: padding, child: child)
            : InkWell(
                onTap: onTap,
                child: Padding(padding: padding, child: child),
              ),
      ),
    );
  }
}

class JMIconBadge extends StatelessWidget {
  const JMIconBadge({
    super.key,
    required this.icon,
    this.color,
    this.size = 48,
    this.iconSize = 23,
  });

  final IconData icon;
  final Color? color;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? Theme.of(context).colorScheme.primary;
    final isDark = AppColors.isDark(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: isDark ? 0.20 : 0.10),
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      alignment: Alignment.center,
      child: Icon(icon, color: tint, size: iconSize),
    );
  }
}
