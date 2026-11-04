import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../../config/transcription_config.dart';
import '../../data/live_transcript.dart';
import '../../providers/providers.dart';
import '../../providers/transcription_provider.dart';
import '../../services/audio_input_service.dart';
import '../../services/live_transcription_controller.dart';
import '../../services/transcription_websocket_service.dart';
import 'saved_transcripts_screen.dart';

class LiveTranscriptionScreen extends ConsumerStatefulWidget {
  const LiveTranscriptionScreen({super.key, required this.userId});
  final String userId;
  @override
  ConsumerState<LiveTranscriptionScreen> createState() =>
      _LiveTranscriptionScreenState();
}

class _LiveTranscriptionScreenState
    extends ConsumerState<LiveTranscriptionScreen>
    with WidgetsBindingObserver {
  late final LiveTranscriptionController _recording;
  final _api = TranscriptionServerApi();
  final _url = TextEditingController(text: TranscriptionConfig.defaultUrl);
  final _token = TextEditingController();
  final _title = TextEditingController(text: 'Lecture transcript');
  final _text = TextEditingController();
  final _scroll = ScrollController();
  AudioSourceType _source = AudioSourceType.phone;
  String _language = 'auto';
  String _serverStatus = 'Enter your computer’s server address to connect.';
  String _glassesStatus = 'Check connection before recording.';
  String? _summary;
  String? _savedId;
  bool _checking = false, _saving = false, _summarizing = false;
  bool _dirty = false, _allowPop = false, _reviewReady = false;
  bool _summaryAvailable = false;
  AppLifecycleState _lifecycle = AppLifecycleState.resumed;
  TranscriptionConfig get _config =>
      TranscriptionConfig(url: _url.text, token: _token.text);
  bool get _ownsAccount => ref.read(currentUserProvider)?.id == widget.userId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _recording = ref.read(liveTranscriptionProvider(widget.userId));
    _recording.addListener(_changed);
    _loadUrl();
  }

  Future<void> _loadUrl() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted && _url.text == TranscriptionConfig.defaultUrl) {
      _url.text =
          prefs.getString('whisper_url:${widget.userId}') ??
          TranscriptionConfig.defaultUrl;
    }
  }

  void _changed() {
    if (!mounted) return;
    if (!_ownsAccount) {
      _text.clear();
      _summary = null;
      _savedId = null;
      _dirty = false;
      return;
    }
    if (_recording.state == LiveRecordingState.recording &&
        _lifecycle == AppLifecycleState.paused &&
        !_recording.busy) {
      unawaited(_recording.pause());
    }
    if (!_recording.active &&
        !_recording.busy &&
        !_reviewReady &&
        [
          LiveRecordingState.completed,
          LiveRecordingState.failed,
        ].contains(_recording.state)) {
      _text.text = _recording.text;
      _reviewReady = true;
      _dirty = _text.text.isNotEmpty;
    }
    final follow = _scroll.hasClients && _scroll.position.extentAfter < 100;
    setState(() {});
    if (follow && _recording.active) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) {
          _scroll.animateTo(
            _scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
    if (state == AppLifecycleState.paused &&
        _recording.state == LiveRecordingState.recording) {
      unawaited(_recording.pause());
    }
    if (state == AppLifecycleState.resumed &&
        _source == AudioSourceType.glasses &&
        !_recording.active) {
      unawaited(_checkGlasses());
    }
  }

  Future<void> _checkServer() async {
    setState(() {
      _checking = true;
      _summaryAvailable = false;
    });
    try {
      final result = await _api.health(_config);
      if (!mounted || !_ownsAccount) return;
      setState(() {
        _summaryAvailable = result['summary_available'] == true;
        _serverStatus =
            result['model_available'] == true
                ? 'Ready · Whisper ${result['model']} · ${result['device']}${result['busy'] == true ? ' · busy' : ''}'
                : result['error'] as String? ?? 'The model is unavailable.';
      });
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('whisper_url:${widget.userId}', _url.text.trim());
    } catch (e) {
      if (mounted) {
        setState(
          () =>
              _serverStatus =
                  e is FormatException
                      ? e.message
                      : 'Cannot reach the server. Check its IP, the same Wi-Fi network and Windows firewall.',
        );
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _checkGlasses({bool register = false}) async {
    try {
      if (register) await GlassesAudioService.register();
      final status = await GlassesAudioService.status();
      if (mounted) setState(() => _glassesStatus = status);
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _glassesStatus =
                  'DAT is unavailable in this build. Use Phone Microphone.',
        );
      }
    }
  }

  Future<void> _start() async {
    if (_dirty && !await _confirmDiscard()) return;
    if (!mounted || !_ownsAccount) return;
    setState(() {
      _summary = null;
      _savedId = null;
      _dirty = false;
      _reviewReady = false;
      _text.clear();
    });
    await _recording.start(_config, _source, _language);
  }

  Future<void> _save() async {
    if (!_ownsAccount ||
        _text.text.trim().isEmpty ||
        _title.text.trim().isEmpty) {
      _message('Enter a title and some transcript text.');
      return;
    }
    setState(() => _saving = true);
    final id = _savedId ?? const Uuid().v4();
    try {
      await ref
          .read(liveTranscriptRepositoryProvider)
          .save(
            LiveTranscript(
              id: id,
              userId: widget.userId,
              title: _title.text.trim(),
              source: _recording.source,
              createdAt: _recording.createdAt ?? DateTime.now().toUtc(),
              durationSeconds: _recording.durationSeconds,
              language: _recording.language,
              text: _text.text.trim(),
              summary: _summary,
            ),
          );
      if (!mounted || !_ownsAccount) return;
      ref.invalidate(savedTranscriptsProvider(widget.userId));
      setState(() {
        _savedId = id;
        _dirty = false;
      });
      _message('Saved on this phone.');
    } catch (_) {
      if (mounted) {
        _message('Could not save. Check the signed-in account and try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _summarize() async {
    if (!_summaryAvailable) {
      _message(
        'Configure SUMMARY_URL in whisper/.env for your custom model, restart the server and check connection.',
      );
      return;
    }
    setState(() => _summarizing = true);
    try {
      final result = await _api.summarize(_config, _text.text);
      if (mounted && _ownsAccount) {
        setState(() {
          _summary = result;
          _dirty = true;
        });
      }
    } catch (_) {
      if (mounted) {
        _message(
          'Summary generation failed. Check your separate summarisation service.',
        );
      }
    } finally {
      if (mounted) setState(() => _summarizing = false);
    }
  }

  void _message(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  Future<bool> _confirmDiscard() async =>
      await showDialog<bool>(
        context: context,
        builder:
            (context) => AlertDialog(
              title: const Text('Discard this session?'),
              content: const Text(
                'Unsaved transcript text will be lost. Any active recording will stop.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Keep'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Discard'),
                ),
              ],
            ),
      ) ??
      false;

  Future<void> _leave() async {
    if (_summarizing || _saving) return;
    if ((_recording.active || _dirty) && !await _confirmDiscard()) return;
    if (!mounted) return;
    await _recording.accountChanged();
    if (!mounted) return;
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(liveTranscriptionProvider(widget.userId));
    final user = ref.watch(currentUserProvider);
    if (user?.id != widget.userId) {
      return const Scaffold(
        body: Center(
          child: Text('Account changed. Reopen Live Transcription.'),
        ),
      );
    }
    final active = _recording.active;
    final blocked = _recording.busy || _saving || _summarizing;
    final colors = Theme.of(context).colorScheme;
    final seconds = _recording.durationSeconds.floor();
    return PopScope(
      canPop: _allowPop || (!active && !_dirty && !blocked),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_leave());
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Live Transcription'),
          actions: [
            IconButton(
              tooltip: 'Saved transcripts',
              icon: const Icon(Icons.history),
              onPressed:
                  active || blocked
                      ? null
                      : () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder:
                              (_) =>
                                  SavedTranscriptsScreen(userId: widget.userId),
                        ),
                      ),
            ),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.all(20),
              children: [
                Text(
                  'Turn speech into notes',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Audio is sent to your configured computer for near-real-time recognition. Save transcripts locally when you finish.',
                ),
                const SizedBox(height: 16),
                ExpansionTile(
                  title: const Text('Whisper server'),
                  subtitle: Text(_serverStatus),
                  initiallyExpanded: _url.text.isEmpty,
                  children: [
                    TextField(
                      controller: _url,
                      enabled: !active && !blocked,
                      autocorrect: false,
                      onChanged:
                          (_) => setState(() => _summaryAvailable = false),
                      decoration: const InputDecoration(
                        labelText: 'WebSocket address',
                        hintText: 'ws://COMPUTER_IP:8000/ws/transcribe',
                      ),
                    ),
                    TextField(
                      controller: _token,
                      enabled: !active && !blocked,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Server token (optional; not stored)',
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed:
                            active || _checking || blocked
                                ? null
                                : _checkServer,
                        icon: const Icon(Icons.wifi_find),
                        label: Text(
                          _checking ? 'Checking…' : 'Check connection',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Phone Microphone'),
                      avatar: const Icon(Icons.phone_android),
                      selected: _source == AudioSourceType.phone,
                      onSelected:
                          active || blocked
                              ? null
                              : (_) => setState(
                                () => _source = AudioSourceType.phone,
                              ),
                    ),
                    ChoiceChip(
                      label: const Text('AI Glasses'),
                      avatar: const Icon(Icons.visibility_outlined),
                      selected: _source == AudioSourceType.glasses,
                      onSelected:
                          active || blocked
                              ? null
                              : (_) {
                                setState(
                                  () => _source = AudioSourceType.glasses,
                                );
                                _checkGlasses();
                              },
                    ),
                  ],
                ),
                if (_source == AudioSourceType.glasses) ...[
                  const SizedBox(height: 8),
                  Text(_glassesStatus),
                  const Text(
                    'Experimental DAT audio uses a camera streaming session. Camera and microphone permission are required; video is not saved.',
                  ),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: active || blocked ? null : _checkGlasses,
                        child: const Text('Refresh status'),
                      ),
                      TextButton(
                        onPressed:
                            active || blocked || !kDebugMode
                                ? null
                                : () => _checkGlasses(register: true),
                        child: const Text('Connect with Meta AI'),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _language,
                  decoration: const InputDecoration(
                    labelText: 'Speech language',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'auto',
                      child: Text('Detect automatically'),
                    ),
                    DropdownMenuItem(value: 'en', child: Text('English')),
                    DropdownMenuItem(value: 'ms', child: Text('Malay')),
                    DropdownMenuItem(
                      value: 'zh',
                      child: Text('Mandarin Chinese'),
                    ),
                  ],
                  onChanged:
                      active || blocked
                          ? null
                          : (value) => setState(() => _language = value!),
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (!active)
                      FilledButton.icon(
                        onPressed: blocked ? null : _start,
                        icon: const Icon(Icons.mic),
                        label: const Text('Start Recording'),
                      ),
                    if (_recording.state == LiveRecordingState.recording)
                      OutlinedButton.icon(
                        onPressed: blocked ? null : _recording.pause,
                        icon: const Icon(Icons.pause),
                        label: const Text('Pause'),
                      ),
                    if (_recording.state == LiveRecordingState.paused)
                      FilledButton.icon(
                        onPressed: blocked ? null : _recording.resume,
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('Resume'),
                      ),
                    if (active)
                      OutlinedButton.icon(
                        onPressed: blocked ? null : _recording.stop,
                        icon: const Icon(Icons.stop),
                        label: const Text('Stop Recording'),
                      ),
                    Text(
                      '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')} · ${_recording.state.name}',
                    ),
                  ],
                ),
                if (_recording.busy)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: LinearProgressIndicator(),
                  ),
                if (_recording.error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      _recording.error!,
                      style: TextStyle(color: colors.error),
                    ),
                  ),
                const SizedBox(height: 16),
                if (!_reviewReady)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Live transcript · ${_recording.language}',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 16),
                          SelectableText(
                            _recording.stableText.isEmpty &&
                                    _recording.partial.isEmpty
                                ? 'Speech will appear here after the first audio window.'
                                : _recording.stableText,
                          ),
                          if (_recording.partial.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                _recording.partial,
                                style: TextStyle(
                                  color: colors.primary,
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            ),
                          if (_recording.inferenceMs != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Text(
                                'Last inference: ${_recording.inferenceMs!.round()} ms',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                if (_reviewReady) ...[
                  TextField(
                    controller: _title,
                    enabled: !blocked,
                    decoration: const InputDecoration(
                      labelText: 'Recording title',
                    ),
                    onChanged: (_) => setState(() => _dirty = true),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _text,
                    enabled: !blocked,
                    minLines: 8,
                    maxLines: null,
                    decoration: const InputDecoration(
                      labelText: 'Edit transcript',
                      alignLabelWithHint: true,
                      border: OutlineInputBorder(),
                    ),
                    onChanged:
                        (_) => setState(() {
                          _dirty = true;
                          _summary = null;
                        }),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: blocked ? null : _save,
                        icon: const Icon(Icons.save_outlined),
                        label: Text(_saving ? 'Saving…' : 'Save Transcript'),
                      ),
                      OutlinedButton.icon(
                        onPressed:
                            blocked || _text.text.trim().isEmpty
                                ? null
                                : _summarize,
                        icon: const Icon(Icons.auto_awesome_outlined),
                        label: Text(
                          _summarizing ? 'Generating…' : 'Generate AI Summary',
                        ),
                      ),
                      TextButton(
                        onPressed:
                            blocked
                                ? null
                                : () async {
                                  if (_dirty && !await _confirmDiscard()) {
                                    return;
                                  }
                                  if (!mounted) return;
                                  setState(() {
                                    _reviewReady = false;
                                    _dirty = false;
                                    _savedId = null;
                                    _summary = null;
                                    _text.clear();
                                  });
                                  _recording.discard();
                                },
                        child: const Text('Discard'),
                      ),
                    ],
                  ),
                  if (_summary != null)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: SelectableText(_summary!),
                      ),
                    ),
                  const SizedBox(height: 12),
                  const Text(
                    'Saved transcripts stay in this account’s local library. Summary generation runs only when requested, through the separately configured model.',
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _recording.removeListener(_changed);
    _api.dispose();
    _url.dispose();
    _token.dispose();
    _title.dispose();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }
}
