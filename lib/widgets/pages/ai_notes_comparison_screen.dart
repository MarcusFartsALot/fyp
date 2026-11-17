import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../config/ai_notes_config.dart';
import '../../data/ai_notes.dart';
import '../../services/ai_notes_client.dart';
import '../../services/ai_notes_connection.dart';
import '../../services/notebook_notes_service.dart';

class AiNotesComparisonScreen extends StatefulWidget {
  const AiNotesComparisonScreen({
    super.key,
    required this.documentId,
    required this.userId,
    required this.title,
    required this.session,
    required this.pickImages,
    required this.pickRecordings,
    this.summarizeWithBart,
    this.summarizeWithQwen,
    this.evaluate,
  });

  final String documentId, userId, title;
  final AiNotesSession? Function() session;
  final Future<String?> Function(BuildContext) pickImages, pickRecordings;
  final Future<String> Function(String)? summarizeWithBart;
  final Future<AiNotesResult> Function(String)? summarizeWithQwen;
  final Future<Map<String, dynamic>> Function(Map<String, Object?>)? evaluate;

  @override
  State<AiNotesComparisonScreen> createState() =>
      _AiNotesComparisonScreenState();
}

class _AiNotesComparisonScreenState extends State<AiNotesComparisonScreen> {
  static const _maxSource = 40000;
  final _source = TextEditingController();
  final _transport =
      HttpClient()..connectionTimeout = const Duration(seconds: 12);
  AiNotesConnection? _connection;
  String? _sourceKind, _bart, _error;
  AiNotesResult? _qwen;
  Map<String, dynamic>? _verdict;
  bool _busy = false;

  @override
  void dispose() {
    _transport.close(force: true);
    unawaited(_connection?.close());
    _source.dispose();
    super.dispose();
  }

  bool get _isOwner => widget.session()?.userId == widget.userId;

  void _resetSource() {
    _bart = null;
    _qwen = null;
    _verdict = null;
    _error = null;
  }

  Future<void> _pick(String kind) async {
    final text = await (kind == 'images'
        ? widget.pickImages
        : widget.pickRecordings)(context);
    if (!mounted || !_isOwner || text == null) return;
    setState(() {
      _sourceKind = kind;
      _source.text = text.trim();
      _resetSource();
    });
  }

  Future<AiNotesResult> _generateQwen(String text) async {
    final connection =
        _connection = AiNotesConnection(
          createClient:
              (endpoint) => AiNotesClient(
                endpoint: endpoint,
                ownerId: widget.userId,
                session: widget.session,
              ),
        );
    try {
      final endpoints = await AiNotesConfig.loadEndpoints();
      final client = await connection.connect(endpoints);
      return await client.summarize(
        documentId: widget.documentId,
        title: widget.title,
        sources: [text],
      );
    } finally {
      await connection.close();
      if (identical(connection, _connection)) _connection = null;
    }
  }

