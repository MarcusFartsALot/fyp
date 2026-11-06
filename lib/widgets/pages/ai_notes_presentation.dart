import 'dart:math' as math;
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

class AiImageSelectionView extends StatelessWidget {
  const AiImageSelectionView({
    super.key,
    required this.paths,
    required this.onSource,
    required this.onRemove,
    required this.onMove,
    required this.adding,
    required this.glassesAvailable,
    this.error,
  });
  final List<String> paths;
  final ValueChanged<String> onSource;
  final ValueChanged<int> onRemove;
  final void Function(int from, int to) onMove;
  final bool adding, glassesAvailable;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Start with your images',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Capture a page or choose photos you already have',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 24),
          AiImageSources(
            enabled: !adding && paths.length < 20,
            onSelect: onSource,
            glassesAvailable: glassesAvailable,
          ),
          const SizedBox(height: 28),
          if (paths.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 30),
              child: Column(
                children: [
                  Icon(
                    Icons.collections_outlined,
                    size: 44,
                    color: colors.primary.withValues(alpha: .65),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'A few photos, a clearer set of notes',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Add up to 20 images to get started',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Your images',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  '${paths.length} / 20',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Keep them in the order you want to read',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: paths.length,
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 190,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: .78,
              ),
              itemBuilder:
                  (context, index) => Material(
                    borderRadius: BorderRadius.circular(18),
                    clipBehavior: Clip.antiAlias,
                    color: colors.surfaceContainerLow,
                    child: Column(
                      children: [
                        Expanded(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Image.file(
                                File(paths[index]),
                                fit: BoxFit.cover,
                                cacheWidth: 360,
                                errorBuilder:
                                    (_, __, ___) => const Center(
                                      child: Icon(Icons.image_outlined),
                                    ),
                              ),
                              Positioned(
                                top: 4,
                                right: 4,
                                child: IconButton(
                                  tooltip: 'Remove image ${index + 1}',
                                  onPressed:
                                      adding ? null : () => onRemove(index),
                                  style: IconButton.styleFrom(
                                    backgroundColor: Colors.black54,
                                    foregroundColor: Colors.white,
                                  ),
                                  icon: const Icon(Icons.close, size: 18),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(left: 12),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Image ${index + 1}',
                                  style: theme.textTheme.labelLarge,
                                ),
                              ),
                              PopupMenuButton<int>(
                                tooltip: 'Reorder image ${index + 1}',
                                enabled: !adding,
                                icon: const Icon(Icons.more_horiz, size: 20),
                                onSelected: (to) => onMove(index, to),
                                itemBuilder:
                                    (_) => [
                                      PopupMenuItem(
                                        value: index - 1,
                                        enabled: index > 0,
                                        child: const Text('Move earlier'),
                                      ),
                                      PopupMenuItem(
                                        value: index + 1,
                                        enabled: index < paths.length - 1,
                                        child: const Text('Move later'),
                                      ),
                                    ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
            ),
          ],
          if (adding)
            const Padding(
              padding: EdgeInsets.only(top: 16),
              child: Text('Adding your images'),
            ),
          if (error != null)
            Container(
              margin: const EdgeInsets.only(top: 20),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colors.errorContainer.withValues(alpha: .45),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline,
                    size: 20,
                    color: colors.onErrorContainer,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      error!,
                      style: TextStyle(color: colors.onErrorContainer),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Source controls and generation artwork shared by every document editor.
class AiImageSources extends StatelessWidget {
  const AiImageSources({
    super.key,
    required this.enabled,
    required this.onSelect,
    this.glassesAvailable = false,
  });
  final bool enabled, glassesAvailable;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _source(
        context,
        'camera',
        'Camera',
        const Icon(Icons.camera_alt_outlined),
      ),
      const SizedBox(width: 10),
      _source(
        context,
        'gallery',
        'Gallery',
        const Icon(Icons.photo_library_outlined),
      ),
      if (glassesAvailable) ...[
        const SizedBox(width: 10),
        _source(
          context,
          'glasses',
          'Glasses',
          const FaIcon(FontAwesomeIcons.glasses, size: 24),
        ),
      ],
    ],
  );

  Widget _source(
    BuildContext context,
    String value,
    String label,
    Widget icon,
  ) {
    final colors = Theme.of(context).colorScheme;
    return Expanded(
      child: Material(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? () => onSelect(value) : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 20),
            child: Column(
              children: [
                IconTheme(
                  data: IconThemeData(
                    color:
                        enabled
                            ? colors.primary
                            : colors.onSurfaceVariant.withValues(alpha: .4),
                  ),
                  child: icon,
                ),
                const SizedBox(height: 12),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AiNotesGeneratingView extends StatefulWidget {
  const AiNotesGeneratingView({super.key});
  @override
  State<AiNotesGeneratingView> createState() => _AiNotesGeneratingViewState();
}

class _AiNotesGeneratingViewState extends State<AiNotesGeneratingView>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
  );
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) {
      _motion.stop();
      _motion.value = .65;
    } else if (!_motion.isAnimating) {
      _motion.repeat();
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder:
          (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(28, 24, 28, 32),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ExcludeSemantics(
                      child: RepaintBoundary(
                        child: SizedBox(
                          width: math.min(280, constraints.maxWidth - 48),
                          height: 230,
                          child: CustomPaint(
                            key: const ValueKey('ai_notes_animation'),
                            painter: _NotesPainter(_motion, theme.colorScheme),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 28),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        'Creating your notes',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Bringing your ideas together',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
    );
  }
}

/// A real paint animation: lines are written, the page clears, the pen returns.
/// Repainting never rebuilds the editor or performs network/file work.
class _NotesPainter extends CustomPainter {
  _NotesPainter(this.motion, this.colors) : super(repaint: motion);
  final Animation<double> motion;
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    final scale = math.min(size.width / 280, size.height / 230);
    canvas.scale(scale);
    final t = motion.value;
    final float = math.sin(t * math.pi * 2) * 3;
    final page = RRect.fromRectAndRadius(
      Rect.fromLTWH(-72, -92 + float, 144, 184),
      const Radius.circular(16),
    );
    final back = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-60, -83, 144, 184),
      const Radius.circular(16),
    );
    canvas.save();
    canvas.rotate(.09);
    canvas.drawRRect(
      back,
      Paint()..color = colors.primary.withValues(alpha: .10),
    );
    canvas.restore();
    canvas.drawShadow(
      Path()..addRRect(page),
      Colors.black.withValues(alpha: .16),
      12,
      false,
    );
    canvas.drawRRect(page, Paint()..color = colors.surfaceContainerLowest);
    canvas.drawRRect(
      page,
      Paint()
        ..color = colors.outlineVariant.withValues(alpha: .7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    final writing = (t / .64).clamp(0.0, 1.0);
    final opacity = t < .76 ? 1.0 : (1 - (t - .76) / .12).clamp(0.0, 1.0);
    const lengths = [68.0, 96.0, 86.0, 92.0, 57.0];
    for (var i = 0; i < lengths.length; i++) {
      final portion = (writing * lengths.length - i).clamp(0.0, 1.0);
      final y = -50.0 + i * 25 + float;
      if (portion > 0) {
        canvas.drawLine(
          Offset(-47, y),
          Offset(-47 + lengths[i] * portion, y),
          Paint()
            ..color = (i == 0 ? colors.primary : colors.onSurfaceVariant)
                .withValues(alpha: (i == 0 ? .9 : .35) * opacity)
            ..strokeWidth = i == 0 ? 6 : 4
            ..strokeCap = StrokeCap.round,
        );
      }
    }
    final row = (writing * lengths.length).floor().clamp(0, lengths.length - 1);
    final portion = (writing * lengths.length - row).clamp(0.0, 1.0);
    final tip = Offset(-47 + lengths[row] * portion, -50 + row * 25.0 + float);
    final returnProgress = ((t - .80) / .20).clamp(0.0, 1.0);
    final pen =
        Offset.lerp(
          tip,
          const Offset(-47, -50),
          Curves.easeInOut.transform(returnProgress),
        )! -
        Offset(0, math.sin(returnProgress * math.pi) * 32);
    canvas.save();
    canvas.translate(pen.dx, pen.dy);
    canvas.rotate(.48);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-4.5, -66, 9, 56),
        const Radius.circular(3),
      ),
      Paint()..color = colors.primary,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-4.5, -10)
        ..lineTo(4.5, -10)
        ..lineTo(0, 0)
        ..close(),
      Paint()..color = colors.onSurfaceVariant,
    );
    canvas.drawLine(
      const Offset(1, -60),
      const Offset(1, -16),
      Paint()
        ..color = colors.onPrimary.withValues(alpha: .4)
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
    _spark(
      canvas,
      Offset(100, -59 + math.sin(t * math.pi * 2) * 6),
      9,
      colors.primary.withValues(alpha: .65),
    );
    _spark(
      canvas,
      Offset(-102, 43 - math.sin(t * math.pi * 2) * 6),
      5,
      colors.primary.withValues(alpha: .35),
    );
    canvas.restore();
  }

  void _spark(Canvas canvas, Offset center, double radius, Color color) {
    canvas.drawPath(
      Path()
        ..moveTo(center.dx, center.dy - radius)
        ..quadraticBezierTo(
          center.dx + 1,
          center.dy - 1,
          center.dx + radius,
          center.dy,
        )
        ..quadraticBezierTo(
          center.dx + 1,
          center.dy + 1,
          center.dx,
          center.dy + radius,
        )
        ..quadraticBezierTo(
          center.dx - 1,
          center.dy + 1,
          center.dx - radius,
          center.dy,
        )
        ..quadraticBezierTo(
          center.dx - 1,
          center.dy - 1,
          center.dx,
          center.dy - radius,
        )
        ..close(),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_NotesPainter oldDelegate) =>
      oldDelegate.colors != colors || oldDelegate.motion != motion;
}
