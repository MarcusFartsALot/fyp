import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../data/notebook_model.dart';
import '../../data/notebook_page_model.dart';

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
      return IgnorePointer(
        child: PdfDocumentViewBuilder.file(
          localPath,
          loadingBuilder: (_) => const ColoredBox(
            color: Colors.white,
            child: Center(child: CircularProgressIndicator()),
          ),
          errorBuilder: (_, error, __) => ColoredBox(
            color: Colors.white,
            child: Center(child: Text('Could not render PDF: $error')),
          ),
          builder: (context, document) => PdfPageView(
            document: document,
            pageNumber: page.pdfPageNumber!,
            backgroundColor: Colors.white,
          ),
        ),
      );
    }

    return CustomPaint(
      painter: PaperTemplatePainter(page.paperTemplate ?? PaperTemplate.blank),
      child: const SizedBox.expand(),
    );
  }
}

class PaperTemplatePainter extends CustomPainter {
  const PaperTemplatePainter(this.template);

  final PaperTemplate template;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    if (template == PaperTemplate.blank) return;

    final paint = Paint()
      ..color = const Color(0xFFD8DEE8)
      ..strokeWidth = 1;
    switch (template) {
      case PaperTemplate.blank:
        return;
      case PaperTemplate.dotted:
        const spacing = 22.0;
        for (var x = spacing; x < size.width; x += spacing) {
          for (var y = spacing; y < size.height; y += spacing) {
            canvas.drawCircle(Offset(x, y), 1.15, paint);
          }
        }
      case PaperTemplate.squared:
        const spacing = 24.0;
        for (var x = spacing; x < size.width; x += spacing) {
          canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
        }
        for (var y = spacing; y < size.height; y += spacing) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
        }
      case PaperTemplate.ruledNarrow:
        _drawRuled(canvas, size, paint, 22);
      case PaperTemplate.ruledWide:
        _drawRuled(canvas, size, paint, 34);
    }
  }

  void _drawRuled(Canvas canvas, Size size, Paint paint, double spacing) {
    for (var y = spacing; y < size.height; y += spacing) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant PaperTemplatePainter oldDelegate) =>
      oldDelegate.template != template;
}