  Future<void> _run() async {
    if (_busy || _verdict != null || _sourceKind == null) return;
    final text = _source.text.trim();
    if (!_isOwner || text.isEmpty || text.length > _maxSource) {
      setState(() {
        _error =
            !_isOwner
                ? 'Your account changed. Reopen AI summarize.'
                : 'Use between 1 and 40,000 characters for both models.';
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    final failed = <String>[];
    Future<void> generate(String model, Future<void> Function() task) async {
      try {
        await task();
      } catch (error) {
        final detail = switch (error) {
          FormatException(:final message) => message,
          AiNotesException(:final message) => message,
          _ => 'Check that the model service is running, then retry.',
        };
        failed.add('$model · $detail');
      }
    }

    try {
      await Future.wait([
        if (_bart == null)
          generate('BART', () async {
            _bart =
                await (widget.summarizeWithBart?.call(text) ??
                    generateNotebookNotes(text, transport: _transport));
          }),
        if (_qwen == null)
          generate('Qwen', () async {
            _qwen = await (widget.summarizeWithQwen ?? _generateQwen)(text);
          }),
      ]);
      if (!mounted || !_isOwner) return;
      if (failed.isNotEmpty) {
        _error = failed.join('\n');
        return;
      }
      final request = <String, Object?>{
        'source': text,
        'bart': _bart!,
        'qwen': _qwen!.markdown,
      };
      final response =
          await (widget.evaluate?.call(request) ??
              judgeComparison(request, transport: _transport));
      if (!mounted || !_isOwner) return;
      final ratings = response['ratings'];
      if (!const {'BART', 'Qwen', 'Tie'}.contains(response['winner']) ||
          response['explanation'] is! String ||
          response['judge'] is! String ||
          ratings is! Map ||
          !_validRating(ratings['BART']) ||
          !_validRating(ratings['Qwen'])) {
        throw const FormatException('The judge returned incomplete scores.');
      }
      _verdict = response;
    } catch (error) {
      _error =
          error is FormatException
              ? error.message
              : 'Your summaries are ready. Could not reach the judge. Tap Retry evaluation.';
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          if (!_isOwner) {
            _bart = null;
            _qwen = null;
            _verdict = null;
            _error = 'Your account changed. Reopen AI summarize.';
          }
        });
      }
    }
  }

  static const _criteria = {
    'faithfulness': 'Faithfulness',
    'coverage': 'Coverage',
    'clarity': 'Clarity',
    'concision': 'Concision',
  };

  bool _validRating(Object? rating) =>
      rating is Map &&
      rating['reason'] is String &&
      rating['total'] is num &&
      _criteria.keys.every((key) => rating[key] is int);

  Widget _output(String name, String text) {
    final scores = (_verdict?['ratings'] as Map?)?[name] as Map?;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name, style: Theme.of(context).textTheme.titleMedium),
            if (scores is Map) ...[
              Text('${(scores['total'] as num).toStringAsFixed(1)} / 10'),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  for (final criterion in _criteria.entries)
                    Text('${criterion.value} ${scores[criterion.key]}/5'),
                ],
              ),
              const SizedBox(height: 8),
              Text(scores['reason'] as String),
            ],
            const SizedBox(height: 8),
            SelectableText(text),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Comparison')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'Compare BART and Qwen',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                avatar: const Icon(Icons.photo_library_outlined),
                label: const Text('From images'),
                selected: _sourceKind == 'images',
                onSelected: _busy ? null : (_) => _pick('images'),
              ),
              ChoiceChip(
                avatar: const Icon(Icons.mic_none_rounded),
                label: const Text('From recordings'),
                selected: _sourceKind == 'recordings',
                onSelected: _busy ? null : (_) => _pick('recordings'),
              ),
            ],
          ),
          if (_sourceKind != null) ...[
            const SizedBox(height: 16),
            TextField(
              controller: _source,
              enabled: !_busy,
              minLines: 3,
              maxLines: 8,
              decoration: const InputDecoration(
                labelText: 'Shared source text',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(_resetSource),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed:
                  _busy || _verdict != null || _source.text.trim().isEmpty
                      ? null
                      : _run,
              icon: const Icon(Icons.compare_arrows_rounded),
              label: Text(
                _busy
                    ? 'Comparing…'
                    : _bart != null && _qwen != null
                    ? (_verdict == null
                        ? 'Retry evaluation'
                        : 'Comparison complete')
                    : 'Run comparison',
              ),
            ),
          ],
          if (_busy)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: LinearProgressIndicator(),
            ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (_bart != null) _output('BART', _bart!),
          if (_qwen != null) _output('Qwen', _qwen!.markdown),
          if (_verdict case final verdict?)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      verdict['winner'] == 'Tie'
                          ? 'Tie on this source'
                          : "${verdict['winner']} scored higher",
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(verdict['explanation'] as String),
                    const SizedBox(height: 8),
                    Text('Judge · ${verdict['judge']}'),
                    const Text(
                      'AI assessment for this source. Check the reasons against the shared text.',
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
