import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_quill/quill_delta.dart' as quill_delta;
import 'package:uuid/uuid.dart';

const jmNotesTableEmbedType = 'jm_notes_table';

/// Validated, rectangular data stored inside a custom Quill table embed.
class JMTableEmbedData {
  const JMTableEmbedData({
    required this.id,
    required this.rows,
    this.isColumns = false,
    this.columnWeights = const [],
    this.cellColors = const {},
    this.showBorders = true,
    this.compact = false,
  });

  final String id;
  final List<List<String>> rows;
  final bool isColumns;
  final List<double> columnWeights;
  final Map<String, int> cellColors;
  final bool showBorders;
  final bool compact;

  int get columnCount => rows.isEmpty ? 0 : rows.first.length;

  factory JMTableEmbedData.empty({
    required int rowCount,
    required int columnCount,
    String? id,
  }) {
    if (rowCount < 1 || columnCount < 1) {
      throw ArgumentError('A table requires at least one row and column.');
    }
    return JMTableEmbedData(
      id: id ?? const Uuid().v4(),
      rows: List.generate(
        rowCount,
        (_) => List<String>.filled(columnCount, ''),
      ),
    );
  }

  static JMTableEmbedData? tryFromData(Object? value) {
    if (value is! Map) return null;
    final map = Map<Object?, Object?>.from(value);
    final rawRows = map['rows'];
    if (rawRows is! List || rawRows.isEmpty) return null;

    final decodedRows = <List<String>>[];
    var columnCount = 0;
    for (final rawRow in rawRows) {
      if (rawRow is! List) return null;
      final row = rawRow
          .map((cell) => cell == null ? '' : cell.toString())
          .toList(growable: true);
      if (row.length > columnCount) columnCount = row.length;
      decodedRows.add(row);
    }
    if (columnCount == 0) return null;

    for (final row in decodedRows) {
      if (row.length < columnCount) {
        row.addAll(List<String>.filled(columnCount - row.length, ''));
      }
    }
    final rawId = map['id']?.toString().trim();
    return JMTableEmbedData(
      // Parsing must be side-effect free. Normalization assigns a UUID and
      // serializes it once, instead of creating a different ID on every read.
      id: rawId ?? '',
      isColumns: map['isColumns'] == true,
      columnWeights:
          (map['columnWeights'] is List
                  ? map['columnWeights'] as List
                  : const [])
              .map((v) => v is num && v.isFinite && v > 0 ? v.toDouble() : 1.0)
              .toList(),
      cellColors:
          map['cellColors'] is Map
              ? {
                for (final entry in (map['cellColors'] as Map).entries)
                  if (entry.value is int)
                    entry.key.toString(): entry.value as int,
              }
              : const {},
      showBorders: map['showBorders'] != false,
      compact: map['compact'] == true,
      rows: decodedRows
          .map((row) => List<String>.unmodifiable(row))
          .toList(growable: false),
    );
  }

