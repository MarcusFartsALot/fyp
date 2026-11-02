// Standalone, in-memory smoke check. Build with GLASSESCAPTUREHARNESS=true and
// install with adb install -r; never use flutter test on a user's app package.
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/data/structured_ocr.dart';
import 'package:jm_notes/data/text_document_model.dart';
import 'package:jm_notes/providers/providers.dart';
import 'package:jm_notes/repositories/textdoc_repository.dart';
import 'package:jm_notes/screens/pages/textdoc/textdoc_editor_screen.dart';
import 'package:jm_notes/services/ocr_text_service.dart';
import 'package:jm_notes/services/glasses_capture_service.dart';
import 'package:jm_notes/theme/app_theme.dart';

class _CaptureRepository implements TextDocRepository {
  TextDocument document = TextDocument.empty(
    'glasses-sample',
    DateTime.utc(2026),
  );
  @override
  Future<TextDocument> getOrCreateTextDocument(String id) async => document;
  @override
  Future<void> updateTextDocument({
    required String pageId,
    required String userId,
    required List<dynamic> contentDelta,
    required String plainText,
  }) async {
    document = document.copyWith(
      contentDelta: contentDelta,
      plainText: plainText,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('This sample uses an in-memory document');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final repository = _CaptureRepository();
  runApp(
    ProviderScope(
      overrides: [textDocRepositoryProvider.overrideWithValue(repository)],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme,
        localizationsDelegates:
            quill.FlutterQuillLocalizations.localizationsDelegates,
        home: _CaptureSmoke(repository: repository),
      ),
    ),
  );
}

class _CaptureSmoke extends StatefulWidget {
  const _CaptureSmoke({required this.repository});
  final _CaptureRepository repository;
  @override
  State<_CaptureSmoke> createState() => _CaptureSmokeState();
}

class _CaptureSmokeState extends State<_CaptureSmoke> {
  String? error;
  bool ready = false;
  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    GlassesCapture? image;
    try {
      image = await MockGlassesCaptureSource().capture();
      debugPrint('GLASSES_CAPTURE_OK');
      final text = await const GoogleMlKitOcrTextService().recognizeImage(
        image.path,
      );
      if (text.trim().isEmpty) throw StateError('No sample text recognized');
      final delta = structuredOcrDocument(text).toDelta().toJson();
      widget.repository.document = widget.repository.document.copyWith(
        contentDelta: [
          {'insert': 'Existing notes\n'},
          ...delta,
        ],
        plainText: 'Existing notes\n$text',
      );
      debugPrint('GLASSES_CAPTURE_OCR_OK: $text');
      if (mounted) setState(() => ready = true);
    } catch (e) {
      debugPrint('GLASSES_CAPTURE_FAILED: $e');
      if (mounted) setState(() => error = '$e');
    } finally {
      await image?.dispose();
    }
  }

  @override
  Widget build(BuildContext context) =>
      ready
          ? TextDocEditorScreen(
            page: NotePage(
              id: 'glasses-sample',
              userId: 'sample-user',
              pageType: PageType.textdoc,
              pageTitle: 'Simulated glasses output',
              createdAt: DateTime.utc(2026),
              updatedAt: DateTime.utc(2026),
            ),
          )
          : Scaffold(
            appBar: AppBar(title: const Text('Meta mock capture → ML Kit')),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child:
                    error == null
                        ? const CircularProgressIndicator()
                        : SelectableText(error!),
              ),
            ),
          );
}
