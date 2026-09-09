import 'dart:ui' as ui;
import 'dart:math' as math;
import 'package:pdfrx/pdfrx.dart';

typedef NotebookPdfRender =
    Future<ui.Image> Function(String path, int page, int width);
typedef NotebookPdfKey = ({String path, int page, int width});

/// Annotation state never participates in a background cache key. Each consumer
/// owns a clone; eviction can release the cache's handle without blanking a page.
class NotebookPdfCache {
  NotebookPdfCache({
    NotebookPdfRender? render,
    this.maximumBytes = 48 * 1024 * 1024,
  }) : _renderOverride = render;
  static final shared = NotebookPdfCache();
  final NotebookPdfRender? _renderOverride;
  final int maximumBytes;
  final _images = <NotebookPdfKey, ui.Image>{};
  final _pending = <NotebookPdfKey, _PendingPage>{};
  final _documents = <String, _DocumentEntry>{};
  int _bytes = 0;

  static int renderWidth(double width) =>
      ((width.clamp(256, 2048) / 256).ceil() * 256);

  ui.Image? peek(NotebookPdfKey key) {
    final image = _images.remove(key);
    if (image == null) return null;
    _images[key] = image;
    return image.clone();
  }

  Future<ui.Image> page(NotebookPdfKey key) async {
    final hit = peek(key);
    if (hit != null) return hit;
    // Keep the pending master alive until every waiter has cloned it, even if
    // another render evicts its cache entry before a continuation executes.
    final pending = _pending.putIfAbsent(
      key,
      () => _PendingPage(() async {
        final image =
            await (_renderOverride?.call(key.path, key.page, key.width) ??
                _render(key.path, key.page, key.width));
        _images[key] = image.clone();
        _bytes += image.width * image.height * 4;
        while (_bytes > maximumBytes && _images.length > 1) {
          final oldest = _images.remove(_images.keys.first)!;
          _bytes -= oldest.width * oldest.height * 4;
          oldest.dispose();
        }
        return image;
      }()),
    );
    pending.consumers++;
    ui.Image? master;
    try {
      master = await pending.image;
      return master.clone();
    } finally {
      if (--pending.consumers == 0) {
        if (identical(_pending[key], pending)) _pending.remove(key);
        master?.dispose();
      }
    }
  }

  Future<T> withDocument<T>(
    String path,
    Future<T> Function(PdfDocument) action,
  ) async {
    final entry =
        _documents.remove(path) ??
        _DocumentEntry(() async {
          await pdfrxFlutterInitialize();
          return PdfDocument.openFile(path);
        }());
    _documents[path] = entry;
    entry.users++;
    try {
      return await action(await entry.document);
    } catch (_) {
      if (entry.users == 1) {
        _documents.remove(path);
        try {
          await (await entry.document).dispose();
        } catch (_) {}
      }
      rethrow;
    } finally {
      entry.users--;
      while (_documents.length > 2) {
        final idle =
            _documents.entries.where((e) => e.value.users == 0).firstOrNull;
        if (idle == null) break;
        _documents.remove(idle.key);
        try {
          await (await idle.value.document).dispose();
        } catch (_) {}
      }
    }
  }

  Future<ui.Image> _render(String path, int pageNumber, int width) =>
      withDocument(path, (document) async {
        if (pageNumber < 1 || pageNumber > document.pages.length) {
          throw StateError('PDF page $pageNumber is unavailable.');
        }
        final page = document.pages[pageNumber - 1];
        if (page.width <= 0 || page.height <= 0) {
          throw StateError('PDF page has invalid dimensions.');
        }
        final height = width * page.height / page.width;
        final scale = math.min(1.0, 4096 / math.max(width, height));
        final pixels = await page.render(
          fullWidth: math.max(1, width * scale).toDouble(),
          fullHeight: math.max(1, height * scale).toDouble(),
        );
        if (pixels == null) throw StateError('PDF page could not be rendered.');
        try {
          return await pixels.createImage();
        } finally {
          pixels.dispose();
        }
      });

  Future<String> pageText(String path, int pageNumber) => withDocument(
    path,
    (document) async =>
        (await document.pages[pageNumber - 1].loadText())?.fullText ?? '',
  );

  /// Call only after consumers have finished their requests.
  Future<void> clear() async {
    await Future.wait(
      _pending.values.map((f) async {
        try {
          await f.image;
        } catch (_) {}
      }),
    );
    for (final image in _images.values) {
      image.dispose();
    }
    _images.clear();
    _bytes = 0;
    for (final entry in _documents.values) {
      try {
        await (await entry.document).dispose();
      } catch (_) {}
    }
    _documents.clear();
  }
}

class _PendingPage {
  _PendingPage(this.image);
  final Future<ui.Image> image;
  int consumers = 0;
}

class _DocumentEntry {
  _DocumentEntry(this.document);
  final Future<PdfDocument> document;
  int users = 0;
}