  static JMTableEmbedData? tryFromDeltaInsert(Object? insert) {
    if (insert is! Map) return null;
    try {
      final insertMap = Map<String, dynamic>.from(insert);
      final directData = insertMap[jmNotesTableEmbedType];
      if (directData is String) {
        return tryFromData(jsonDecode(directData));
      }

      final customData = insertMap[quill.BlockEmbed.customType];
      if (customData is! String) return null;
      final customMap = jsonDecode(customData);
      if (customMap is! Map) return null;
      final tableData = customMap[jmNotesTableEmbedType];
      if (tableData is! String) return null;
      return tryFromData(jsonDecode(tableData));
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'rows': rows.map((row) => List<String>.from(row)).toList(),
    if (isColumns) 'isColumns': true,
    if (columnWeights.isNotEmpty) 'columnWeights': columnWeights,
    if (cellColors.isNotEmpty) 'cellColors': cellColors,
    if (!showBorders) 'showBorders': false,
    if (compact) 'compact': true,
  };

  JMTableEmbedData copyWith({
    String? id,
    List<List<String>>? rows,
    bool? isColumns,
    List<double>? columnWeights,
    Map<String, int>? cellColors,
    bool? showBorders,
    bool? compact,
  }) {
    return JMTableEmbedData(
      id: id ?? this.id,
      isColumns: isColumns ?? this.isColumns,
      columnWeights: columnWeights ?? this.columnWeights,
      cellColors: cellColors ?? this.cellColors,
      showBorders: showBorders ?? this.showBorders,
      compact: compact ?? this.compact,
      rows: (rows ?? this.rows)
          .map((row) => List<String>.unmodifiable(row))
          .toList(growable: false),
    );
  }

  JMTableEmbedData withUniqueId() => copyWith(id: const Uuid().v4());

  String get projectedText => rows.map((row) => row.join('\t')).join('\n');

  /// Structural edits remap cell styling along with the cell content.
  JMTableEmbedData insertAxis({required bool column, required int index}) {
    final next = rows.map((r) => r.toList()).toList();
    final at = index.clamp(0, column ? columnCount : rows.length);
    if (column) {
      for (final row in next) {
        row.insert(at, '');
      }
    } else {
      next.insert(at, List.filled(columnCount, ''));
    }
    return copyWith(
      rows: next,
      columnWeights: const [],
      cellColors: _remapColors(column, at, false),
    );
  }

  JMTableEmbedData? removeAxis({required bool column, required int index}) {
    if ((column ? columnCount : rows.length) <= 1) return null;
    final next = rows.map((r) => r.toList()).toList();
    final at = index.clamp(0, (column ? columnCount : rows.length) - 1);
    if (column) {
      for (final row in next) {
        row.removeAt(at);
      }
    } else {
      next.removeAt(at);
    }
    return copyWith(
      rows: next,
      columnWeights: const [],
      cellColors: _remapColors(column, at, true),
    );
  }

  Map<String, int> _remapColors(bool column, int at, bool remove) {
    final result = <String, int>{};
    for (final entry in cellColors.entries) {
      final parts = entry.key.split(':').map(int.tryParse).toList();
      if (parts.length != 2 || parts.contains(null)) continue;
      var r = parts[0]!;
      var c = parts[1]!;
      final value = column ? c : r;
      if (remove && value == at) continue;
      if (value >= at) {
        if (column) {
          c += remove ? -1 : 1;
        } else {
          r += remove ? -1 : 1;
        }
      }
      result['$r:$c'] = entry.value;
    }
    return result;
  }

  /// Reducing a column layout preserves text from removed columns.
  JMTableEmbedData withColumnLayout(List<double> weights) {
    final cells = rows.expand((r) => r).toList();
    while (cells.length < weights.length) {
      cells.add('');
    }
    if (cells.length > weights.length) {
      cells[weights.length - 1] = cells
          .skip(weights.length - 1)
          .where((s) => s.isNotEmpty)
          .join('\n');
      cells.removeRange(weights.length, cells.length);
    }
    return copyWith(
      rows: [cells],
      columnWeights: weights,
      cellColors: const {},
    );
  }
}

Map<String, dynamic> deltaInsertWithJMTableData(
  Map<dynamic, dynamic> insert,
  JMTableEmbedData table,
) {
  final insertMap = Map<String, dynamic>.from(insert);
  if (insertMap[jmNotesTableEmbedType] is String) {
    return <String, dynamic>{
      ...insertMap,
      jmNotesTableEmbedType: jsonEncode(table.toJson()),
    };
  }

  final customData = insertMap[quill.BlockEmbed.customType];
  final customMap =
      customData is String
          ? Map<String, dynamic>.from(jsonDecode(customData) as Map)
          : <String, dynamic>{};
  customMap[jmNotesTableEmbedType] = jsonEncode(table.toJson());
  return <String, dynamic>{
    ...insertMap,
    quill.BlockEmbed.customType: jsonEncode(customMap),
  };
}

/// Inserts a table as one Quill embed and replaces the active selection.
/// Invalid selections are inserted before Quill's required terminal newline.
void insertJMTable(quill.QuillController controller, JMTableEmbedData table) {
  final selection = controller.selection;
  final index =
      selection.isValid
          ? selection.start
          : math.max(0, controller.document.length - 1);
  final replacedLength =
      selection.isValid ? selection.end - selection.start : 0;
  controller.replaceText(
    index,
    replacedLength,
    quill.BlockEmbed.custom(
      quill.CustomBlockEmbed(jmNotesTableEmbedType, jsonEncode(table.toJson())),
    ),
    TextSelection.collapsed(offset: index + 1),
  );
}

/// Replaces one existing table embed in a single Delta composition. Passing an
/// [Embeddable] directly through Quill's heuristic replace path can insert the
/// new block before deleting the old one, leaving both tables behind.
void replaceJMTableAt(
  quill.QuillController controller, {
  required int offset,
  required JMTableEmbedData table,
}) {
  final replacement =
      quill_delta.Delta()..insert(
        quill.BlockEmbed.custom(
          quill.CustomBlockEmbed(
            jmNotesTableEmbedType,
            jsonEncode(table.toJson()),
          ),
        ).toJson(),
      );
  controller.replaceText(offset, 1, replacement, null);
}

/// Repairs malformed cells and duplicate table IDs before an editor uses a
/// persisted Delta. The returned operations are always deep copies.
List<dynamic> normalizeJMTableDelta(List<dynamic> operations) {
  final seenIds = <String>{};
  return operations
      .map<dynamic>((rawOperation) {
        if (rawOperation is! Map) return rawOperation;
        final operation = Map<String, dynamic>.from(rawOperation);
        final insert = operation['insert'];
        var table = JMTableEmbedData.tryFromDeltaInsert(insert);
        if (table == null || insert is! Map) return operation;
        if (table.id.isEmpty || !seenIds.add(table.id)) {
          table = table.withUniqueId();
          seenIds.add(table.id);
        }
        operation['insert'] = deltaInsertWithJMTableData(insert, table);
        return operation;
      })
      .toList(growable: false);
}

/// Serializes missing/duplicate table IDs in a live controller without adding
/// maintenance work to the user's Undo stack.
bool repairJMTableIdsInController(quill.QuillController controller) {
  final seenIds = <String>{};
  final replacements = <({int offset, JMTableEmbedData table})>[];
  var offset = 0;
  for (final rawOperation in controller.document.toDelta().toJson()) {
    final insert = rawOperation['insert'];
    final table = JMTableEmbedData.tryFromDeltaInsert(insert);
    if (table != null && (table.id.isEmpty || !seenIds.add(table.id))) {
      final unique = table.withUniqueId();
      seenIds.add(unique.id);
      replacements.add((offset: offset, table: unique));
    }
    offset += insert is String ? insert.length : 1;
  }
  if (replacements.isEmpty) return false;

  final selection = controller.selection;
  controller.document.history.ignoreChange = true;
  try {
    for (final replacement in replacements) {
      replaceJMTableAt(
        controller,
        offset: replacement.offset,
        table: replacement.table,
      );
    }
  } finally {
    controller.document.history.ignoreChange = false;
  }
  controller.updateSelection(selection, quill.ChangeSource.silent);
  return true;
}

/// Search/export projection for a Quill Delta. A table is expanded to TSV,
/// while Quill's required newline after the block supplies exactly one line
/// break (avoiding the former phantom blank line).
String plainTextFromJMEditorDelta(List<dynamic> operations) {
  final buffer = StringBuffer();
  for (final rawOperation in operations) {
    if (rawOperation is! Map) continue;
    final insert = rawOperation['insert'];
    if (insert is String) {
      buffer.write(insert);
      continue;
    }
    final table = JMTableEmbedData.tryFromDeltaInsert(insert);
    if (table != null) buffer.write(table.projectedText);
  }
  return buffer.toString();
}

/// Maps Quill offsets (where an embed has length one) to the expanded
/// search/export text offsets used by [plainTextFromJMEditorDelta].
({int start, int end}) projectedJMTextRange(
  List<dynamic> operations, {
  required int start,
  required int end,
}) {
  int project(int quillOffset) {
    var sourceOffset = 0;
    var projectedOffset = 0;
    for (final rawOperation in operations) {
      if (rawOperation is! Map) continue;
      final insert = rawOperation['insert'];
      final sourceLength = insert is String ? insert.length : 1;
      final projectedLength =
          insert is String
              ? insert.length
              : JMTableEmbedData.tryFromDeltaInsert(
                    insert,
                  )?.projectedText.length ??
                  0;
      if (quillOffset <= sourceOffset + sourceLength) {
        final within =
            (quillOffset - sourceOffset).clamp(0, sourceLength).toInt();
        if (insert is String) return projectedOffset + within;
        return projectedOffset + (within == 0 ? 0 : projectedLength);
      }
      sourceOffset += sourceLength;
      projectedOffset += projectedLength;
    }
    return projectedOffset;
  }

  return (start: project(start), end: project(end));
}
