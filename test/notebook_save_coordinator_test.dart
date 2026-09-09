import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/notebook_element.dart';
import 'package:jm_notes/services/notebook_save_coordinator.dart';

List<NotebookElement> draft(String id) => [
  TextElement(id: id, x: 0, y: 0, width: .5, height: .2, zIndex: 1, text: id),
];

void main() {
  test('failed writes remain pending and retry saves the same draft', () async {
    var fail = true;
    final saved = <String>[];
    final saves = NotebookSaveCoordinator(
      write: (id, elements) async {
        if (fail) throw StateError('Disk unavailable');
        saved.add(elements.single.id);
      },
    );
    saves.stage('page-1', draft('important notes'));
    expect(await saves.flush(), false);
    expect(saves.hasPendingEdits, true);
    expect(saves.error, isNotNull);
    fail = false;
    expect(await saves.flush(), true);
    expect(saved, ['important notes']);
    expect(saves.hasPendingEdits, false);
    expect(saves.error, isNull);
    saves.dispose();
  });

  test(
    'rapid edits and page switches never cross page IDs or drop newer edits',
    () async {
      final gate = Completer<void>();
      final saved = <String>[];
      var writes = 0;
      final saves = NotebookSaveCoordinator(
        write: (id, elements) async {
          if (writes++ == 0) await gate.future;
          saved.add('$id:${elements.single.id}');
        },
      );
      saves.stage('page-1', draft('first'));
      final flush = saves.flush();
      saves.stage('page-2', draft('second page'));
      saves.stage('page-1', draft('newest'));
      gate.complete();
      expect(await flush, true);
      expect(saved, ['page-1:first', 'page-1:newest', 'page-2:second page']);
      saves.dispose();
    },
  );

  test('one failed page does not prevent other pages from saving', () async {
    var fail = true;
    final saved = <String>[];
    final saves = NotebookSaveCoordinator(
      write: (id, _) async {
        if (id == 'page-1' && fail) throw StateError('Unavailable');
        saved.add(id);
      },
    );
    saves.stage('page-1', draft('a'));
    saves.stage('page-2', draft('b'));
    expect(await saves.flush(), false);
    expect(saved, ['page-2']);
    expect(saves.pendingFor('page-1'), isNotNull);
    fail = false;
    await saves.flush();
    saves.dispose();
  });

  test('disposing with a pending debounce still writes the draft', () async {
    final saved = Completer<String>();
    final saves = NotebookSaveCoordinator(
      write: (id, elements) async {
        saved.complete('$id:${elements.single.id}');
      },
    );
    saves.stage('page-1', draft('last stroke'));
    saves.dispose();
    expect(await saved.future, 'page-1:last stroke');
  });
}
