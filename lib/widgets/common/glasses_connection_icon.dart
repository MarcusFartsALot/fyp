import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

enum GlassesButtonStatus { waiting, connected, connecting, ready, retrying }

class GlassesConnectionIcon extends StatelessWidget {
  const GlassesConnectionIcon({
    super.key,
    required this.status,
    required this.onPressed,
  });
  final GlassesButtonStatus status;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final label = switch (status) {
      GlassesButtonStatus.connecting => 'Connecting glasses',
      GlassesButtonStatus.retrying => 'Reconnecting glasses',
      GlassesButtonStatus.waiting => 'Glasses connection',
      _ => 'Glasses connected',
    };
    final connected =
        status == GlassesButtonStatus.ready ||
        status == GlassesButtonStatus.connected;
    return IconButton(
      key: const ValueKey('home_glasses_connection'),
      tooltip: label,
      onPressed: onPressed,
      icon: FaIcon(
        FontAwesomeIcons.glasses,
        size: 20,
        color:
            connected
                ? (Theme.of(context).brightness == Brightness.dark
                    ? Colors.greenAccent
                    : Colors.green.shade800)
                : null,
      ),
    );
  }
}
