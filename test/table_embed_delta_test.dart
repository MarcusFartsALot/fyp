import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_test/flutter_test.dart';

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
}
