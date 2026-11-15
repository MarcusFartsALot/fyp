import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart'
    as ocr;
import 'package:google_mlkit_digital_ink_recognition/google_mlkit_digital_ink_recognition.dart'
    as ink;
import 'package:path_provider/path_provider.dart';
import '../data/notebook_element.dart';
import '../data/notebook_page_model.dart';
import '../data/notebook_page_settings.dart';
import '../services/notebook_export_service.dart';
import 'search_models.dart';
import 'search_issue.dart';
import '../config/ocr_config.dart';

class RecognitionResult {
  const RecognitionResult(
    this.text, {
    this.preview,
    bool complete = true,
    this.issues = const [],
  }) : _complete = complete;
  final List<SearchText> text;
  final Uint8List? preview;
  final bool _complete;
  final List<SearchIssue> issues;
  bool get complete => _complete && issues.isEmpty;
}

/// Implement this contract for a future API recognizer. Return normalized page
/// bounds; keep credentials and network transport outside the search UI/index.
abstract interface class SearchRecognizer {
  String get version;
  Future<RecognitionResult> recognize(SearchUnit unit);
}

class MlKitSearchRecognizer implements SearchRecognizer {
  @override
  String get version => 'mlkit-${appOcrScript.name}-ink-en-v3';
  Future<bool>? _modelReady;
  Future<bool> _prepareInk() =>
      _modelReady ??=
          (() async {
            final manager = ink.DigitalInkRecognizerModelManager();
            if (await manager
                .isModelDownloaded('en')
                .timeout(const Duration(seconds: 15))) {
              return true;
            }
            return manager
                .downloadModel('en', isWifiRequired: false)
                .timeout(const Duration(seconds: 90));
          })();

  @override
  Future<RecognitionResult> recognize(SearchUnit unit) async {
    final output = <SearchText>[];
    Uint8List? preview;
    final issues = <SearchIssue>{};
    final mobile =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    final sheet = unit.sheet;
    if (sheet != null) {
      // A page render includes its PDF background, image attachments and ink.
      Uint8List? png;
      try {
        png = await NotebookExportService().renderPage(
          unit.notebook!,
          sheet,
          targetWidth: 1400,
        );
        preview = await _thumbnail(png);
      } catch (error) {
        issues.add(classifySearchError(error, SearchIssue.preview));
      }
      final hasVisualText =
          sheet.backgroundType == NotebookBackgroundType.pdf ||
          sheet.elements.any((e) => e is ImageElement || e is StrokeElement);
      if (hasVisualText && png != null && mobile) {
        try {
          output.addAll(
            await _recognizePng(png).timeout(const Duration(seconds: 45)),
          );
        } catch (error) {
          issues.add(classifySearchError(error, SearchIssue.imageText));
        }
      } else if (hasVisualText && !mobile) {
        issues.add(SearchIssue.unsupportedPlatform);
      }
      final strokes =
          sheet.elements
              .whereType<StrokeElement>()
              .where(
                (s) =>
                    s.tool == NotebookTool.pen || s.tool == NotebookTool.pencil,
              )
              .toList();
      if (strokes.isNotEmpty && mobile) {
        var ready = false;
        try {
          ready = await _prepareInk();
          if (!ready) issues.add(SearchIssue.modelDownload);
        } catch (error) {
          issues.add(classifySearchError(error, SearchIssue.modelDownload));
        }
        if (ready) {
          try {
            output.addAll(
              await _recognizeInk(
                strokes,
                unit,
              ).timeout(const Duration(seconds: 45)),
            );
          } catch (error) {
            issues.add(classifySearchError(error, SearchIssue.handwriting));
          }
        }
      }
    } else {
      for (final (index, path) in unit.imagePaths.indexed) {
        try {
          if (!mobile) {
            issues.add(SearchIssue.unsupportedPlatform);
            continue;
          }
          if (path.startsWith('http') || path.startsWith('data:')) {
            issues.add(
              path.startsWith('http')
                  ? SearchIssue.missingAsset
                  : SearchIssue.unsupportedContent,
            );
            continue;
          }
          final local =
              path.startsWith('file:') ? Uri.parse(path).toFilePath() : path;
          final spans = await _recognizeFile(
            local,
          ).timeout(const Duration(seconds: 45));
          output.addAll(
            spans.map(
              (t) => SearchText(
                t.text,
                bounds: t.bounds,
                kind: SearchTextKind.image,
                imageIndex: index,
              ),
            ),
          );
        } catch (error) {
          issues.add(classifySearchError(error, SearchIssue.imageText));
        }
      }
    }
    return RecognitionResult(output, preview: preview, issues: issues.toList());
  }

  Future<Uint8List> _thumbnail(Uint8List png) async {
    final codec = await ui.instantiateImageCodec(png, targetWidth: 360);
    final image = (await codec.getNextFrame()).image;
    try {
      return (await image.toByteData(
        format: ui.ImageByteFormat.png,
      ))!.buffer.asUint8List();
    } finally {
      image.dispose();
      codec.dispose();
    }
  }

