import 'package:flutter/material.dart';
import 'dart:math' as math;
import 'glasses_capture_illustration.dart';

/// Connection artwork and progress shared by glasses capture and recording.
class GlassesCameraStatus extends StatelessWidget {
  const GlassesCameraStatus({
    super.key,
    required this.connecting,
    this.message,
    this.title,
    this.photoReady = false,
  });
  final bool connecting;
  final String? message;
  final String? title;
  final bool photoReady;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlassesCaptureIllustration(
              animate: connecting,
              width: 200,
              phase:
                  photoReady
                      ? GlassesAnimationPhase.preparing
                      : GlassesAnimationPhase.connecting,
            ),
            const SizedBox(height: 24),
            Text(
              title ??
                  (photoReady
                      ? 'Opening your photo'
                      : connecting
                      ? 'Connecting to your glasses'
                      : 'Connect your glasses'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            Text(
              message ??
                  (photoReady
                      ? 'Choose the text you want to keep'
                      : 'Connect them in Meta AI and put them on\nYour camera preview will appear here'),
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
            if (connecting)
              const Padding(
                padding: EdgeInsets.only(top: 24),
                child: SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Shared recovery action with a stable, generous touch target in both engines.
class GlassesCameraButton extends StatelessWidget {
  const GlassesCameraButton({super.key, required this.onPressed});
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(64),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        disabledBackgroundColor: colors.primaryContainer,
        disabledForegroundColor: colors.onPrimaryContainer,
      ),
      child: Row(
        children: [
          const Icon(Icons.videocam_rounded, size: 24),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              'Open live camera',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color:
                    onPressed == null
                        ? colors.onPrimaryContainer
                        : colors.onPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 10),
          const Icon(Icons.arrow_forward_rounded, size: 20),
        ],
      ),
    );
  }
}

class GlassesShutterButton extends StatelessWidget {
  const GlassesShutterButton({super.key, required this.onPressed});
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    return Semantics(
      label: 'Capture photo',
      button: true,
      enabled: onPressed != null,
      child: Tooltip(
        message: 'Capture photo',
        excludeFromSemantics: true,
        child: SizedBox.square(
          dimension: 80,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: onPressed == null ? ink.withValues(alpha: .3) : ink,
                width: 3,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(5),
              child: Material(
                color: onPressed == null ? ink.withValues(alpha: .24) : ink,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: const ValueKey('glasses_shutter'),
                  customBorder: const CircleBorder(),
                  onTap: onPressed,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Receiving and preparing are states of the camera page, not extra routes.
/// A paused live frame is removed so it cannot look like a stuck camera feed.
class GlassesPhotoProgress extends StatelessWidget {
  const GlassesPhotoProgress({super.key, required this.stage, this.fraction});
  final String stage;
  final double? fraction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final motion =
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180);
    final value = stage == 'transferring' ? fraction?.clamp(0.0, 1.0) : null;
    final phase = switch (stage) {
      'saving' => 2,
      'transferring' => 1,
      _ => 0,
    };
    final title = switch (stage) {
      'saving' => 'Preparing your photo',
      'transferring' => 'Receiving your photo',
      _ => 'Taking your photo',
    };
    final hint = switch (stage) {
      'saving' => 'Next, choose the text you want to keep',
      'transferring' => 'Your photo is on its way',
      _ => 'Getting your photo ready to send',
    };
    return LayoutBuilder(
      builder:
          (context, bounds) => Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GlassesCaptureIllustration(
                      animate: true,
                      phase: switch (stage) {
                        'transferring' => GlassesAnimationPhase.transferring,
                        'saving' => GlassesAnimationPhase.preparing,
                        _ => GlassesAnimationPhase.capturing,
                      },
                      width: math.min(
                        260,
                        math.min(
                          bounds.maxWidth - 48,
                          math.max(100, bounds.maxHeight * .58),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    AnimatedSwitcher(
                      duration: motion,
                      child: Text(
                        title,
                        key: ValueKey(title),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      hint,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 28),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Expanded(
                          child: LinearProgressIndicator(
                            value: value,
                            minHeight: 4,
                            borderRadius: BorderRadius.circular(4),
                            backgroundColor: colors.surfaceContainerHighest,
                          ),
                        ),
                        if (value != null) ...[
                          const SizedBox(width: 16),
                          Text(
                            '${(value * 100).round()}%',
                            style: theme.textTheme.titleMedium,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 28),
                    Row(
                      children: [
                        for (var i = 0; i < 3; i++)
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AnimatedContainer(
                                  duration: motion,
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color:
                                        i < phase
                                            ? colors.primary
                                            : i == phase
                                            ? colors.primaryContainer
                                            : colors.surfaceContainerHigh,
                                  ),
                                  child: Icon(
                                    i < phase
                                        ? Icons.check_rounded
                                        : [
                                          Icons.camera_alt_outlined,
                                          Icons.file_download_outlined,
                                          Icons.crop_rounded,
                                        ][i],
                                    size: 16,
                                    color:
                                        i < phase
                                            ? colors.onPrimary
                                            : i == phase
                                            ? colors.onPrimaryContainer
                                            : colors.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  ['Capture', 'Receive', 'Prepare'][i],
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color:
                                        i == phase
                                            ? colors.onSurface
                                            : colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
    );
  }
}
