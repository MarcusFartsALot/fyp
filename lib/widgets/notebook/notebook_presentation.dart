import 'dart:typed_data';
import 'dart:async';
import 'package:flutter/material.dart';
import '../../data/notebook_model.dart';
import '../../data/notebook_page_model.dart';
import '../../services/notebook_export_service.dart';

class NotebookPresentation extends StatefulWidget {
  const NotebookPresentation({
    super.key,
    required this.notebook,
    required this.pages,
    required this.initialPage,
    required this.service,
    required this.fullPage,
    this.initialTransform,
  });
  final Notebook notebook;
  final List<NotebookPage> pages;
  final String initialPage;
  final NotebookExportService service;
  final bool fullPage;
  final Matrix4? initialTransform;
  @override
  State<NotebookPresentation> createState() => _NotebookPresentationState();
}

class _NotebookPresentationState extends State<NotebookPresentation> {
  Timer? _hideControls;
  bool _controlsVisible = true;
  @override
  void initState() {
    super.initState();
    _scheduleHide();
  }

  void _scheduleHide() {
    _hideControls?.cancel();
    _hideControls = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _controlsVisible = false);
    });
  }

  void _showControls() {
    if (!_controlsVisible) setState(() => _controlsVisible = true);
    _scheduleHide();
  }

  late int _index = widget.pages.indexWhere((p) => p.id == widget.initialPage);
  late Future<Uint8List> _image = _render();
  late final _view = TransformationController(
    widget.fullPage ? Matrix4.identity() : widget.initialTransform,
  );
  Future<Uint8List> _render() =>
      widget.service.renderPage(widget.notebook, widget.pages[_index]);
  void _change(int index) => setState(() {
    _index = index;
    _view.value = Matrix4.identity();
    _image = _render();
  });
  @override
  void dispose() {
    _hideControls?.cancel();
    _view.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    body: SafeArea(
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) => _showControls(),
        child: Stack(
          children: [
            Positioned.fill(
              child: FutureBuilder<Uint8List>(
                future: _image,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(
                      child: Text(
                        'Could not present this page: ${snapshot.error}',
                        style: const TextStyle(color: Colors.white),
                      ),
                    );
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final image = SizedBox.expand(
                    child: Image.memory(
                      snapshot.data!,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                    ),
                  );
                  return widget.fullPage
                      ? image
                      : InteractiveViewer(
                        transformationController: _view,
                        minScale: 1,
                        maxScale: 6,
                        child: image,
                      );
                },
              ),
            ),
            if (_controlsVisible)
              Positioned(
                left: 8,
                top: 8,
                child: IconButton.filled(
                  tooltip: 'Exit presentation',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ),
            if (_controlsVisible)
              Positioned(
                bottom: 8,
                left: 0,
                right: 0,
                child: Center(
                  child: Material(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(30),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          color: Colors.white,
                          tooltip: 'Previous page',
                          onPressed:
                              _index > 0 ? () => _change(_index - 1) : null,
                          icon: const Icon(Icons.chevron_left),
                        ),
                        Text(
                          '${_index + 1} / ${widget.pages.length}',
                          style: const TextStyle(color: Colors.white),
                        ),
                        IconButton(
                          color: Colors.white,
                          tooltip: 'Next page',
                          onPressed:
                              _index + 1 < widget.pages.length
                                  ? () => _change(_index + 1)
                                  : null,
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
