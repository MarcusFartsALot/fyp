import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/ai_notes_config.dart';
import '../../data/ai_notes.dart';
import '../../services/ai_notes_client.dart';
import '../../services/ai_notes_connection.dart';
import '../../services/bart_comparison_service.dart';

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
                ? 'Your account changed. Reopen Summarize Notes.'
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
                    generateBartNotes(text, transport: _transport));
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
      setState(() {});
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
            _error = 'Your account changed. Reopen Summarize Notes.';
          }
        });
      }
    }
  }

  static const _criteria = {
    'faithfulness': (
      'Source consistency',
      '40%',
      'Claims agree with the source.',
    ),
    'coverage': ('Coverage', '30%', 'Key points and caveats are included.'),
    'clarity': ('Clarity', '20%', 'The notes are easy to follow.'),
    'concision': (
      'Concision',
      '10%',
      'The notes avoid padding and repetition.',
    ),
  };

  static const _references = {
    'SummEval · Fabbri et al. (2021)':
        'https://aclanthology.org/2021.tacl-1.24/',
    'G-Eval · Liu et al. (2023)':
        'https://aclanthology.org/2023.emnlp-main.153/',
    'LLM-as-a-judge · Zheng et al. (2023)': 'https://arxiv.org/abs/2306.05685',
  };

  bool _validRating(Object? rating) =>
      rating is Map &&
      rating['reason'] is String &&
      rating['total'] is num &&
      _criteria.keys.every((key) => rating[key] is int);

  Widget _output(String name, String text) => Card(
    margin: const EdgeInsets.only(top: 8),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$name summary', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          SelectableText(text),
        ],
      ),
    ),
  );

  Widget _scoreCard(Map<String, dynamic> verdict) {
    final ratings = verdict['ratings'] as Map;
    final qwen = ratings['Qwen'] as Map;
    final bart = ratings['BART'] as Map;
    final theme = Theme.of(context);
    final tied = verdict['winner'] == 'Tie';
    String overall(Map rating) =>
        '${(rating['total'] as num).toStringAsFixed(1)} / 10';
    TableRow row(
      String label,
      String left,
      String right, {
      bool emphasis = false,
      int? higherColumn,
    }) {
      final style =
          emphasis ? theme.textTheme.titleSmall : theme.textTheme.bodyMedium;
      return TableRow(
        decoration:
            emphasis
                ? BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                )
                : null,
        children: [
          for (final (index, value) in [label, left, right].indexed)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color:
                      index == higherColumn
                          ? theme.colorScheme.primaryContainer
                          : null,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    value,
                    style:
                        index == higherColumn
                            ? style?.copyWith(
                              color: theme.colorScheme.onPrimaryContainer,
                              fontWeight: FontWeight.w700,
                            )
                            : style,
                    textAlign: index == 0 ? TextAlign.start : TextAlign.center,
                  ),
                ),
              ),
            ),
        ],
      );
    }

    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Score comparison', style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Table(
                border: TableBorder(
                  horizontalInside: BorderSide(
                    color: theme.colorScheme.outlineVariant,
                  ),
                ),
                columnWidths: const {0: FlexColumnWidth(1.8)},
                defaultColumnWidth: const FlexColumnWidth(),
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  row('Criterion', 'Qwen', 'BART', emphasis: true),
                  for (final criterion in _criteria.entries)
                    row(
                      criterion.value.$1,
                      '${qwen[criterion.key]} / 5',
                      '${bart[criterion.key]} / 5',
                      higherColumn: switch ((qwen[criterion.key] as int)
                          .compareTo(bart[criterion.key] as int)) {
                        > 0 => 1,
                        < 0 => 2,
                        _ => null,
                      },
                    ),
                  row(
                    'Weighted total',
                    overall(qwen),
                    overall(bart),
                    emphasis: true,
                    higherColumn:
                        tied
                            ? null
                            : verdict['winner'] == 'Qwen'
                            ? 1
                            : 2,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (tied) ...[
              Text('Same overall score', style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                'Both summaries earned ${overall(qwen)} on this source. Individual criteria can still differ.',
              ),
            ] else
              Text(verdict['explanation'] as String),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              leading: const Icon(Icons.rate_review_outlined),
              childrenPadding: const EdgeInsets.only(bottom: 8),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              title: const Text('Judge’s notes'),
              children: [
                Text('Qwen', style: theme.textTheme.titleSmall),
                Text(qwen['reason'] as String),
                const SizedBox(height: 8),
                Text('BART', style: theme.textTheme.titleSmall),
                Text(bart['reason'] as String),
              ],
            ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              leading: const Icon(Icons.info_outline),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              title: const Text('How scores are calculated'),
              children: [
                Text('Judge · ${verdict['judge']}'),
                const SizedBox(height: 8),
                const Text(
                  'The judge scores each summary separately against the same source, with the model names hidden. '
                  'Each criterion is rated out of 5 and contributes to a weighted score out of 10.',
                ),
                const SizedBox(height: 8),
                for (final (label, weight, description) in _criteria.values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text('$label ($weight). $description'),
                  ),
                const SizedBox(height: 8),
                const Text(
                  'This app uses a custom study-note rubric informed by the research below. '
                  'These scores reflect the judge’s assessment of this source.',
                ),
                for (final reference in _references.entries)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: () => _openReference(reference.value),
                      child: Text(reference.key),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openReference(String url) async {
    if (await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication) ||
        !mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Could not open the reference')),
    );
  }

  Widget _sourceField() => TextField(
    controller: _source,
    enabled: !_busy,
    minLines: 3,
    maxLines: 8,
    decoration: const InputDecoration(
      labelText: 'Shared source text',
      border: OutlineInputBorder(),
    ),
    onChanged: (_) => setState(_resetSource),
  );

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
          if (_sourceKind != null && _verdict == null) ...[
            const SizedBox(height: 16),
            _sourceField(),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _busy || _source.text.trim().isEmpty ? null : _run,
              icon: const Icon(Icons.compare_arrows_rounded),
              label: Text(
                _busy
                    ? (_bart != null && _qwen != null
                        ? 'Scoring summaries…'
                        : 'Generating summaries…')
                    : _bart != null && _qwen != null
                    ? 'Retry evaluation'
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
          if (_verdict case final verdict?) _scoreCard(verdict),
          if (_qwen != null || _bart != null)
            Padding(
              padding: const EdgeInsets.only(top: 20),
              child: Text(
                'Generated summaries',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          if (_qwen != null) _output('Qwen', _qwen!.markdown),
          if (_bart != null) _output('BART', _bart!),
          if (_verdict != null)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Review source text'),
              children: [
                SelectableText(_source.text),
                TextButton(
                  onPressed: () => setState(_resetSource),
                  child: const Text('Edit source text'),
                ),
              ],
            ),
        ],
      ),
    ),
  );
}
