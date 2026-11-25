import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

/// A positive position is selected. Zero is an available source.
class SourceOrderBadge extends StatelessWidget {
  const SourceOrderBadge(this.position, {super.key, this.onPhoto = false});

  final int position;
  final bool onPhoto;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final selected = position > 0;
    final fill = AppColors.primarySoftOf(context);
    const fontSize = 14.0;
    final scaledSize = MediaQuery.textScalerOf(context).scale(fontSize);
    return Container(
      width: 26,
      height: 26,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color:
            selected
                ? fill
                : onPhoto
                ? Colors.black38
                : Colors.transparent,
        border: Border.all(
          width: 2,
          color:
              onPhoto
                  ? Colors.white
                  : selected
                  ? AppColors.strongBorderOf(context)
                  : colors.outline,
        ),
      ),
      child:
          selected
              ? FittedBox(
                fit: BoxFit.scaleDown,
                child: SizedBox(
                  height: scaledSize,
                  child: Baseline(
                    // Roobert's lining numerals are 0.7 em tall above the baseline.
                    baseline: scaledSize * .85,
                    baselineType: TextBaseline.alphabetic,
                    child: Text(
                      '$position',
                      maxLines: 1,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: fontSize,
                        height: 1,
                        letterSpacing: 0,
                        color: colors.onSurface,
                        fontWeight: FontWeight.bold,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              )
              : null,
    );
  }
}
