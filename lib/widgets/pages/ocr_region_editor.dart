import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as file_path;
import '../../config/ocr_config.dart';
import '../../services/ocr_image_file.dart';
import 'ocr_crop_frame.dart';
import 'ocr_language_sheet.dart';

/// Returns a separately owned temporary image. Full images keep their encoding;
/// adjusted regions become PNGs. The caller owns cleanup after recognition.
Future<File?> selectOcrRegion(
  BuildContext context,
  String path, {
  OcrLanguage language = OcrLanguage.english,
  ValueChanged<OcrLanguage>? onLanguageChanged,
  VoidCallback? onRetakeRequested,
  bool addToBatch = false,
}) async {
  if (!context.mounted) return null;
  // Enter the crop route before decoding, so returning from the camera cannot
  // expose its old connection screen or the editor while the image opens.
  final route = MaterialPageRoute<Rect>(
    builder:
        (_) => _OcrRegionPage(
          path: path,
          language: language,
          onLanguageChanged: onLanguageChanged,
          onRetakeRequested: onRetakeRequested,
          addToBatch: addToBatch,
        ),
  );
  final region = await Navigator.of(context).push<Rect>(route);
  await route.completed;
  if (region == null || !context.mounted) return null;
  final extension = file_path.extension(path).toLowerCase();
  if (region == const Rect.fromLTWH(0, 0, 1, 1) &&
      const ['.png', '.jpg', '.jpeg'].contains(extension)) {
    // The crop UI still decodes the preview, but an unchanged image needs
    // neither a second GPU render nor PNG encoding. Keep a separately owned
    // temporary copy: caller cleanup must never delete the source directory.
    return await _writeOcrFile((output) async {
      await File(path).copy(output.path);
    }, extension: extension);
  }
  final image = await decodeOcrFile(path);
  try {
    final source = Rect.fromLTRB(
      region.left * image.width,
      region.top * image.height,
      region.right * image.width,
      region.bottom * image.height,
    );
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawImageRect(
      image,
      source,
      Rect.fromLTWH(0, 0, source.width, source.height),
      Paint(),
    );
    final picture = recorder.endRecording();
    final ui.Image cropped;
    try {
      cropped = await picture.toImage(
        source.width.ceil().clamp(1, image.width),
        source.height.ceil().clamp(1, image.height),
      );
    } finally {
      picture.dispose();
    }
    try {
      final png = await cropped.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) {
        throw StateError('Could not encode the selected image area');
      }
      return await _writeOcrFile((output) async {
        await output.writeAsBytes(
          png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
        );
      });
    } finally {
      cropped.dispose();
    }
  } finally {
    image.dispose();
  }
}

class _OcrRegionPage extends StatefulWidget {
  const _OcrRegionPage({
    required this.path,
    required this.language,
    this.onLanguageChanged,
    this.onRetakeRequested,
    required this.addToBatch,
  });
  final String path;
  final OcrLanguage language;
  final ValueChanged<OcrLanguage>? onLanguageChanged;
  final VoidCallback? onRetakeRequested;
  final bool addToBatch;
  @override
  State<_OcrRegionPage> createState() => _OcrRegionPageState();
}

class _OcrRegionPageState extends State<_OcrRegionPage> {
  ui.Image? _image;
  bool _failed = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final image = await decodeOcrFile(widget.path, longestEdge: 1600);
      if (!mounted) {
        image.dispose();
        return;
      }
      setState(() => _image = image);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image != null) {
      return OcrRegionEditor(
        image: image,
        language: widget.language,
        onLanguageChanged: widget.onLanguageChanged,
        onRetakeRequested: widget.onRetakeRequested,
        addToBatch: widget.addToBatch,
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Select text region')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child:
              _failed
                  ? const Text(
                    'Could not open this image; go back and try another photo',
                  )
                  : const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(strokeWidth: 2),
                      SizedBox(height: 16),
                      Text('Opening your photo'),
                    ],
                  ),
        ),
      ),
    );
  }
}

Future<File> _writeOcrFile(
  Future<void> Function(File) write, {
  String extension = '.png',
}) async {
  final directory = await (await getTemporaryDirectory()).createTemp('jm-ocr-');
  try {
    final output = File('${directory.path}/region$extension');
    await write(output);
    return output;
  } catch (_) {
    await directory.delete(recursive: true);
    rethrow;
  }
}

