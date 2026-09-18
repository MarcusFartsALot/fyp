import 'dart:io';
import 'package:flutter/services.dart';

/// Safe, actionable descriptions. Native messages may contain local paths or
/// document text, so they never go directly into the UI or logs.
enum SearchIssue {
  appUpdate,
  modelDownload,
  missingAsset,
  unreadableImage,
  unsupportedContent,
  unsupportedPlatform,
  handwriting,
  imageText,
  preview,
  cache,
  unknown;

  String get message => switch (this) {
    appUpdate =>
      'Handwriting or image search is unavailable in this app build. Install the updated app and reopen it.',
    modelDownload =>
      'The handwriting language download did not finish. Check your internet connection, then retry.',
    missingAsset =>
      'An image or PDF is not saved on this phone. Open this note to download it, then retry.',
    unreadableImage =>
      'An image could not be read. Open the note and check or replace that image.',
    unsupportedContent =>
      'This page contains content this app version cannot read. Update the app or review the page.',
    unsupportedPlatform =>
      'Handwriting and image recognition are available on Android and iOS.',
    handwriting =>
      'Handwriting could not be read on this page. Open the note to check it, then retry.',
    imageText =>
      'Text recognition could not finish for an image or PDF on this page. Open the note to check it, then retry.',
    preview =>
      'The page preview could not be created. Text already read from the page is still searchable.',
    cache =>
      'Search results could not be saved on this phone. Check available storage, then retry.',
    unknown =>
      'Some content could not be read. Open the note to check it, then retry.',
  };

  bool get canRetry =>
      this != appUpdate &&
      this != unsupportedContent &&
      this != unsupportedPlatform &&
      this != unreadableImage;
}

SearchIssue classifySearchError(Object error, SearchIssue fallback) {
  if (error is MissingPluginException ||
      error is PlatformException &&
          {
            'missing_plugin',
            'unimplemented',
            'channel-error',
          }.contains(error.code)) {
    return SearchIssue.appUpdate;
  }
  if (error is FileSystemException) {
    return error.osError?.errorCode == 2
        ? SearchIssue.missingAsset
        : SearchIssue.unreadableImage;
  }
  // These are messages owned by NotebookExportService, not displayed raw.
  if (error is StateError) {
    if (error.message.contains('unsupported annotation')) {
      return SearchIssue.unsupportedContent;
    }
    if (error.message.contains('not cached') ||
        error.message.contains('Download the PDF')) {
      return SearchIssue.missingAsset;
    }
  }
  return fallback;
}
