// lib/screens/pages/capture_session_screen.dart
// Core capture workflow: audio recording → Whisper transcription → AI summarization
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../services/audio_recording_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common/jm_button.dart';

class CaptureSessionScreen extends ConsumerStatefulWidget {
  final String pageId;
  final String notebookId;

  const CaptureSessionScreen({
    super.key,
    required this.pageId,
    required this.notebookId,
  });

  @override
  ConsumerState<CaptureSessionScreen> createState() =>
      _CaptureSessionScreenState();
}

class _CaptureSessionScreenState extends ConsumerState<CaptureSessionScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  final List<File> _selectedImages = [];
  String? _transcriptText;
  String? _statusMessage;
  bool _isTranscribing = false;
  bool _isSummarizing = false;
  final ImagePicker _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  // ── Audio Recording ────────────────────────────────────────────────────────

  Future<void> _startRecording() async {
    final status = await Permission.microphone.request();
    if (!status.isGranted) {
      _showError('Microphone permission denied. Please enable it in Settings.');
      return;
    }
    await ref.read(recordingProvider.notifier).startRecording();
  }

  Future<void> _stopAndTranscribe() async {
    final result = await ref.read(recordingProvider.notifier).stopRecording();
    if (result == null) return;

    setState(() {
      _isTranscribing = true;
      _statusMessage = 'Transcribing audio with Whisper…';
    });

    try {
      // 1. Upload audio to Supabase Storage
      final audioCapture = await ref.read(supabaseServiceProvider).saveAudioCapture(
        pageId: widget.pageId,
        audioFile: result.file,
        durationSeconds: result.durationSeconds,
      );

      // 2. Transcribe with OpenAI Whisper
      final whisperResult = await ref.read(whisperServiceProvider).transcribe(
        audioFile: result.file,
      );

      // 3. Save transcript back to Supabase
      await ref.read(supabaseServiceProvider).updateAudioTranscript(
        audioId: audioCapture.id,
        transcript: whisperResult.text,
        language: whisperResult.language,
        whisperModel: 'whisper-1',
      );

      setState(() {
        _transcriptText = whisperResult.text;
        _statusMessage = 'Transcription complete!';
        _isTranscribing = false;
      });
    } catch (e) {
      setState(() {
        _isTranscribing = false;
        _statusMessage = null;
      });
      _showError('Transcription failed: $e');
    }
  }

  // ── Image Capture ──────────────────────────────────────────────────────────

  Future<void> _pickImage(ImageSource source) async {
    if (source == ImageSource.camera) {
      final status = await Permission.camera.request();
      if (!status.isGranted) {
        _showError('Camera permission denied.');
        return;
      }
    }

    final XFile? picked = await _picker.pickImage(
      source: source,
      imageQuality: 85,
      maxWidth: 1920,
      maxHeight: 1920,
    );

    if (picked != null) {
      setState(() => _selectedImages.add(File(picked.path)));
    }
  }

  // ── AI Summarization ───────────────────────────────────────────────────────

  Future<void> _generateNotes() async {
    if (_transcriptText == null && _selectedImages.isEmpty) {
      _showError('Record audio or add images first.');
      return;
    }

    setState(() {
      _isSummarizing = true;
      _statusMessage = 'AI is generating structured notes…';
    });

    try {
      final supabase = ref.read(supabaseServiceProvider);

      // Upload images and collect OCR text (basic: we pass images to AI via OCR hints)
      String? combinedOcr;
      for (int i = 0; i < _selectedImages.length; i++) {
        final img = _selectedImages[i];
        await supabase.saveImageCapture(
          pageId: widget.pageId,
          imageFile: img,
        );
      }

      // Generate structured notes via Claude AI
      final result = await ref.read(aiSummarizationServiceProvider).generateStructuredNotes(
        transcriptText: _transcriptText,
        ocrText: combinedOcr,
      );

      // Save structured note to Supabase
      await supabase.upsertNote(
        pageId: widget.pageId,
        rawAiOutput: result.markdown,
        richTextContent: {
          'title': result.title,
          'summary': result.summary,
          'key_points': result.keyPoints,
          'sections': result.sections
              .map((s) => {'heading': s.heading, 'content': s.content})
              .toList(),
          'action_items': result.actionItems,
          'keywords': result.keywords,
        },
        modelUsed: 'claude-3-5-sonnet',
      );

      // Update page title to AI-generated title
      final currentPage = NotePage(
        id: widget.pageId,
        notebookId: widget.notebookId,
        title: result.title,
        processingStatus: ProcessingStatus.completed,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      await supabase.updatePage(currentPage);

      setState(() {
        _isSummarizing = false;
        _statusMessage = null;
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Row(
              children: [
                Icon(Icons.check_circle, color: Colors.white),
                SizedBox(width: 8),
                Text('Notes generated successfully!'),
              ],
            ),
            backgroundColor: AppColors.success,
            behavior: SnackBarBehavior.floating,
          ),
        );
        // Navigate to editor to view/edit the note
        context.pushReplacement(
          '/pages/${widget.pageId}?title=${Uri.encodeComponent(result.title)}',
        );
      }
    } catch (e) {
      setState(() { _isSummarizing = false; _statusMessage = null; });
      _showError('Failed to generate notes: $e');
    }
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: AppColors.error,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final recordingState = ref.watch(recordingProvider);
    final bool canGenerate = (_transcriptText != null || _selectedImages.isNotEmpty)
        && !recordingState.isRecording
        && !_isTranscribing
        && !_isSummarizing;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => context.pop(),
        ),
        title: const Text('Capture Session'),
        actions: [
          if (canGenerate)
            TextButton.icon(
              onPressed: _generateNotes,
              icon: const Icon(Icons.auto_awesome, size: 18),
              label: const Text('Generate'),
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Status message
            if (_statusMessage != null) _StatusBanner(message: _statusMessage!),

            // ── Audio Recording Card ─────────────────────────────────────────
            _SectionCard(
              title: 'Audio Capture',
              subtitle: 'Record lecture or meeting audio',
              icon: Icons.mic_outlined,
              child: Column(
                children: [
                  // Waveform / recording indicator
                  _WaveformWidget(
                    isRecording: recordingState.isRecording,
                    amplitude: recordingState.amplitude,
                    pulseController: _pulseController,
                  ),
                  const SizedBox(height: 16),

                  // Duration
                  if (recordingState.isRecording || recordingState.duration > Duration.zero)
                    Text(
                      _formatDuration(recordingState.duration),
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w700,
                        color: recordingState.isRecording ? AppColors.error : AppColors.textPrimary,
                      ),
                    ),
                  const SizedBox(height: 16),

                  // Recording controls
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (!recordingState.isRecording) ...[
                        _RecordButton(
                          onPressed: _isTranscribing || _isSummarizing ? null : _startRecording,
                          label: 'Start Recording',
                          icon: Icons.mic,
                          color: AppColors.error,
                        ),
                      ] else ...[
                        _RecordButton(
                          onPressed: () => ref.read(recordingProvider.notifier).cancelRecording(),
                          label: 'Cancel',
                          icon: Icons.close,
                          color: AppColors.textSecondary,
                          size: 48,
                        ),
                        const SizedBox(width: 20),
                        _RecordButton(
                          onPressed: _stopAndTranscribe,
                          label: 'Stop & Transcribe',
                          icon: Icons.stop,
                          color: AppColors.error,
                          size: 72,
                        ),
                      ],
                    ],
                  ),

                  // Transcript preview
                  if (_transcriptText != null) ...[
                    const SizedBox(height: 20),
                    const Divider(),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Transcript',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceVariant,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        _transcriptText!,
                        style: Theme.of(context).textTheme.bodyMedium,
                        maxLines: 8,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 16),

            // ── Image Capture Card ────────────────────────────────────────────
            _SectionCard(
              title: 'Image Capture',
              subtitle: 'Add photos of slides, whiteboards, or documents',
              icon: Icons.image_outlined,
              child: Column(
                children: [
                  // Image thumbnails
                  if (_selectedImages.isNotEmpty) ...[
                    SizedBox(
                      height: 100,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _selectedImages.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (context, index) {
                          return Stack(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.file(
                                  _selectedImages[index],
                                  width: 100,
                                  height: 100,
                                  fit: BoxFit.cover,
                                ),
                              ),
                              Positioned(
                                top: 4,
                                right: 4,
                                child: GestureDetector(
                                  onTap: () => setState(() => _selectedImages.removeAt(index)),
                                  child: Container(
                                    width: 24,
                                    height: 24,
                                    decoration: BoxDecoration(
                                      color: Colors.black54,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(Icons.close, color: Colors.white, size: 14),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Image picker buttons
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _pickImage(ImageSource.camera),
                          icon: const Icon(Icons.camera_alt_outlined),
                          label: const Text('Camera'),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _pickImage(ImageSource.gallery),
                          icon: const Icon(Icons.photo_library_outlined),
                          label: const Text('Gallery'),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // ── Generate Notes Button ─────────────────────────────────────────
            JMButton(
              label: _isSummarizing ? 'Generating notes…' : 'Generate AI Notes',
              icon: Icons.auto_awesome,
              onPressed: canGenerate ? _generateNotes : null,
              isLoading: _isSummarizing,
            ),

            const SizedBox(height: 12),
            Text(
              'AI will analyze your audio and images to create structured notes.',
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}

// ── Supporting Widgets ─────────────────────────────────────────────────────

class _SectionCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Widget child;

  const _SectionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE8EAED)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.primary.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: AppColors.primary, size: 20),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  Text(subtitle,
                      style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),
          child,
        ],
      ),
    );
  }
}

class _WaveformWidget extends StatelessWidget {
  final bool isRecording;
  final double amplitude;
  final AnimationController pulseController;

  const _WaveformWidget({
    required this.isRecording,
    required this.amplitude,
    required this.pulseController,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: pulseController,
      builder: (context, _) {
        return Container(
          height: 60,
          alignment: Alignment.center,
          child: isRecording
              ? Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(20, (i) {
              final phase = (i / 20) * 3.14 * 2;
              final height = 8.0 + (amplitude.abs() / 60) * 40 *
                  (0.5 + 0.5 * (pulseController.value * 3.14 * 2 + phase).abs() % 1);
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 100),
                  width: 4,
                  height: height.clamp(4.0, 50.0),
                  decoration: BoxDecoration(
                    color: AppColors.error,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              );
            }),
          )
              : Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(20, (_) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Container(
                width: 4,
                height: 8,
                decoration: BoxDecoration(
                  color: const Color(0xFFDDE0E7),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            )),
          ),
        );
      },
    );
  }
}

class _RecordButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final String label;
  final IconData icon;
  final Color color;
  final double size;

  const _RecordButton({
    required this.onPressed,
    required this.label,
    required this.icon,
    required this.color,
    this.size = 64,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        GestureDetector(
          onTap: onPressed,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: onPressed == null ? AppColors.textDisabled : color,
              shape: BoxShape.circle,
              boxShadow: onPressed == null ? [] : [
                BoxShadow(
                  color: color.withOpacity(0.3),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Icon(icon, color: Colors.white, size: size * 0.42),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _StatusBanner extends StatelessWidget {
  final String message;
  const _StatusBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.accent.withOpacity(0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.accent.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.accent),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(message, style: const TextStyle(fontSize: 13))),
        ],
      ),
    );
  }
}