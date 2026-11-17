import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart'
    show ImagePickerOptions;

const _gallery = ImageSource.gallery;
const _imageOptions = ImagePickerOptions(requestFullMetadata: false);
final _androidPicker = ImagePickerAndroid()..useAndroidPhotoPicker = true;

Future<XFile?> pickDocumentImage() =>
    Platform.isAndroid
        ? _androidPicker.getImageFromSource(
          source: _gallery,
          options: _imageOptions,
        )
        : ImagePicker().pickImage(source: _gallery, requestFullMetadata: false);

Future<void> checkDocumentImage(String path) async {
  final buffer = await ui.ImmutableBuffer.fromFilePath(path);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    descriptor.dispose();
  } finally {
    buffer.dispose();
  }
}

String? localDocumentMediaPath(Object? source) {
  if (source is! String || source.isEmpty) return null;
  final uri = Uri.tryParse(source);
  if (!source.startsWith('file:')) {
    final windowsPath =
        Platform.isWindows && RegExp(r'^[a-zA-Z]:[/\\]').hasMatch(source);
    return uri?.hasScheme == true && !windowsPath ? null : source;
  }
  try {
    return uri?.toFilePath(windows: Platform.isWindows);
  } on UnsupportedError {
    return null;
  }
}

/// Bound both dimensions without changing the original image on disk.
ImageProvider<Object> documentImage(String path, {int maxPixels = 1600}) =>
    ResizeImage(
      FileImage(File(path)),
      width: maxPixels,
      height: maxPixels,
      policy: ResizeImagePolicy.fit,
    );
