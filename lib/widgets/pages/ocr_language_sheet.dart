import 'package:flutter/material.dart';
import '../../config/ocr_config.dart';

String ocrLanguageDescription(OcrLanguage value) => switch (value) {
  OcrLanguage.english => 'English text and numbers',
  OcrLanguage.malay => 'Bahasa Melayu and numbers',
  OcrLanguage.chinese => 'Simplified or Traditional Chinese',
  OcrLanguage.mixed => 'Chinese, English and Malay on the same page',
};

Future<OcrLanguage?> showOcrLanguageSheet(
  BuildContext context,
  OcrLanguage selected,
) {
  final reducedMotion = MediaQuery.disableAnimationsOf(context);
  return showModalBottomSheet<OcrLanguage>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    clipBehavior: Clip.antiAlias,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    sheetAnimationStyle: AnimationStyle(
      duration:
          reducedMotion ? Duration.zero : const Duration(milliseconds: 260),
      reverseDuration:
          reducedMotion ? Duration.zero : const Duration(milliseconds: 200),
    ),
    builder:
        (context) => ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .8,
          ),
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              20,
              0,
              20,
              20 + MediaQuery.paddingOf(context).bottom,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Text language',
                  key: const ValueKey('ocr_language_sheet_title'),
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(
                  'Choose Mixed languages for a multilingual page.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 20),
                for (final language in availableOcrLanguages)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      color:
                          language == selected
                              ? Theme.of(context).colorScheme.primaryContainer
                              : Theme.of(
                                context,
                              ).colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(16),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        selected: language == selected,
                        selectedColor:
                            Theme.of(context).colorScheme.onPrimaryContainer,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 5,
                        ),
                        title: Text(
                          language.label,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(ocrLanguageDescription(language)),
                        trailing: Icon(
                          language == selected
                              ? Icons.check_circle_rounded
                              : Icons.circle_outlined,
                          size: 22,
                        ),
                        onTap: () => Navigator.pop(context, language),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
  );
}