  Future<List<SearchText>> _recognizePng(Uint8List bytes) async {
    final root = await getTemporaryDirectory();
    final directory = await root.createTemp('jm-search-');
    try {
      final file = await File('${directory.path}/page.png').writeAsBytes(bytes);
      return await _recognizeFile(file.path);
    } finally {
      await directory.delete(recursive: true);
    }
  }

  Future<List<SearchText>> _recognizeFile(String path) async {
    final codec = await ui.instantiateImageCodec(
      await File(path).readAsBytes(),
    );
    final image = (await codec.getNextFrame()).image;
    final width = image.width.toDouble(), height = image.height.toDouble();
    image.dispose();
    codec.dispose();
    final recognizer = ocr.TextRecognizer(script: appOcrScript);
    try {
      final result = await recognizer.processImage(
        ocr.InputImage.fromFilePath(path),
      );
      return [
        for (final block in result.blocks)
          for (final line in block.lines)
            for (final word in line.elements)
              SearchText(
                word.text,
                kind: SearchTextKind.image,
                bounds: ui.Rect.fromLTWH(
                  word.boundingBox.left / width,
                  word.boundingBox.top / height,
                  word.boundingBox.width / width,
                  word.boundingBox.height / height,
                ),
              ),
        // Lines enable phrase searching; word results provide tighter highlights.
        for (final block in result.blocks)
          for (final line in block.lines)
            if (line.elements.length > 1)
              SearchText(
                line.text,
                kind: SearchTextKind.image,
                bounds: ui.Rect.fromLTWH(
                  line.boundingBox.left / width,
                  line.boundingBox.top / height,
                  line.boundingBox.width / width,
                  line.boundingBox.height / height,
                ),
              ),
      ];
    } finally {
      await recognizer.close().timeout(
        const Duration(seconds: 2),
        onTimeout: () {},
      );
    }
  }

  Future<List<SearchText>> _recognizeInk(
    List<StrokeElement> strokes,
    SearchUnit unit,
  ) async {
    final recognizer = ink.DigitalInkRecognizer(languageCode: 'en');
    final result = <SearchText>[];
    final ratio = notebookSceneRatio(unit.notebook!, unit.sheet!);
    try {
      for (final line in groupInkLines(strokes)) {
        final bounds = line
            .map(strokeBounds)
            .reduce((a, b) => a.expandToInclude(b));
        final data = ink.Ink();
        var time = 0;
        // Preserve drawing order inside a line. Older documents do not store
        // timestamps, so supply monotonic times without changing their geometry.
        data.strokes = [
          for (final stroke in line)
            ink.Stroke()
              ..points = [
                for (final point in stroke.points)
                  ink.StrokePoint(
                    x: point.x * 1000,
                    y: point.y * 1000 / ratio,
                    t: time++ * 10,
                  ),
              ],
        ];
        final candidates = await recognizer.recognize(data);
        if (candidates.isNotEmpty && candidates.first.text.trim().isNotEmpty) {
          result.add(
            SearchText(
              candidates.first.text.trim(),
              kind: SearchTextKind.handwriting,
              bounds: rotateSearchRect(
                bounds.inflate(.006),
                NotebookPageSettings.of(unit.sheet!.elements).quarterTurns,
              ),
            ),
          );
        }
      }
    } finally {
      // The 0.14.2 Android handler releases the native recognizer but doesn't
      // acknowledge CLOSE. Waiting for that reply would stall every ink page.
      await recognizer.close().timeout(
        const Duration(milliseconds: 250),
        onTimeout: () {},
      );
    }
    return result;
  }
}

ui.Rect strokeBounds(StrokeElement stroke) {
  if (stroke.points.isEmpty) return ui.Rect.zero;
  return ui.Rect.fromLTRB(
    stroke.points.map((p) => p.x).reduce(math.min),
    stroke.points.map((p) => p.y).reduce(math.min),
    stroke.points.map((p) => p.x).reduce(math.max),
    stroke.points.map((p) => p.y).reduce(math.max),
  );
}

List<List<StrokeElement>> groupInkLines(List<StrokeElement> strokes) {
  final lines = <List<StrokeElement>>[];
  for (final stroke in [...strokes]
    ..sort((a, b) => a.zIndex.compareTo(b.zIndex))) {
    if (stroke.points.isEmpty) continue;
    final bounds = strokeBounds(stroke);
    var found = false;
    for (final line in lines) {
      final area = line
          .map(strokeBounds)
          .reduce((a, b) => a.expandToInclude(b));
      final tolerance = math.max(
        .012,
        math.min(area.height, bounds.height) * .5,
      );
      if (bounds.center.dy >= area.top - tolerance &&
          bounds.center.dy <= area.bottom + tolerance) {
        line.add(stroke);
        found = true;
        break;
      }
    }
    if (!found) lines.add([stroke]);
  }
  lines.sort(
    (a, b) => strokeBounds(a.first).top.compareTo(strokeBounds(b.first).top),
  );
  return lines;
}
