import 'package:flutter/material.dart';
import 'dart:ui' as ui;
import '../../services/notebook_pdf_cache.dart';

import '../../data/notebook_model.dart';
import '../../data/notebook_page_model.dart';
import 'notebook_view_transform.dart';

class NotebookBackground extends StatelessWidget {
  const NotebookBackground({
    super.key,
    required this.notebook,
    required this.page,
  });

  final Notebook notebook;
  final NotebookPage page;

  @override
  Widget build(BuildContext context) {
    if (page.backgroundType == NotebookBackgroundType.pdf) {
      final localPath = notebook.localPdfPath;
      if (localPath == null) {
        return const ColoredBox(
          color: Colors.white,
          child: Center(child: Text('PDF is not cached on this device yet.')),
        );
      }
      return NotebookPdfBackground(
        path: localPath,
        pageNumber: page.pdfPageNumber!,
      );
    }

    return CustomPaint(
      painter: PaperTemplatePainter(page.paperTemplate ?? PaperTemplate.blank),
      child: const SizedBox.expand(),
    );
  }
}

class NotebookPdfBackground extends StatefulWidget {
  const NotebookPdfBackground({
    super.key,
    required this.path,
    required this.pageNumber,
    this.cache,
  });
  final String path;
  final int pageNumber;
  final NotebookPdfCache? cache;
  @override
  State<NotebookPdfBackground> createState() => _NotebookPdfBackgroundState();
}

class _NotebookPdfBackgroundState extends State<NotebookPdfBackground> {
  NotebookPdfKey? _key;
  ui.Image? _image;
  Object? _error;
  int _request = 0;

  void _load(int width) {
    final key = (path: widget.path, page: widget.pageNumber, width: width);
    if (_key == key) return;
    if (_key?.path != key.path || _key?.page != key.page) {
      _image?.dispose();
      _image = null;
    }
    _key = key;
    _error = null;
    final request = ++_request;
    final cache = widget.cache ?? NotebookPdfCache.shared;
    final cached = cache.peek(key);
    if (cached != null) {
      _image?.dispose();
      _image = cached;
      return;
    }
    cache
        .page(key)
        .then(
          (image) {
            if (!mounted || request != _request) {
              image.dispose();
              return;
            }
            setState(() {
              _image?.dispose();
              _image = image;
            });
          },
          onError: (Object error) {
            if (mounted && request == _request) setState(() => _error = error);
          },
        );
  }

  @override
  void dispose() {
    _request++;
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      _load(
        NotebookPdfCache.renderWidth(
          constraints.maxWidth * MediaQuery.devicePixelRatioOf(context),
        ),
      );
      return RepaintBoundary(
        child: ColoredBox(
          color: Colors.white,
          child:
              _image != null
                  ? RawImage(
                    image: _image,
                    fit: BoxFit.fill,
                    filterQuality: FilterQuality.medium,
                  )
                  : Center(
                    child:
                        _error == null
                            ? const CircularProgressIndicator()
                            : TextButton.icon(
                              onPressed: () => setState(() => _key = null),
                              icon: const Icon(Icons.refresh),
                              label: const Text('Could not load PDF. Retry'),
                            ),
                  ),
        ),
      );
    },
  );
}

class PaperTemplatePainter extends CustomPainter {
  const PaperTemplatePainter(this.template);

  final PaperTemplate template;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    if (template == PaperTemplate.blank) return;

    final paperScale = size.width / notebookReferenceWidth;
    if (paperScale <= 0) return;

    final paint =
        Paint()
          ..color = const Color(0xFFD8DEE8)
          ..strokeWidth = 1;
    switch (template) {
      case PaperTemplate.blank:
        return;
      case PaperTemplate.dotted:
        final spacing = 22.0 * paperScale;
        for (var x = spacing; x < size.width; x += spacing) {
          for (var y = spacing; y < size.height; y += spacing) {
            canvas.drawCircle(Offset(x, y), 1.15 * paperScale, paint);
          }
        }
      case PaperTemplate.squared:
        final spacing = 24.0 * paperScale;
        for (var x = spacing; x < size.width; x += spacing) {
          canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
        }
        for (var y = spacing; y < size.height; y += spacing) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
        }
      case PaperTemplate.ruledNarrow:
        _drawRuled(canvas, size, paint, 22 * paperScale);
      case PaperTemplate.ruledWide:
        _drawRuled(canvas, size, paint, 34 * paperScale);
    }
  }

  void _drawRuled(Canvas canvas, Size size, Paint paint, double spacing) {
    for (var y = spacing; y < size.height; y += spacing) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
    canvas.drawLine(
      Offset(size.width * .08, 0),
      Offset(size.width * .08, size.height),
      Paint()
        ..color = const Color(0xFFE8B6BD)
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(covariant PaperTemplatePainter oldDelegate) =>
      oldDelegate.template != template;
}
