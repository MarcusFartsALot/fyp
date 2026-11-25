// lib/widgets/common/jm_logo.dart
import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

class JMLogoWidget extends StatelessWidget {
  final bool compact;
  const JMLogoWidget({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _LogoBadge(size: 24),
          const SizedBox(width: 6),
          Text(
            'J&M Notes',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13,
              color: AppColors.secondaryTextOf(context),
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        const _LogoBadge(size: 64),
        const SizedBox(height: 12),
        RichText(
          textScaler: MediaQuery.textScalerOf(context),
          text: TextSpan(
            children: [
              TextSpan(
                text: 'J&M ',
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              TextSpan(
                text: 'Notes',
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 28,
                  fontWeight: FontWeight.w400,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LogoBadge extends StatelessWidget {
  final double size;
  const _LogoBadge({required this.size});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.primary, AppColors.accentAlt],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(size * 0.25),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.35),
            blurRadius: size * 0.3,
            offset: Offset(0, size * 0.1),
          ),
        ],
      ),
      child: Center(
        child: Text(
          'JM',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
            fontSize: size * 0.35,
            fontFamily: AppTheme.fontFamily,
          ),
        ),
      ),
    );
  }
}
