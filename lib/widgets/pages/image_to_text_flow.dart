import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../config/ocr_config.dart';
import '../../services/glasses_capture_service.dart';
import '../../services/ocr_text_service.dart';
import 'glasses_capture_screen.dart';
import 'ocr_region_editor.dart';
import 'ocr_review_screen.dart';

enum _InputSource { camera, gallery, glasses }

typedef OcrServiceFactory = JMOcrTextService Function(OcrLanguage language);

/// Shared image -> crop -> recognition -> review workflow for every editor.
/// Editors only decide how to insert the accepted result.
class ImageToTextFlow {
  ImageToTextFlow({
    OcrServiceFactory? createService,
    ImagePicker? picker,
    GlassesCaptureSource? glasses,
  }) : _createService = createService ?? _mlKit,
       _picker = picker ?? ImagePicker(),
       _glasses = glasses ?? MockGlassesCaptureSource();
  final OcrServiceFactory _createService;
  final ImagePicker _picker;
  final GlassesCaptureSource _glasses;
  OcrLanguage _language = OcrLanguage.english;
  static JMOcrTextService _mlKit(OcrLanguage language) =>
      GoogleMlKitOcrTextService(language: language);

  Future<List<dynamic>?> run(
    BuildContext context, {
    ImageSource? source,
    String? imagePath,
    bool canvasText = false,
  }) async {
    GlassesCapture? capture;
    try {
      if (imagePath == null) {
        if (source == null) {
          final choice = await showModalBottomSheet<_InputSource>(
            context: context,
            showDragHandle: true,
            builder:
                (sheetContext) => SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Image to text',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 12),
                        ListTile(
                          leading: const Icon(Icons.document_scanner_outlined),
                          title: const Text('Scan with camera'),
                          onTap:
                              () => Navigator.pop(
                                sheetContext,
                                _InputSource.camera,
                              ),
                        ),
                        ListTile(
                          leading: const Icon(Icons.photo_library_outlined),
                          title: const Text('Choose existing image'),
                          onTap:
                              () => Navigator.pop(
                                sheetContext,
                                _InputSource.gallery,
                              ),
                        ),
                        if (kDebugMode &&
                            defaultTargetPlatform == TargetPlatform.android)
                          ListTile(
                            leading: const FaIcon(
                              FontAwesomeIcons.glasses,
                              size: 22,
                            ),
                            title: const Text('Glasses capture'),
                            subtitle: const Text('Simulated photo input'),
                            onTap:
                                () => Navigator.pop(
                                  sheetContext,
                                  _InputSource.glasses,
                                ),
                          ),
                      ],
                    ),
                  ),
                ),
          );
          if (choice == null || !context.mounted) return null;
          if (choice == _InputSource.glasses) {
            final route = MaterialPageRoute<GlassesCapture>(
              builder: (_) => GlassesCaptureScreen(service: _glasses),
            );
            capture = await Navigator.of(context).push(route);
            await route.completed;
            if (capture == null || !context.mounted) return null;
            imagePath = capture.path;
          } else {
            source =
                choice == _InputSource.camera
                    ? ImageSource.camera
                    : ImageSource.gallery;
          }
        }
        if (imagePath == null) {
          if (source == null || !context.mounted) return null;
          if (source == ImageSource.camera) {
            final permission = await Permission.camera.request();
            if (!context.mounted) return null;
            if (!permission.isGranted) {
              _message(
                context,
                permission.isPermanentlyDenied
                    ? 'Enable camera access in system settings to scan text'
                    : 'Camera access is needed to scan text; you can choose an existing image instead',
              );
              return null;
            }
          }
          final picked = await _picker.pickImage(
            source: source,
            maxWidth: 2400,
            maxHeight: 2400,
            imageQuality: 92,
          );
          imagePath = picked?.path;
        }
      }
      if (imagePath == null || !context.mounted) return null;
      final crop = await selectOcrRegion(
        context,
        imagePath,
        language: _language,
        onLanguageChanged: (value) => _language = value,
      );
      if (crop == null) return null;
      final String text;
      try {
        if (!context.mounted) return null;
        text = await _createService(_language).recognizeImage(crop.path);
      } finally {
        // selectOcrRegion returns a separately owned temporary directory.
        // Never delete the original camera/gallery/imported source.
        await crop.parent.delete(recursive: true);
      }
      if (!context.mounted) return null;
      if (text.trim().isEmpty) {
        _message(
          context,
          'No readable text found; try a clearer image or adjust the selected area',
        );
        return null;
      }
      final route = MaterialPageRoute<List<dynamic>>(
        builder:
            (_) => OcrReviewScreen(
              text: text,
              sourceImagePath: imagePath,
              allowFormatting: !canvasText,
              actionLabel:
                  canvasText ? 'Add text box' : 'Add below existing content',
            ),
      );
      final result = await Navigator.of(context).push(route);
      await route.completed;
      return context.mounted ? result : null;
    } finally {
      await capture?.dispose();
    }
  }

  void _message(BuildContext context, String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}
