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
  bool _disposed = false;
  bool _valid(int generation) => !_disposed && generation == _generation;

  Future<void> refresh() async {
    final generation = ++_generation;
    loading = true;
    error = null;
    problems.clear();
    done = 0;
    notifyListeners();
    try {
      final next = await (loadLibrary?.call() ?? source.load(userId));
      if (!_valid(generation)) return;
      for (final unit in next.units) {
        unit.fingerprint = '${recognizer.version}:${unit.fingerprint}';
      }
      library = next;
      total = next.units.length;
      loading = false;
      indexing = true;
      notifyListeners();
      // First publish all typed content and cached OCR. Heavy recognition starts
      // only after existing search results are available across the library.
      final pending = <SearchUnit>[];
      for (final unit in next.units) {
        final cached = await source.cached(userId, unit);
        if (!_valid(generation)) return;
        if (cached == null) {
          pending.add(unit);
        } else {
          unit.text = [...unit.text, ...cached];
          done++;
        }
      }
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
        error = 'Could not load your notes. Please try again.';
      }
    } finally {
      if (_valid(generation)) {
        loading = false;
        indexing = false;
        notifyListeners();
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
  const SearchDestination(this.documentId, this.sheetId);
  final String documentId, sheetId;
}

final searchDestinationProvider = StateProvider<SearchDestination?>(
  (ref) => null,
);
