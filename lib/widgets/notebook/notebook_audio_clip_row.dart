import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/notebook_audio_recording.dart';
import '../../theme/app_theme.dart';
import '../common/numbered_selection_row.dart';

String formatAudioClipDate(DateTime value) =>
    DateFormat('MMM d, yyyy').format(value.toLocal());

class NotebookAudioClipRow extends StatelessWidget {
  const NotebookAudioClipRow({
    super.key,
    required this.clip,
    required this.selecting,
    required this.checked,
    required this.onTap,
    this.preview,
    this.selectionPosition,
  });
  final NotebookAudioRecording clip;
  final bool selecting, checked;
  final VoidCallback? onTap;
  final Widget? preview;
  final int? selectionPosition;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme;
    final date = Text(
      formatAudioClipDate(clip.createdAt),
      style: Theme.of(context).textTheme.bodySmall,
    );
    if (selecting && selectionPosition != null) {
      return NumberedSelectionRow(
        key: ValueKey('notebook_audio_${clip.id}'),
        title: clip.title,
        position: selectionPosition!,
        onTap: onTap,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [date, if (preview != null) preview!],
        ),
      );
    }
    return Semantics(
      checked: selecting ? checked : null,
      child: InkWell(
        key: ValueKey('notebook_audio_${clip.id}'),
        splashFactory: selecting ? NoSplash.splashFactory : null,
        highlightColor: selecting ? Colors.transparent : null,
        overlayColor:
            selecting
                ? WidgetStateProperty.resolveWith(
                  (states) =>
                      states.contains(WidgetState.pressed)
                          ? Colors.transparent
                          : null,
                )
                : null,
        onTap: onTap,
        child: Column(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 68),
              child: Row(
                children: [
                  if (selecting)
                    Padding(
                      padding: const EdgeInsets.only(right: 18),
                      child: AnimatedContainer(
                        duration:
                            MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 140),
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color:
                              checked
                                  ? const Color(0xff368ad7)
                                  : Colors.transparent,
                          border: Border.all(
                            width: 2,
                            color:
                                checked
                                    ? const Color(0xff368ad7)
                                    : color.outline,
                          ),
                        ),
                        child:
                            checked
                                ? const Icon(
                                  Icons.check,
                                  color: Colors.white,
                                  size: 15,
                                )
                                : null,
                      ),
                    ),
                  Expanded(
                    child: Text(
                      clip.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  date,
                  if (preview != null) preview!,
                  if (!selecting)
                    const Padding(
                      padding: EdgeInsets.only(left: 6),
                      child: Icon(Icons.chevron_right_rounded, size: 20),
                    ),
                ],
              ),
            ),
            Divider(
              height: 1,
              indent: selecting ? 40 : 0,
              color: AppColors.borderOf(context),
            ),
          ],
        ),
      ),
    );
  }
}
