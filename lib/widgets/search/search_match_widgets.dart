import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/notebook_page_settings.dart';
import '../../search/search_controller.dart';
import '../../search/search_models.dart';
import '../../theme/app_theme.dart';
import '../notebook/notebook_text_editor.dart';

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
    final hit = match.occurrences.first;
    if (unit.sheet == null) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Align(
            alignment: Alignment.centerLeft,
            child: SearchOccurrenceText(hit: hit, maxLines: 5),
          ),
        ),
      );
    }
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
    // Image coordinates stay correct with letterboxing and rotated pages.
    return Image.memory(
      preview,
      fit: BoxFit.contain,
      frameBuilder:
          (context, child, frame, sync) => Stack(
            fit: StackFit.expand,
            children: [
              child,
              if (frame != null) CustomPaint(painter: _MatchPainter(unit, hit)),
            ],
          ),
    );
  }
}

List<Rect> searchOccurrenceBounds(SearchUnit unit, SearchOccurrence hit) {
  final element = hit.source.element;
  final sheet = unit.sheet;
  final notebook = unit.notebook;
  if (element != null && sheet != null && notebook != null) {
    final ratio = notebookSceneRatio(notebook, sheet);
    // Match the notebook thumbnail's text layout at recognition resolution.
    final width = math.min(1400.0, 2600 * ratio);
    final height = width / ratio;
    final scale = width / 400;
    final inset =
        (element.boxStyle.padding + element.boxStyle.borderWidth) * scale;
    final available = math.max(0.0, element.width * width - inset * 2);
    final painter = TextPainter(
      text: notebookTextSpan(element, scale),
      textDirection: TextDirection.ltr,
      textAlign: notebookTextAlign(element),
    )..layout(minWidth: available, maxWidth: available);
    try {
      final turns = NotebookPageSettings.of(sheet.elements).quarterTurns;
      final left = element.x * width + inset;
      final top = element.y * height + inset;
      final center = Offset(
        (element.x + element.width / 2) * width,
        (element.y + element.height / 2) * height,
      );
      Offset rotate(Offset point) {
        final delta = point - center;
        final cos = math.cos(element.rotation);
        final sin = math.sin(element.rotation);
        return center +
            Offset(
              delta.dx * cos - delta.dy * sin,
              delta.dx * sin + delta.dy * cos,
            );
      }

      return [
        for (final box in painter.getBoxesForSelection(
          TextSelection(baseOffset: hit.start, extentOffset: hit.end),
        ))
          rotateSearchRect(
            _normalizedTextBounds(
              box.toRect().shift(Offset(left, top)),
              rotate,
              width,
              height,
            ),
            turns,
          ),
      ];
    } finally {
      painter.dispose();
    }
  }
  final bounds = hit.source.bounds;
  if (bounds == null) return const [];
  // Older recognition results have word or line boxes. Use the matched
  // fraction of the span when the recognizer only supplied a larger region.
  final length = hit.source.text.length;
  return [
    Rect.fromLTRB(
      bounds.left + bounds.width * hit.start / length,
      bounds.top,
      bounds.left + bounds.width * hit.end / length,
      bounds.bottom,
    ),
  ];
}

Rect _normalizedTextBounds(
  Rect bounds,
  Offset Function(Offset) rotate,
  double width,
  double height,
) {
  final corners =
      [
        bounds.topLeft,
        bounds.topRight,
        bounds.bottomLeft,
        bounds.bottomRight,
      ].map(rotate).toList();
  return Rect.fromLTRB(
    corners.map((p) => p.dx).reduce(math.min) / width,
    corners.map((p) => p.dy).reduce(math.min) / height,
    corners.map((p) => p.dx).reduce(math.max) / width,
    corners.map((p) => p.dy).reduce(math.max) / height,
  );
}

