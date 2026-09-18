import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/notebook_page_settings.dart';
import '../../search/search_controller.dart';
import '../../search/search_models.dart';
import '../library/library_preview.dart';

final searchPreviewProvider = FutureProvider.autoDispose
    .family<Uint8List?, ({SearchUnit unit, int revision})>(
      (ref, key) => ref
          .read(searchSourceProvider)
          .thumbnail(key.unit.item.userId, key.unit),
    );

class SearchMatchPreview extends ConsumerWidget {
  const SearchMatchPreview({super.key, required this.match});
  final SearchPageMatch match;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unit = match.unit;
    if (unit.sheet == null) return LibraryPreview(item: unit.item);
    final preview =
        ref
            .watch(
              searchPreviewProvider((
                unit: unit,
                revision: unit.previewRevision,
              )),
            )
            .valueOrNull;
    if (preview == null) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Center(child: Icon(Icons.article_outlined, size: 48)),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        // Image coordinates stay correct with letterboxing and rotated pages.
        return Image.memory(
          preview,
          fit: BoxFit.contain,
          frameBuilder:
              (context, child, frame, sync) => Stack(
                fit: StackFit.expand,
                children: [
                  child,
                  CustomPaint(
                    painter: _MatchPainter(
                      unit,
                      match.matches
                          .map((m) => m.bounds)
                          .whereType<Rect>()
                          .toList(),
                    ),
                  ),
                ],
              ),
        );
      },
    );
  }
}

class _MatchPainter extends CustomPainter {
  _MatchPainter(this.unit, this.bounds);
  final SearchUnit unit;
  final List<Rect> bounds;
  @override
  void paint(Canvas canvas, Size size) {
    if (unit.notebook == null || unit.sheet == null) return;
    final ratio = notebookDisplayRatio(unit.notebook!, unit.sheet!);
    final fitted = applyBoxFit(BoxFit.contain, Size(ratio * 100, 100), size);
    final rect = Alignment.center.inscribe(
      fitted.destination,
      Offset.zero & size,
    );
    canvas.save();
    canvas.clipRect(rect);
    for (final b in bounds) {
      final target = Rect.fromLTWH(
        rect.left + b.left * rect.width,
        rect.top + b.top * rect.height,
        b.width * rect.width,
        b.height * rect.height,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(target, const Radius.circular(2)),
        Paint()..color = const Color(0x66FFB74D),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(target, const Radius.circular(2)),
        Paint()
          ..color = const Color(0xFFB76D00)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MatchPainter old) =>
      old.bounds != bounds || old.unit != unit;
}

class SearchHighlightedText extends StatelessWidget {
  const SearchHighlightedText(
    this.text,
    this.query, {
    super.key,
    this.maxLines = 3,
    this.bold = false,
  });
  final String text, query;
  final int maxLines;
  final bool bold;
  @override
  Widget build(BuildContext context) {
    final children = <TextSpan>[];
    final pattern = query.trim();
    var start = 0;
    if (pattern.isNotEmpty) {
      for (final m in RegExp(
        RegExp.escape(pattern),
        caseSensitive: false,
      ).allMatches(text)) {
        children.add(TextSpan(text: text.substring(start, m.start)));
        children.add(
          TextSpan(
            text: text.substring(m.start, m.end),
            style: const TextStyle(
              backgroundColor: Color(0xFFFFD180),
              color: Color(0xFF302000),
            ),
          ),
        );
        start = m.end;
      }
    }
    children.add(TextSpan(text: text.substring(start)));
    return Text.rich(
      TextSpan(children: children),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        fontWeight: bold ? FontWeight.w600 : FontWeight.normal,
      ),
    );
  }
}
