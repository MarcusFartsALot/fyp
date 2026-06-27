// lib/screens/pages/page_editor_screen.dart
// The "Annotation and Editing Module" from the proposal.
// Displays AI-generated structured notes with editing capabilities.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'package:intl/intl.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common/jm_button.dart';

class PageEditorScreen extends ConsumerStatefulWidget {
  final String pageId;
  final String pageTitle;

  const PageEditorScreen({
    super.key,
    required this.pageId,
    required this.pageTitle,
  });

  @override
  ConsumerState<PageEditorScreen> createState() => _PageEditorScreenState();
}

class _PageEditorScreenState extends ConsumerState<PageEditorScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _titleCtrl = TextEditingController();
  bool _isEditingTitle = false;
  bool _isRegenerating = false;

  @override
  void initState() {
    super.initState();
    _titleCtrl.text = widget.pageTitle;
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final noteAsync = ref.watch(currentNoteProvider(widget.pageId));
    final pageTagsAsync = ref.watch(pageTagsProvider(widget.pageId));
    final audioCapturesAsync = ref.watch(audioCapturesProvider(widget.pageId));

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded),
          onPressed: () => context.pop(),
        ),
        title: _isEditingTitle
            ? TextField(
          controller: _titleCtrl,
          autofocus: true,
          style: Theme.of(context).textTheme.titleLarge,
          decoration: const InputDecoration(
            border: InputBorder.none,
            isDense: true,
          ),
          onSubmitted: (_) => _saveTitle(),
        )
            : GestureDetector(
          onTap: () => setState(() => _isEditingTitle = true),
          child: Text(
            _titleCtrl.text,
            style: Theme.of(context).textTheme.titleLarge,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        actions: [
          if (_isEditingTitle)
            IconButton(icon: const Icon(Icons.check), onPressed: _saveTitle)
          else ...[
            IconButton(
              icon: const Icon(Icons.more_vert),
              onPressed: () => _showPageMenu(context),
            ),
          ],
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: 'Notes'),
            Tab(text: 'Sources'),
            Tab(text: 'Tags'),
          ],
          labelStyle: const TextStyle(
            fontFamily: 'Inter',
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
          indicatorColor: AppColors.primary,
          labelColor: AppColors.primary,
          unselectedLabelColor: AppColors.textSecondary,
        ),
      ),
      body: noteAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => _ErrorView(error: e.toString()),
        data: (note) {
          if (note == null) {
            return _EmptyNoteView(
              pageId: widget.pageId,
              onCapture: () async {
                await context.push(
                  '/pages/${widget.pageId}/capture',
                );
                ref.refresh(currentNoteProvider(widget.pageId));
              },
            );
          }

          return TabBarView(
            controller: _tabController,
            children: [
              // ── Notes Tab ──────────────────────────────────────────────────
              _NotesTab(note: note),

              // ── Sources Tab ────────────────────────────────────────────────
              _SourcesTab(
                pageId: widget.pageId,
                audioCapturesAsync: audioCapturesAsync,
                imageCapturesAsync: ref.watch(imageCapturesProvider(widget.pageId)),
              ),

              // ── Tags Tab ───────────────────────────────────────────────────
              _TagsTab(
                pageId: widget.pageId,
                tagsAsync: pageTagsAsync,
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _saveTitle() async {
    setState(() => _isEditingTitle = false);
    final page = NotePage(
      id: widget.pageId,
      notebookId: '',
      title: _titleCtrl.text.trim(),
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    await ref.read(supabaseServiceProvider).updatePage(page);
  }

  void _showPageMenu(BuildContext context) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => Wrap(
        children: [
          ListTile(
            leading: const Icon(Icons.mic_outlined),
            title: const Text('Add more audio'),
            onTap: () {
              Navigator.pop(context);
              context.push('/pages/${widget.pageId}/capture');
            },
          ),
          ListTile(
            leading: const Icon(Icons.auto_awesome_outlined),
            title: const Text('Regenerate notes'),
            onTap: () {
              Navigator.pop(context);
              _regenerateNotes();
            },
          ),
          ListTile(
            leading: const Icon(Icons.ios_share_outlined),
            title: const Text('Share notes'),
            onTap: () {
              Navigator.pop(context);
              _shareNotes();
            },
          ),
          ListTile(
            leading: const Icon(Icons.bookmark_border_outlined),
            title: const Text('Toggle bookmark'),
            onTap: () {
              Navigator.pop(context);
              _toggleBookmark();
            },
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline, color: AppColors.error),
            title: const Text('Delete note', style: TextStyle(color: AppColors.error)),
            onTap: () async {
              Navigator.pop(context);
              await ref.read(supabaseServiceProvider).deletePage(widget.pageId);
              if (context.mounted) context.pop();
            },
          ),
        ],
      ),
    );
  }

  Future<void> _regenerateNotes() async {
    setState(() => _isRegenerating = true);
    // Fetch existing transcripts and re-run AI summarization
    final captures = await ref.read(supabaseServiceProvider).getAudioCaptures(widget.pageId);
    final transcript = captures
        .where((c) => c.transcriptText != null)
        .map((c) => c.transcriptText!)
        .join('\n\n');

    if (transcript.isEmpty) {
      setState(() => _isRegenerating = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No transcript found. Record audio first.')),
      );
      return;
    }

    final result = await ref.read(aiSummarizationServiceProvider).generateStructuredNotes(
      transcriptText: transcript,
    );

    await ref.read(supabaseServiceProvider).upsertNote(
      pageId: widget.pageId,
      rawAiOutput: result.markdown,
      modelUsed: 'claude-3-5-sonnet',
    );

    setState(() => _isRegenerating = false);
    ref.refresh(currentNoteProvider(widget.pageId));
  }

  Future<void> _shareNotes() async {
    final note = await ref.read(supabaseServiceProvider).getCurrentNote(widget.pageId);
    if (note != null) {
      await Share.share(
        '${_titleCtrl.text}\n\n${note.rawAiOutput}',
        subject: _titleCtrl.text,
      );
    }
  }

  Future<void> _toggleBookmark() async {
    // Implementation: toggle bookmark status
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Bookmark toggled')),
    );
  }
}

