import '../common/jm_bottom_sheet.dart';
import 'glasses_recording_host.dart';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../config/ocr_config.dart';
import '../../services/glasses_capture_service.dart';
import '../../services/ocr_text_service.dart';
import 'glasses_capture_screen.dart';
import 'glasses_camera_launcher_screen.dart';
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
       _glasses = glasses ?? MetaGlassesCaptureSource();
  final OcrServiceFactory _createService;
  final ImagePicker _picker;
  final GlassesCaptureSource _glasses;
  OcrLanguage _language = OcrLanguage.english;
  bool _running = false;
  static JMOcrTextService _mlKit(OcrLanguage language) =>
      GoogleMlKitOcrTextService(language: language);

  Future<List<dynamic>?> run(
    BuildContext context, {
    ImageSource? source,
    String? imagePath,
    bool canvasText = false,
  }) async {
    if (_running) return null;
    _running = true;
    try {
      return await _run(
        context,
        source: source,
        imagePath: imagePath,
        canvasText: canvasText,
      );
    } finally {
      _running = false;
    }
  }

  Future<List<dynamic>?> _run(
    BuildContext context, {
    ImageSource? source,
    String? imagePath,
    bool canvasText = false,
  }) async {
    GlassesCapture? capture;
    File? crop;
    try {
      if (imagePath == null) {
        if (source == null) {
          final choice = await showJMBottomSheet<_InputSource>(
            context: context,
            isScrollControlled: true,
            showDragHandle: true,
            builder:
                (sheetContext) => SafeArea(
                  top: false,
                  child: SingleChildScrollView(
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
                            leading: const Icon(
                              Icons.document_scanner_outlined,
                            ),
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
                          if (!kIsWeb &&
                              defaultTargetPlatform == TargetPlatform.android)
                            ListTile(
                              leading: const FaIcon(
                                FontAwesomeIcons.glasses,
                                size: 22,
                              ),
                              title: const Text('Glasses capture'),
                              subtitle: const Text(
                                'Connect your glasses in Meta AI first',
                              ),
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
                ),
          );
          if (choice == null || !context.mounted) return null;
          if (choice == _InputSource.glasses) {
            capture = await _captureGlasses(context);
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
            maxWidth: source == ImageSource.gallery ? null : 2400,
            maxHeight: source == ImageSource.gallery ? null : 2400,
            imageQuality: source == ImageSource.gallery ? null : 92,
          );
          imagePath = picked?.path;
        }
      }
      if (imagePath == null || !context.mounted) return null;
      while (true) {
        var retake = false;
        if (imagePath == null || !context.mounted) return null;
        crop = await selectOcrRegion(
          context,
          imagePath,
          language: _language,
          onLanguageChanged: (value) => _language = value,
          onRetakeRequested: capture == null ? null : () => retake = true,
        );
        if (!retake) break;
        await capture?.dispose();
        capture = null;
        if (!context.mounted) return null;
        capture = await _captureGlasses(context);
        if (capture == null) return null;
        imagePath = capture.path;
      }
      if (crop == null || !context.mounted) return null;
      final cropPath = crop.path;
      final text = await _createService(_language).recognizeImage(cropPath);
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
              sourceImagePath: cropPath,
              allowFormatting: !canvasText,
              actionLabel:
                  canvasText ? 'Add text box' : 'Add below existing content',
            ),
      );
      final result = await Navigator.of(context).push(route);
      await route.completed;
      return context.mounted ? result : null;
    } finally {
      // Review shows the actual recognized region. Keep it until that route's
      // exit animation finishes, including its full-screen image viewer.
      try {
        if (crop != null) await crop.parent.delete(recursive: true);
      } finally {
        await capture?.dispose();
      }
    }
  }

  Future<GlassesCapture?> _captureGlasses(BuildContext context) async {
    if (_glasses case final MetaGlassesCaptureSource source) {
      final media = MediaQuery.of(context);
      final system = MediaQueryData.fromView(View.of(context)).textScaler;
      final dark = Theme.of(context).brightness == Brightness.dark;
      final textScale = media.textScaler.scale(14) / system.scale(14);
      final route = PageRouteBuilder<GlassesCapture>(
        opaque: false,
        transitionDuration: const Duration(milliseconds: 180),
        reverseTransitionDuration: Duration.zero,
        transitionsBuilder:
            (_, animation, __, child) =>
                FadeTransition(opacity: animation, child: child),
        pageBuilder:
            (_, __, ___) => GlassesCameraLauncherScreen(
              source: source,
              dark: dark,
              textScale: textScale,
            ),
      );
      return GlassesRecordingHost.withDevice(context, () async {
        if (!context.mounted) return null;
        final photo = await Navigator.of(context).push(route);
        await route.completed;
        return photo;
      });
    }
    final route = MaterialPageRoute<GlassesCapture>(
      builder: (_) => GlassesCaptureScreen(service: _glasses),
    );
    final photo = await Navigator.of(context).push(route);
    await route.completed;
    return photo;
  }

  void _message(BuildContext context, String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}
