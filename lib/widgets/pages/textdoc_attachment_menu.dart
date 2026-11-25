import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../common/jm_surface_card.dart';

enum JMTextDocAttachmentAction {
  scanText,
  scanDocument,
  captureMedia,
  chooseMedia,
  recordAudio,
  attachFile,
}

/// The bordered six-action attachment menu shared by Text Document layouts.
class JMTextDocAttachmentMenu extends StatelessWidget {
  const JMTextDocAttachmentMenu({
    super.key,
    required this.onSelected,
  });

  final ValueChanged<JMTextDocAttachmentAction> onSelected;

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: JMSurfaceCard(
          color: AppColors.secondaryToolbarOf(context),
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _AttachmentMenuTile(
                key: const ValueKey('attachment_scan_text'),
                icon: Icons.document_scanner_outlined,
                label: 'Scan Text',
                onTap: () => onSelected(JMTextDocAttachmentAction.scanText),
              ),
              _AttachmentMenuTile(
                key: const ValueKey('attachment_scan_document'),
                icon: Icons.content_paste_search_outlined,
                label: 'Scan Document Using OCR',
                onTap: () => onSelected(JMTextDocAttachmentAction.scanDocument),
              ),
              _AttachmentMenuTile(
                key: const ValueKey('attachment_capture_media'),
                icon: Icons.photo_camera_outlined,
                label: 'Take Photo or Video',
                onTap: () => onSelected(JMTextDocAttachmentAction.captureMedia),
              ),
              _AttachmentMenuTile(
                key: const ValueKey('attachment_choose_media'),
                icon: Icons.photo_library_outlined,
                label: 'Choose Photo or Video',
                onTap: () => onSelected(JMTextDocAttachmentAction.chooseMedia),
              ),
              Divider(
                height: 1,
                indent: 70,
                endIndent: 16,
                color: AppColors.borderOf(context),
              ),
              _AttachmentMenuTile(
                key: const ValueKey('attachment_record_audio'),
                icon: Icons.graphic_eq_rounded,
                label: 'Record Audio',
                onTap: () => onSelected(JMTextDocAttachmentAction.recordAudio),
              ),
              _AttachmentMenuTile(
                key: const ValueKey('attachment_attach_file'),
                icon: Icons.insert_drive_file_outlined,
                label: 'Attach File',
                onTap: () => onSelected(JMTextDocAttachmentAction.attachFile),
              ),
            ],
          ),
        ),
      );
}

class _AttachmentMenuTile extends StatelessWidget {
  const _AttachmentMenuTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        dense: true,
        minVerticalPadding: 8,
        leading: JMIconBadge(icon: icon, size: 40, iconSize: 20),
        title: Text(
          label,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
        ),
        onTap: onTap,
      );
}