class SearchOccurrenceText extends StatelessWidget {
  const SearchOccurrenceText({super.key, required this.hit, this.maxLines = 3});
  final SearchOccurrence hit;
  final int maxLines;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        TextSpan(text: hit.before),
        TextSpan(text: hit.text, style: searchHighlightTextStyle),
        TextSpan(text: hit.after),
      ],
    ),
    maxLines: maxLines,
    overflow: TextOverflow.ellipsis,
    style: Theme.of(context).textTheme.bodyMedium,
  );
}

class _MatchPainter extends CustomPainter {
  _MatchPainter(this.unit, this.hit);
  final SearchUnit unit;
  final SearchOccurrence hit;
  @override
  void paint(Canvas canvas, Size size) {
    if (unit.notebook == null || unit.sheet == null) return;
    final ratio = notebookDisplayRatio(unit.notebook!, unit.sheet!);
    final fitted = applyBoxFit(BoxFit.contain, Size(ratio * 100, 100), size);
    final rect = Alignment.center.inscribe(
      fitted.destination,
      Offset.zero & size,
    );
    _paintBounds(canvas, rect, searchOccurrenceBounds(unit, hit));
  }

  @override
  bool shouldRepaint(covariant _MatchPainter old) =>
      old.unit != unit ||
      old.hit.source != hit.source ||
      old.hit.start != hit.start ||
      old.hit.end != hit.end;
}

void _paintBounds(Canvas canvas, Rect rect, List<Rect> bounds) {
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

/// Draws OCR bounds on an image or page in its displayed orientation.
class SearchRegionHighlight extends StatelessWidget {
  const SearchRegionHighlight({super.key, required this.bounds, this.child});
  final List<Rect> bounds;
  final Widget? child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: bounds.isEmpty ? null : _SearchRegionPainter(bounds),
    child: child,
  );
}

class _SearchRegionPainter extends CustomPainter {
  const _SearchRegionPainter(this.bounds);
  final List<Rect> bounds;

  @override
  void paint(Canvas canvas, Size size) =>
      _paintBounds(canvas, Offset.zero & size, bounds);

  @override
  bool shouldRepaint(covariant _SearchRegionPainter oldDelegate) =>
      oldDelegate.bounds != bounds;
}

class SearchHighlightedText extends StatelessWidget {
  const SearchHighlightedText(
    this.text,
    this.query, {
    super.key,
    this.maxLines = 3,
    this.bold = false,
    this.style,
  });
  final String text, query;
  final int maxLines;
  final bool bold;
  final TextStyle? style;
  @override
  Widget build(BuildContext context) {
    final Iterable<Match> matches =
        query.trim().isEmpty
            ? const <Match>[]
            : searchPattern(query).allMatches(text);
    return Text.rich(
      TextSpan(children: _highlightedSpans(text, matches)),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style:
          style ??
          Theme.of(context).textTheme.bodyMedium?.copyWith(
            fontWeight: bold ? FontWeight.w600 : FontWeight.normal,
          ),
    );
  }
}

class SearchHighlightEditingController extends TextEditingController {
  SearchHighlightEditingController({super.text});

  String _query = '';
  set searchQuery(String value) {
    if (_query == value) return;
    _query = value;
    notifyListeners();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final match =
        _query.trim().isEmpty ? null : searchPattern(_query).firstMatch(text);
    if (match == null || (withComposing && value.isComposingRangeValid)) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    return TextSpan(style: style, children: _highlightedSpans(text, [match]));
  }
}

List<TextSpan> _highlightedSpans(String text, Iterable<Match> matches) {
  final spans = <TextSpan>[];
  var start = 0;
  for (final match in matches) {
    spans.add(TextSpan(text: text.substring(start, match.start)));
    spans.add(TextSpan(text: match.group(0), style: searchHighlightTextStyle));
    start = match.end;
  }
  spans.add(TextSpan(text: text.substring(start)));
  return spans;
}

const searchHighlightTextStyle = TextStyle(
  backgroundColor: AppColors.searchHighlight,
  color: AppColors.textOnSearchHighlight,
);