class OcrRegionEditor extends StatefulWidget {
  const OcrRegionEditor({
    super.key,
    required this.image,
    this.language = OcrLanguage.english,
    this.onLanguageChanged,
    this.onRetakeRequested,
    this.addToBatch = false,
  });
  final ui.Image image;
  final OcrLanguage language;
  final ValueChanged<OcrLanguage>? onLanguageChanged;
  final VoidCallback? onRetakeRequested;
  final bool addToBatch;
  @override
  State<OcrRegionEditor> createState() => OcrRegionEditorState();
}

class OcrRegionEditorState extends State<OcrRegionEditor> {
  final _region = ValueNotifier(const Rect.fromLTWH(0, 0, 1, 1));
  Rect get region => _region.value;
  late OcrLanguage language = widget.language;
  bool choosingLanguage = false;
  bool _retaking = false;
  bool _confirmingExit = false;
  bool _allowExit = false;

  Future<void> _requestExit() async {
    if (_confirmingExit || !mounted) return;
    _confirmingExit = true;
    final discard = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(
              widget.addToBatch ? 'Discard this photo?' : 'Discard this scan?',
            ),
            content: Text(
              widget.addToBatch
                  ? 'Your other images will stay in the batch'
                  : 'Your note will stay unchanged',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Keep cropping'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(
                  widget.addToBatch ? 'Discard photo' : 'Discard scan',
                ),
              ),
            ],
          ),
    );
    _confirmingExit = false;
    if (discard == true && mounted) {
      setState(() => _allowExit = true);
      Navigator.of(context).pop<Rect>();
    }
  }

  @override
  void dispose() {
    _region.dispose();
    super.dispose();
  }

  Future<void> chooseLanguage() async {
    if (choosingLanguage) return;
    setState(() => choosingLanguage = true);
    final selected = await showOcrLanguageSheet(context, language);
    if (!mounted) return;
    setState(() {
      choosingLanguage = false;
      if (selected != null) language = selected;
    });
    if (selected != null) widget.onLanguageChanged?.call(selected);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final motion =
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180);
    return PopScope<Rect>(
      canPop: _allowExit,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _requestExit();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: _requestExit),
          title: const Text('Select text region'),
          actions: [
            if (widget.onRetakeRequested != null)
              IconButton(
                tooltip: 'Retake photo',
                icon: const Icon(Icons.camera_alt_outlined),
                onPressed: () {
                  if (_retaking || ModalRoute.of(context)?.isCurrent != true) {
                    return;
                  }
                  _retaking = true;
                  widget.onRetakeRequested!();
                  Navigator.of(context).pop<Rect>();
                },
              ),
            IconButton(
              tooltip: 'Use full image',
              icon: const Icon(Icons.restart_alt_rounded),
              onPressed: () => _region.value = const Rect.fromLTWH(0, 0, 1, 1),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Drag corners to resize · Drag inside to move',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    if (widget.onLanguageChanged != null) ...[
                      const SizedBox(height: 16),
                      Material(
                        color: colors.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(16),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          key: const ValueKey('ocr_language_picker'),
                          onTap: chooseLanguage,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 13,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.translate_rounded,
                                  color: colors.primary,
                                  size: 22,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Text language',
                                        style: Theme.of(
                                          context,
                                        ).textTheme.labelMedium?.copyWith(
                                          color: colors.onSurfaceVariant,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      AnimatedSwitcher(
                                        duration: motion,
                                        child: Align(
                                          key: ValueKey(language),
                                          alignment: Alignment.centerLeft,
                                          child: Text(
                                            language.label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(
                                              context,
                                            ).textTheme.bodyLarge?.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                AnimatedRotation(
                                  turns: choosingLanguage ? .5 : 0,
                                  duration: motion,
                                  child: const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(28, 8, 28, 8),
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: widget.image.width / widget.image.height,
                      child: RepaintBoundary(
                        child: ValueListenableBuilder<Rect>(
                          valueListenable: _region,
                          builder:
                              (context, region, _) => OcrCropFrame(
                                image: widget.image,
                                region: region,
                                onChanged: (value) => _region.value = value,
                              ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      widget.addToBatch
                          ? 'Frame the text you want in your study notes'
                          : 'Edit before adding to your note',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 16,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      // The frame enforces a minimum crop size during gestures.
                      onPressed: () => Navigator.pop(context, region),
                      icon: const Icon(Icons.arrow_forward_rounded, size: 20),
                      label: Text(
                        widget.addToBatch ? 'Add photo' : 'Extract text',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