// ── Notes Tab ─────────────────────────────────────────────────────────────

class _NotesTab extends StatelessWidget {
  final StructuredNote note;
  const _NotesTab({required this.note});

  @override
  Widget build(BuildContext context) {
    final rich = note.richTextContent;

    if (rich == null) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Text(note.rawAiOutput, style: Theme.of(context).textTheme.bodyLarge),
      );
    }

    final title = rich['title'] as String? ?? '';
    final summary = rich['summary'] as String? ?? '';
    final keyPoints = (rich['key_points'] as List?)?.cast<String>() ?? [];
    final sections = (rich['sections'] as List?)
        ?.map((s) => s as Map<String, dynamic>)
        .toList() ??
        [];
    final actionItems = (rich['action_items'] as List?)?.cast<String>() ?? [];
    final keywords = (rich['keywords'] as List?)?.cast<String>() ?? [];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Version badge
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.primary.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'v${note.versionNumber} · AI Generated',
                  style: const TextStyle(
                    color: AppColors.primary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Spacer(),
              Text(
                DateFormat('MMM d, h:mm a').format(note.updatedAt),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Title
          if (title.isNotEmpty) ...[
            Text(title, style: Theme.of(context).textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w700,
            )),
            const SizedBox(height: 16),
          ],

          // Summary
          if (summary.isNotEmpty) ...[
            _InfoBlock(
              color: AppColors.accent,
              icon: Icons.summarize_outlined,
              label: 'Summary',
              content: summary,
            ),
            const SizedBox(height: 16),
          ],

          // Key Points
          if (keyPoints.isNotEmpty) ...[
            Text('Key Points', style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            )),
            const SizedBox(height: 10),
            ...keyPoints.map((point) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    margin: const EdgeInsets.only(top: 7, right: 10),
                    decoration: const BoxDecoration(
                      color: AppColors.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                  Expanded(child: Text(point, style: Theme.of(context).textTheme.bodyMedium)),
                ],
              ),
            )),
            const SizedBox(height: 16),
          ],

          // Sections
          ...sections.map((section) {
            final heading = section['heading'] as String? ?? '';
            final content = section['content'] as String? ?? '';
            return Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (heading.isNotEmpty) ...[
                    Text(heading, style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.primaryLight,
                    )),
                    const SizedBox(height: 8),
                  ],
                  if (content.isNotEmpty)
                    Text(content, style: Theme.of(context).textTheme.bodyMedium),
                ],
              ),
            );
          }),

          // Action Items
          if (actionItems.isNotEmpty) ...[
            _InfoBlock(
              color: AppColors.warning,
              icon: Icons.checklist_outlined,
              label: 'Action Items',
              content: actionItems.map((a) => '• $a').join('\n'),
            ),
            const SizedBox(height: 16),
          ],

          // Keywords
          if (keywords.isNotEmpty) ...[
            Text('Keywords', style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            )),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: keywords.map((kw) => Chip(
                label: Text(kw, style: const TextStyle(fontSize: 12)),
                backgroundColor: AppColors.surfaceVariant,
                side: BorderSide.none,
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
              )).toList(),
            ),
          ],
          const SizedBox(height: 40),
        ],
      ),
    );
  }
}

