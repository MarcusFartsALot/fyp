import 'package:flutter/material.dart';

/// Google account photo with a standard, non-editable account icon fallback.
class AccountAvatar extends StatelessWidget {
  const AccountAvatar({super.key, this.photoUrl, this.size = 56});
  final String? photoUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fallback = ColoredBox(
      color: colors.primaryContainer,
      child: Center(
        child: Icon(
          Icons.person_outline_rounded,
          size: size * .5,
          color: colors.onPrimaryContainer,
        ),
      ),
    );
    return Semantics(
      label: photoUrl == null ? 'Profile icon' : 'Google profile photo',
      image: true,
      child: ClipOval(
        child: SizedBox.square(
          dimension: size,
          child:
              photoUrl == null
                  ? fallback
                  : Image.network(
                    photoUrl!,
                    fit: BoxFit.cover,
                    excludeFromSemantics: true,
                    frameBuilder:
                        (context, child, frame, synchronous) =>
                            frame == null ? fallback : child,
                    errorBuilder: (_, error, stack) => fallback,
                  ),
        ),
      ),
    );
  }
}
