// lib/widgets/common/jm_app_bar.dart
import 'package:flutter/material.dart';
import 'jm_logo.dart';

class JMAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final bool showLogo;
  final List<Widget>? actions;
  final Widget? bottom;

  const JMAppBar({
    super.key,
    required this.title,
    this.showLogo = false,
    this.actions,
    this.bottom,
  });

  @override
  Size get preferredSize =>
      Size.fromHeight(bottom != null ? kToolbarHeight + 48 : kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      title:
          showLogo
              ? const Row(children: [JMLogoWidget(compact: true)])
              : Text(title),
      actions: actions,
      bottom:
          bottom != null
              ? PreferredSize(
                preferredSize: const Size.fromHeight(48),
                child: bottom!,
              )
              : null,
    );
  }
}
