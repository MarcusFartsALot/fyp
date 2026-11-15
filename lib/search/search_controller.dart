import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../local/local_database.dart';
import 'search_models.dart';
import 'search_recognizer.dart';
import 'search_source.dart';
import 'search_issue.dart';

class SearchPageProblem {
  const SearchPageProblem(this.unit, this.issues);
  final SearchUnit unit;
  final List<SearchIssue> issues;
}

final searchSourceProvider = Provider<SearchSource>(
  (ref) => LocalSearchSource(LocalDatabase.instance),
);
final searchRecognizerProvider = Provider.autoDispose<SearchRecognizer>(
  (ref) => MlKitSearchRecognizer(),
);
final librarySearchProvider = ChangeNotifierProvider.autoDispose
    .family<LibrarySearchController, String>(
      (ref, userId) => LibrarySearchController(
        userId,
        ref.read(searchSourceProvider),
        ref.watch(searchRecognizerProvider),
      )..refresh(),
    );

class LibrarySearchController extends ChangeNotifier {
  LibrarySearchController(
    this.userId,
    this.source,
    this.recognizer, {
    this.loadLibrary,
  });
  final String userId;
  final SearchSource source;
  final Future<SearchLibrary> Function()? loadLibrary;
  final SearchRecognizer recognizer;
  SearchLibrary library = const SearchLibrary([], []);
  bool loading = true, indexing = false;
  int done = 0, total = 0;
  final List<SearchPageProblem> problems = [];
  int get incomplete => problems.length;
  String? error;
  int _generation = 0;
  bool _refreshing = false;
  bool _refreshQueued = false;
  bool _disposed = false;
  bool _valid(int generation) => !_disposed && generation == _generation;

  void requestRefresh() {
    if (_refreshing) {
      _refreshQueued = true;
    } else {
      refresh();
    }
  }

  Future<void> refresh() async {
    final generation = ++_generation;
    _refreshing = true;
    _refreshQueued = false;
    loading = library.items.isEmpty;
    error = null;
    problems.clear();
    done = 0;
    notifyListeners();
    try {
      final next = await (loadLibrary?.call() ?? source.load(userId));
      if (!_valid(generation)) return;
      final visualUnits = next.units.where((u) => u.needsRecognition).toList();
      for (final unit in visualUnits) {
        unit.fingerprint = '${recognizer.version}:${unit.fingerprint}';
      }
      final cached = await source.cachedForUnits(userId, visualUnits);
      if (!_valid(generation)) return;
      final pending = <SearchUnit>[];
      for (final unit in visualUnits) {
        final text = cached[unit.id];
        if (text == null) {
          pending.add(unit);
        } else {
          unit.text = [...unit.text, ...text];
        }
      }
      library = next;
      total = visualUnits.length;
      done = total - pending.length;
      loading = false;
      indexing = pending.isNotEmpty;
      notifyListeners();
      for (final unit in pending) {
        if (!_valid(generation)) return;
        final issues = <SearchIssue>{};
        RecognitionResult? result;
        try {
          result = await recognizer.recognize(unit);
          if (!_valid(generation)) return;
          unit.text = [...unit.text, ...result.text];
          issues.addAll(result.issues);
          if (!result.complete && issues.isEmpty) {
            issues.add(SearchIssue.unknown);
          }
        } catch (error) {
          issues.add(classifySearchError(error, SearchIssue.unknown));
        }
        if (!_valid(generation)) return;
        if (result != null) {
          try {
            await source.save(
              userId,
              unit,
              result.text,
              result.preview,
              complete: result.complete,
            );
            unit.previewRevision++;
          } catch (_) {
            issues.add(SearchIssue.cache);
          }
        }
        if (!_valid(generation)) return;
        if (issues.isNotEmpty) {
          problems.add(SearchPageProblem(unit, issues.toList()));
          if (kDebugMode) {
            debugPrint(
              'Search index page=${unit.id}: ${issues.map((i) => i.name).join(', ')}',
            );
          }
        }
        done++;
        notifyListeners();
        await Future<void>.delayed(Duration.zero);
      }
    } catch (_) {
      if (_valid(generation)) {
        error = 'Could not load your notes; please try again';
      }
    } finally {
      if (_valid(generation)) {
        _refreshing = false;
        loading = false;
        indexing = false;
        notifyListeners();
        if (_refreshQueued && _valid(generation)) refresh();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    super.dispose();
  }
}

class SearchDestination {
  const SearchDestination(
    this.documentId,
    this.sheetId, {
    this.query = '',
    this.title = false,
    this.bounds = const [],
    this.imagePath,
    this.occurrenceIndex = 0,
    this.tableIndex,
    this.imageIndex,
    this.notebookTextId,
  });
  final String documentId, query;
  final String? sheetId, imagePath;
  final String? notebookTextId;
  final int occurrenceIndex;
  final int? tableIndex, imageIndex;
  final bool title;
  final List<Rect> bounds;
}

final searchDestinationProvider = StateProvider<SearchDestination?>(
  (ref) => null,
);