class _InfoBlock extends StatelessWidget {
  final Color color;
  final IconData icon;
  final String label;
  final String content;

  const _InfoBlock({
    required this.color,
    required this.icon,
    required this.label,
    required this.content,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withOpacity(0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withOpacity(0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 16),
              const SizedBox(width: 6),
              Text(label, style: TextStyle(
                color: color,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              )),
            ],
          ),
          const SizedBox(height: 8),
          Text(content, style: Theme.of(context).textTheme.bodyMedium),
        ],
      ),
    );
  }
}

// ── Sources Tab ────────────────────────────────────────────────────────────

class _SourcesTab extends StatelessWidget {
  final String pageId;
  final AsyncValue<List<AudioCapture>> audioCapturesAsync;
  final AsyncValue<List<ImageCapture>> imageCapturesAsync;

  const _SourcesTab({
    required this.pageId,
    required this.audioCapturesAsync,
    required this.imageCapturesAsync,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Audio Recordings', style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          )),
          const SizedBox(height: 12),
          audioCapturesAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Text('Error: $e'),
            data: (captures) {
              if (captures.isEmpty) {
                return const Text('No audio recordings yet.',
                    style: TextStyle(color: AppColors.textSecondary));
              }
              return Column(
                children: captures.map((c) => _AudioCaptureCard(capture: c)).toList(),
              );
            },
          ),
          const SizedBox(height: 24),
          Text('Images', style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          )),
          const SizedBox(height: 12),
          imageCapturesAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Text('Error: $e'),
            data: (images) {
              if (images.isEmpty) {
                return const Text('No images yet.',
                    style: TextStyle(color: AppColors.textSecondary));
              }
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: images.map((img) => _ImageCaptureThumb(image: img)).toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _AudioCaptureCard extends StatelessWidget {
  final AudioCapture capture;
  const _AudioCaptureCard({required this.capture});

  @override
  Widget build(BuildContext context) {
    final dur = capture.durationSeconds != null
        ? Duration(seconds: capture.durationSeconds!)
        : null;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceVariant,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.mic_rounded, size: 18, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  dur != null
                      ? '${dur.inMinutes}m ${dur.inSeconds % 60}s'
                      : 'Recording',
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: capture.processingStatus == ProcessingStatus.completed
                      ? AppColors.success.withOpacity(0.15)
                      : AppColors.warning.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  capture.processingStatus.value,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: capture.processingStatus == ProcessingStatus.completed
                        ? AppColors.success
                        : AppColors.warning,
                  ),
                ),
              ),
            ],
          ),
          if (capture.transcriptText != null) ...[
            const SizedBox(height: 10),
            Text(
              capture.transcriptText!,
              style: Theme.of(context).textTheme.bodySmall,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }
}

