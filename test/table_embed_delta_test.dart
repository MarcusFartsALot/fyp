import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/table_embed_model.dart';

void main() {
  test('Quill stores a custom table embed and keeps a paragraph after it', () {
    const tableType = 'jm_notes_table';
    final controller = quill.QuillController.basic();
    final table = {
      'id': 'table-id',
      'rows': [
        ['first cell', 'second cell'],
      ],
    };

    controller.replaceText(
      0,
      0,
      quill.BlockEmbed.custom(
        quill.CustomBlockEmbed(tableType, jsonEncode(table)),
      ),
      const TextSelection.collapsed(offset: 1),
    );

    final operations = controller.document.toDelta().toJson();
    final embedInsert =
        Map<String, dynamic>.from(operations.first['insert'] as Map);
    final customPayload = Map<String, dynamic>.from(
      jsonDecode(embedInsert[quill.BlockEmbed.customType] as String) as Map,
    );
    final restoredTable = Map<String, dynamic>.from(
      jsonDecode(customPayload[tableType] as String) as Map,
    );

    expect(restoredTable, table);
    expect(operations.last['insert'], '\n');
    expect(controller.document.length, 2);
    controller.dispose();
  });

  test('production codec normalizes ragged and non-string cells', () {
    final table = JMTableEmbedData.tryFromData({
      'id': 42,
      'rows': [
        [1, null],
        ['three'],
      ],
    });

    expect(table, isNotNull);
    expect(table!.id, '42');
    expect(table.rows, [
      ['1', ''],
      ['three', ''],
    ]);
  });

  test('normalization assigns one stable ID to a table without an ID', () {
    final operations = <dynamic>[
      {
        'insert': {
          quill.BlockEmbed.customType: jsonEncode({
            jmNotesTableEmbedType: jsonEncode({
              'rows': [
                ['value'],
              ],
            }),
          }),
        },
      },
      {'insert': '\n'},
    ];

    final once = normalizeJMTableDelta(operations);
    final twice = normalizeJMTableDelta(once);
    final firstTable = JMTableEmbedData.tryFromDeltaInsert(
      (once.first as Map)['insert'],
    );
    final secondTable = JMTableEmbedData.tryFromDeltaInsert(
      (twice.first as Map)['insert'],
    );

    expect(firstTable!.id, isNotEmpty);
    expect(secondTable!.id, firstTable.id);
  });

  test('normalization pads an empty legacy row', () {
    final table = JMTableEmbedData.tryFromData({
      'id': 'legacy',
      'rows': [
        <dynamic>[],
        ['value'],
      ],
    });

    expect(table, isNotNull);
    expect(table!.rows, [
      [''],
      ['value'],
    ]);
  });

  test('normalization repairs duplicate table IDs independently', () {
    const first = JMTableEmbedData(
      id: 'duplicate',
      rows: [
        ['first'],
      ],
    );
    const second = JMTableEmbedData(
      id: 'duplicate',
      rows: [
        ['second'],
      ],
    );
    Map<String, dynamic> operationFor(JMTableEmbedData table) => {
          'insert': {
            quill.BlockEmbed.customType: jsonEncode({
              jmNotesTableEmbedType: jsonEncode(table.toJson()),
            }),
          },
        };

    final normalized = normalizeJMTableDelta([
      operationFor(first),
      operationFor(second),
      {'insert': '\n'},
    ]);
    final firstRestored = JMTableEmbedData.tryFromDeltaInsert(
      (normalized[0] as Map)['insert'],
    );
    final secondRestored = JMTableEmbedData.tryFromDeltaInsert(
      (normalized[1] as Map)['insert'],
    );

    expect(firstRestored!.id, 'duplicate');
    expect(secondRestored!.id, isNot('duplicate'));
    expect(secondRestored.rows.single.single, 'second');
  });

  test('live ID repair stays out of the user Undo stack', () {
    const original = JMTableEmbedData(
      id: 'duplicate',
      rows: [
        ['original'],
      ],
    );
    const pasted = JMTableEmbedData(
      id: 'duplicate',
      rows: [
        ['pasted'],
      ],
    );
    final controller = quill.QuillController(
      document: quill.Document.fromJson([
        {
          'insert': {
            quill.BlockEmbed.customType: jsonEncode({
              jmNotesTableEmbedType: jsonEncode(original.toJson()),
            }),
          },
        },
        {'insert': '\n'},
      ]),
      selection: const TextSelection.collapsed(offset: 1),
    );
    addTearDown(controller.dispose);

    insertJMTable(controller, pasted);
    final historyLengthBeforeRepair =
        controller.document.history.stack.undo.length;
    expect(repairJMTableIdsInController(controller), isTrue);
    expect(
      controller.document.history.stack.undo.length,
      historyLengthBeforeRepair,
    );
    expect(
      controller.document
          .toDelta()
          .toJson()
          .map((operation) => JMTableEmbedData.tryFromDeltaInsert(
                (operation as Map)['insert'],
              ))
          .whereType<JMTableEmbedData>()
          .map((table) => table.id)
          .toSet()
          .length,
      2,
    );

    controller.undo();
    final remainingTables = controller.document
        .toDelta()
        .toJson()
        .map((operation) => JMTableEmbedData.tryFromDeltaInsert(
              (operation as Map)['insert'],
            ))
        .whereType<JMTableEmbedData>()
        .toList();
    expect(remainingTables, hasLength(1));
    expect(remainingTables.single.rows.single.single, 'original');
  });

  test('replacing table rows neither duplicates the embed nor breaks Undo', () {
    const original = JMTableEmbedData(
      id: 'table-id',
      rows: [
        ['before'],
      ],
    );
    final controller = quill.QuillController(
      document: quill.Document.fromJson([
        {
          'insert': {
            quill.BlockEmbed.customType: jsonEncode({
              jmNotesTableEmbedType: jsonEncode(original.toJson()),
            }),
          },
        },
        {'insert': '\n'},
      ]),
      selection: const TextSelection.collapsed(offset: 1),
    );
    addTearDown(controller.dispose);

    replaceJMTableAt(
      controller,
      offset: 0,
      table: original.copyWith(rows: [
        ['after'],
      ]),
    );

    List<JMTableEmbedData> tables() => controller.document
        .toDelta()
        .toJson()
        .map((operation) => JMTableEmbedData.tryFromDeltaInsert(
              (operation as Map)['insert'],
            ))
        .whereType<JMTableEmbedData>()
        .toList();

    expect(tables(), hasLength(1));
    expect(tables().single.rows.single.single, 'after');
    controller.undo();
    expect(tables(), hasLength(1));
    expect(tables().single.rows.single.single, 'before');
  });

  test('table projection has no phantom blank line', () {
    const table = JMTableEmbedData(
      id: 'table-id',
      rows: [
        ['A', 'B'],
        ['C', 'D'],
      ],
    );
    final operations = <dynamic>[
      {'insert': 'Before\n'},
      {
        'insert': {
          quill.BlockEmbed.customType: jsonEncode({
            jmNotesTableEmbedType: jsonEncode(table.toJson()),
          }),
        },
      },
      {'insert': '\nAfter\n'},
    ];

    expect(
      plainTextFromJMEditorDelta(operations),
      'Before\nA\tB\nC\tD\nAfter\n',
    );
  });

  test('annotation range after a table maps to projected plain text', () {
    const table = JMTableEmbedData(
      id: 'table-id',
      rows: [
        ['A', 'B'],
        ['C', 'D'],
      ],
    );
    final operations = <dynamic>[
      {'insert': 'Before\n'},
      {
        'insert': {
          quill.BlockEmbed.customType: jsonEncode({
            jmNotesTableEmbedType: jsonEncode(table.toJson()),
          }),
        },
      },
      {'insert': '\nAfter\n'},
    ];
    final range = projectedJMTextRange(
      operations,
      start: 9,
      end: 14,
    );
    final projected = plainTextFromJMEditorDelta(operations);

    expect(projected.substring(range.start, range.end), 'After');
  });

  test('production insert replaces forward and reverse selections', () {
    for (final selection in const [
      TextSelection(baseOffset: 0, extentOffset: 5),
      TextSelection(baseOffset: 5, extentOffset: 0),
    ]) {
      final controller = quill.QuillController.basic();
      controller.replaceText(
        0,
        0,
        'hello world',
        const TextSelection.collapsed(offset: 11),
      );
      controller.updateSelection(selection, quill.ChangeSource.local);

      insertJMTable(
        controller,
        const JMTableEmbedData(
          id: 'replacement',
          rows: [
            ['cell'],
          ],
        ),
      );

      final operations = controller.document.toDelta().toJson();
      expect(controller.document.toPlainText(), isNot(contains('hello')));
      expect(
        operations.any(
          (operation) =>
              JMTableEmbedData.tryFromDeltaInsert(
                operation['insert'],
              ) !=
              null,
        ),
        isTrue,
      );
      expect(operations.last['insert'], endsWith('\n'));
      controller.dispose();
    }
  });

  test('malformed table payloads stay non-throwing', () {
    expect(JMTableEmbedData.tryFromData(null), isNull);
    expect(JMTableEmbedData.tryFromData({'rows': []}), isNull);
    expect(
      JMTableEmbedData.tryFromDeltaInsert({
        quill.BlockEmbed.customType: '{not json',
      }),
      isNull,
    );
  });
}