class _ImageCaptureThumb extends StatelessWidget {
  final ImageCapture image;
  const _ImageCaptureThumb({required this.image});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 100,
      height: 100,
      decoration: BoxDecoration(
        color: AppColors.surfaceVariant,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE8EAED)),
      ),
      child: const Center(child: Icon(Icons.image_outlined, color: AppColors.textSecondary)),
    );
  }
}

// ── Tags Tab ───────────────────────────────────────────────────────────────

class _TagsTab extends ConsumerWidget {
  final String pageId;
  final AsyncValue<List<Tag>> tagsAsync;

  const _TagsTab({required this.pageId, required this.tagsAsync});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Tags', style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          )),
          const SizedBox(height: 12),
          tagsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Text('Error: $e'),
            data: (tags) {
              if (tags.isEmpty) {
                return Column(
                  children: [
                    const Text('No tags added yet.',
                        style: TextStyle(color: AppColors.textSecondary)),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: () => _showAddTagDialog(context, ref),
                      icon: const Icon(Icons.add),
                      label: const Text('Add Tag'),
                    ),
                  ],
                );
              }
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ...tags.map((tag) {
                    final color = _colorFromHex(tag.colorHex);
                    return Chip(
                      label: Text(tag.name, style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w500,
                        fontSize: 13,
                      )),
                      backgroundColor: color.withOpacity(0.1),
                      side: BorderSide(color: color.withOpacity(0.3)),
                      deleteIcon: Icon(Icons.close, size: 14, color: color),
                      onDeleted: () async {
                        await ref.read(supabaseServiceProvider).removeTagFromPage(pageId, tag.id);
                        ref.refresh(pageTagsProvider(pageId));
                      },
                    );
                  }),
                  ActionChip(
                    label: const Text('+ Add Tag'),
                    onPressed: () => _showAddTagDialog(context, ref),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Color _colorFromHex(String hex) {
    final h = hex.replaceFirst('#', '');
    return Color(int.parse('FF$h', radix: 16));
  }

  Future<void> _showAddTagDialog(BuildContext context, WidgetRef ref) async {
    final allTagsAsync = ref.read(tagsProvider.future);
    final allTags = await allTagsAsync;
    if (!context.mounted) return;

    await showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Add Tag', style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            )),
            const SizedBox(height: 16),
            if (allTags.isEmpty)
              const Text('No tags created yet. Create tags in Settings.')
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: allTags.map((tag) {
                  final color = _colorFromHex(tag.colorHex);
                  return ActionChip(
                    label: Text(tag.name),
                    backgroundColor: color.withOpacity(0.1),
                    side: BorderSide(color: color.withOpacity(0.3)),
                    onPressed: () async {
                      await ref.read(supabaseServiceProvider).addTagToPage(pageId, tag.id);
                      ref.refresh(pageTagsProvider(pageId));
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                  );
                }).toList(),
              ),
          ],
        ),
      ),
    );
  }
}

// ── Empty State ────────────────────────────────────────────────────────────

class _EmptyNoteView extends StatelessWidget {
  final String pageId;
  final VoidCallback onCapture;

  const _EmptyNoteView({required this.pageId, required this.onCapture});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: AppColors.primary.withOpacity(0.08),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.auto_awesome, size: 48, color: AppColors.primary),
            ),
            const SizedBox(height: 24),
            Text('No notes yet', style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            )),
            const SizedBox(height: 12),
            Text(
              'Record audio or add images to generate AI-structured notes.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 32),
            JMButton(
              label: 'Start Capture Session',
              icon: Icons.mic_rounded,
              onPressed: onCapture,
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  final String error;
  const _ErrorView({required this.error});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.error_outline, size: 48, color: AppColors.error),
          const SizedBox(height: 12),
          Text('Error: $error'),
        ],
      ),
    );
  }
}