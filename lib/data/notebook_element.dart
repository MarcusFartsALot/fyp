import 'notebook_ink_style.dart';
import 'notebook_annotation_options.dart';

enum NotebookTool {
  select,
  pen,
  pencil,
  highlighter,
  eraser,
  text,
  image,
  shape,
  element,
  laser,
}

class NotebookPoint {
  const NotebookPoint({required this.x, required this.y, this.pressure});

  final double x;
  final double y;
  final double? pressure;

  factory NotebookPoint.fromJson(Map<String, dynamic> json) => NotebookPoint(
    x: _normalized(json['x']),
    y: _normalized(json['y']),
    pressure: (json['pressure'] as num?)?.toDouble(),
  );

  Map<String, dynamic> toJson() => {
    'x': x,
    'y': y,
    if (pressure != null) 'pressure': pressure,
  };
}

sealed class NotebookElement {
  const NotebookElement({
    required this.id,
    required this.type,
    required this.zIndex,
  });

  final String id;
  final String type;
  final int zIndex;

  Map<String, dynamic> toJson({bool includeLocalData = true});

  factory NotebookElement.fromJson(Map<String, dynamic> json) {
    try {
      return switch (json['type']) {
        'stroke' => StrokeElement.fromJson(json),
        'text' => TextElement.fromJson(json),
        'image' => ImageElement.fromJson(json),
        'shape' => ShapeElement.fromJson(json),
        _ => UnknownNotebookElement.fromJson(json),
      };
    } catch (_) {
      return UnknownNotebookElement.fromJson(json);
    }
  }
}

class StrokeElement extends NotebookElement {
  const StrokeElement({
    required super.id,
    required this.tool,
    required this.color,
    required this.width,
    required this.opacity,
    required super.zIndex,
    required this.points,
    this.inkStyle = const NotebookInkStyle(),
  }) : super(type: 'stroke');

  final NotebookTool tool;
  final String color;
  final double width;
  final double opacity;
  final List<NotebookPoint> points;
  final NotebookInkStyle inkStyle;

  factory StrokeElement.fromJson(Map<String, dynamic> json) => StrokeElement(
    id: json['id'] as String,
    tool: _strokeTool(json['tool'] as String?),
    color: json['color'] as String? ?? '#000000',
    width: (json['width'] as num? ?? 3).toDouble(),
    opacity: (json['opacity'] as num? ?? 1).toDouble(),
    inkStyle: NotebookInkStyle.fromJson(
      Map<String, dynamic>.from(json['inkStyle'] as Map? ?? const {}),
    ),
    zIndex: json['zIndex'] as int? ?? 0,
    points: (json['points'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map(
          (point) => NotebookPoint.fromJson(Map<String, dynamic>.from(point)),
        )
        .toList(growable: false),
  );

  @override
  Map<String, dynamic> toJson({bool includeLocalData = true}) => {
    'id': id,
    'type': type,
    'tool': tool.name,
    'color': color,
    'width': width,
    'opacity': opacity,
    'inkStyle': inkStyle.toJson(),
    'zIndex': zIndex,
    'points': points.map((point) => point.toJson()).toList(),
  };
}

class TextElement extends NotebookElement {
  const TextElement({
    required super.id,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.rotation = 0,
    required super.zIndex,
    this.text = '',
    this.fontSize = 18,
    this.fontFamily = 'Arial',
    this.color = '#000000',
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.alignment = 'left',
    this.strikethrough = false,
    this.listStyle = 'none',
    this.headingLevel = 0,
    this.paragraphHeadings = const {},
    this.locked = false,
    this.boxStyle = const NotebookTextBoxStyle(),
  }) : super(type: 'text');

  final double x;
  final double y;
  final double width;
  final double height;
  final double rotation;
  final String text;
  final double fontSize;
  final String fontFamily;
  final String color;
  final bool bold;
  final bool italic;
  final bool underline;
  final String alignment;
  final bool strikethrough, locked;
  final String listStyle;
  final int headingLevel;
  final Map<int, int> paragraphHeadings;
  final NotebookTextBoxStyle boxStyle;

  factory TextElement.fromJson(Map<String, dynamic> json) => TextElement(
    id: json['id'] as String,
    x: _normalized(json['x']),
    y: _normalized(json['y']),
    width: _normalized(json['width'], fallback: .4),
    height: _normalized(json['height'], fallback: .12),
    rotation: (json['rotation'] as num? ?? 0).toDouble(),
    zIndex: json['zIndex'] as int? ?? 0,
    text: json['text'] as String? ?? '',
    fontSize: (json['fontSize'] as num? ?? 18).toDouble(),
    fontFamily: json['fontFamily'] as String? ?? 'Arial',
    color: json['color'] as String? ?? '#000000',
    bold: json['bold'] as bool? ?? false,
    italic: json['italic'] as bool? ?? false,
    underline: json['underline'] as bool? ?? false,
    alignment: json['alignment'] as String? ?? 'left',
    strikethrough: json['strikethrough'] == true,
    locked: json['locked'] == true,
    listStyle: json['listStyle'] as String? ?? 'none',
    headingLevel: _headingLevel(json['headingLevel']),
    paragraphHeadings: _readParagraphHeadings(json['paragraphHeadings']),
    boxStyle: NotebookTextBoxStyle.fromJson(
      Map<String, dynamic>.from(json['boxStyle'] as Map? ?? const {}),
    ),
  );

  TextElement copyWith({
    String? id,
    String? fontFamily,
    double? rotation,
    bool? strikethrough,
    bool? locked,
    String? listStyle,
    int? headingLevel,
    Map<int, int>? paragraphHeadings,
    NotebookTextBoxStyle? boxStyle,
    double? x,
    double? y,
    double? width,
    double? height,
    int? zIndex,
    String? text,
    double? fontSize,
    String? color,
    bool? bold,
    bool? italic,
    bool? underline,
    String? alignment,
  }) => TextElement(
    id: id ?? this.id,
    x: x ?? this.x,
    y: y ?? this.y,
    width: width ?? this.width,
    height: height ?? this.height,
    rotation: rotation ?? this.rotation,
    zIndex: zIndex ?? this.zIndex,
    text: text ?? this.text,
    fontSize: fontSize ?? this.fontSize,
    fontFamily: fontFamily ?? this.fontFamily,
    color: color ?? this.color,
    bold: bold ?? this.bold,
    italic: italic ?? this.italic,
    underline: underline ?? this.underline,
    alignment: alignment ?? this.alignment,
    strikethrough: strikethrough ?? this.strikethrough,
    locked: locked ?? this.locked,
    listStyle: listStyle ?? this.listStyle,
    headingLevel: headingLevel ?? this.headingLevel,
    paragraphHeadings:
        paragraphHeadings ??
        (text == null || text == this.text || this.paragraphHeadings.isEmpty
            ? this.paragraphHeadings
            : _moveParagraphHeadings(this.text, text, this.paragraphHeadings)),
    boxStyle: boxStyle ?? this.boxStyle,
  );

  @override
  Map<String, dynamic> toJson({bool includeLocalData = true}) => {
    'id': id,
    'type': type,
    'x': x,
    'y': y,
    'width': width,
    'height': height,
    'rotation': rotation,
    'zIndex': zIndex,
    'text': text,
    'fontSize': fontSize,
    'fontFamily': fontFamily,
    'color': color,
    'bold': bold,
    'italic': italic,
    'underline': underline,
    'alignment': alignment,
    'strikethrough': strikethrough,
    'listStyle': listStyle,
    if (headingLevel > 0) 'headingLevel': headingLevel,
    if (paragraphHeadings.isNotEmpty)
      'paragraphHeadings': {
        for (final entry in paragraphHeadings.entries)
          '${entry.key}': entry.value,
      },
    'locked': locked,
    'boxStyle': boxStyle.toJson(),
  };
}

int _headingLevel(Object? value) =>
    value is int && value >= 1 && value <= 3 ? value : 0;

Map<int, int> _readParagraphHeadings(Object? value) {
  if (value is! Map) return const {};
  final headings = <int, int>{};
  for (final entry in value.entries) {
    final index = int.tryParse('${entry.key}');
    final level = _headingLevel(entry.value);
    if (index != null && index >= 0 && level > 0) headings[index] = level;
  }
  return Map.unmodifiable(headings);
}

Map<int, int> _moveParagraphHeadings(
  String before,
  String after,
  Map<int, int> headings,
) {
  final oldLines = before.split('\n');
  final newLines = after.split('\n');
  var prefix = 0;
  while (prefix < oldLines.length &&
      prefix < newLines.length &&
      oldLines[prefix] == newLines[prefix]) {
    prefix++;
  }
  var oldEnd = oldLines.length;
  var newEnd = newLines.length;
  while (oldEnd > prefix &&
      newEnd > prefix &&
      oldLines[oldEnd - 1] == newLines[newEnd - 1]) {
    oldEnd--;
    newEnd--;
  }
  return Map.unmodifiable({
    for (final entry in headings.entries)
      if (entry.key < prefix ||
          (entry.key == prefix && oldEnd > prefix && newEnd > prefix))
        entry.key: entry.value
      else if (entry.key >= oldEnd && entry.key < oldLines.length)
        entry.key + newEnd - oldEnd: entry.value,
  });
}

class ImageElement extends NotebookElement {
  const ImageElement({
    required super.id,
    required this.assetId,
    this.storagePath,
    this.localPath,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.rotation = 0,
    required super.zIndex,
  }) : super(type: 'image');

  final String assetId;
  final String? storagePath;
  final String? localPath;
  final double x;
  final double y;
  final double width;
  final double height;
  final double rotation;

  factory ImageElement.fromJson(Map<String, dynamic> json) => ImageElement(
    id: json['id'] as String,
    assetId: json['assetId'] as String,
    storagePath: json['storagePath'] as String?,
    localPath: json['localPath'] as String?,
    x: _normalized(json['x']),
    y: _normalized(json['y']),
    width: _normalized(json['width'], fallback: .5),
    height: _normalized(json['height'], fallback: .3),
    rotation: (json['rotation'] as num? ?? 0).toDouble(),
    zIndex: json['zIndex'] as int? ?? 0,
  );

  ImageElement copyWith({
    String? storagePath,
    String? localPath,
    double? x,
    double? y,
    double? width,
    double? height,
    int? zIndex,
  }) => ImageElement(
    id: id,
    assetId: assetId,
    storagePath: storagePath ?? this.storagePath,
    localPath: localPath ?? this.localPath,
    x: x ?? this.x,
    y: y ?? this.y,
    width: width ?? this.width,
    height: height ?? this.height,
    rotation: rotation,
    zIndex: zIndex ?? this.zIndex,
  );

  @override
  Map<String, dynamic> toJson({bool includeLocalData = true}) => {
    'id': id,
    'type': type,
    'assetId': assetId,
    if (storagePath != null) 'storagePath': storagePath,
    if (includeLocalData && localPath != null) 'localPath': localPath,
    'x': x,
    'y': y,
    'width': width,
    'height': height,
    'rotation': rotation,
    'zIndex': zIndex,
  };
}

class ShapeElement extends NotebookElement {
  const ShapeElement({
    required super.id,
    this.shape = 'rectangle',
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.rotation = 0,
    this.strokeColor = '#000000',
    this.fillColor,
    this.strokeWidth = 2,
    this.shapeStyle = const NotebookShapeStyle(),
    this.flipX = false,
    this.flipY = false,
    this.isStamp = false,
    this.connectorPoints = const [],
    required super.zIndex,
  }) : super(type: 'shape');

  final String shape;
  final double x;
  final double y;
  final double width;
  final double height;
  final double rotation;
  final String strokeColor;
  final String? fillColor;
  final double strokeWidth;
  final NotebookShapeStyle shapeStyle;
  final bool flipX, flipY, isStamp;

  /// Anchor points relative to this shape's bounds. Empty for legacy shapes.
  final List<NotebookPoint> connectorPoints;

  factory ShapeElement.fromJson(Map<String, dynamic> json) => ShapeElement(
    id: json['id'] as String,
    shape: json['shape'] as String? ?? 'rectangle',
    x: _normalized(json['x']),
    y: _normalized(json['y']),
    width: _normalized(json['width'], fallback: .25),
    height: _normalized(json['height'], fallback: .15),
    rotation: (json['rotation'] as num? ?? 0).toDouble(),
    strokeColor: json['strokeColor'] as String? ?? '#000000',
    fillColor: json['fillColor'] as String?,
    strokeWidth: (json['strokeWidth'] as num? ?? 2).toDouble(),
    zIndex: json['zIndex'] as int? ?? 0,
    shapeStyle:
        json['shapeStyle'] == null
            ? const NotebookShapeStyle(fillOpacity: 1)
            : NotebookShapeStyle.fromJson(
              Map<String, dynamic>.from(json['shapeStyle'] as Map),
            ),
    flipX: json['flipX'] == true,
    flipY: json['flipY'] == true,
    isStamp: json['isStamp'] == true,
    connectorPoints:
        (json['connectorPoints'] as List? ?? [])
            .whereType<Map>()
            .map((p) => NotebookPoint.fromJson(Map<String, dynamic>.from(p)))
            .toList(),
  );

  ShapeElement copyWith({
    String? id,
    String? shape,
    double? rotation,
    String? strokeColor,
    String? fillColor,
    bool clearFill = false,
    double? strokeWidth,
    NotebookShapeStyle? shapeStyle,
    bool? flipX,
    bool? flipY,
    bool? isStamp,
    List<NotebookPoint>? connectorPoints,
    double? x,
    double? y,
    double? width,
    double? height,
    int? zIndex,
  }) => ShapeElement(
    id: id ?? this.id,
    shape: shape ?? this.shape,
    x: x ?? this.x,
    y: y ?? this.y,
    width: width ?? this.width,
    height: height ?? this.height,
    rotation: rotation ?? this.rotation,
    strokeColor: strokeColor ?? this.strokeColor,
    fillColor: clearFill ? null : fillColor ?? this.fillColor,
    strokeWidth: strokeWidth ?? this.strokeWidth,
    shapeStyle: shapeStyle ?? this.shapeStyle,
    flipX: flipX ?? this.flipX,
    flipY: flipY ?? this.flipY,
    isStamp: isStamp ?? this.isStamp,
    connectorPoints: connectorPoints ?? this.connectorPoints,
    zIndex: zIndex ?? this.zIndex,
  );

  @override
  Map<String, dynamic> toJson({bool includeLocalData = true}) => {
    'id': id,
    'type': type,
    'shape': shape,
    'x': x,
    'y': y,
    'width': width,
    'height': height,
    'rotation': rotation,
    'strokeColor': strokeColor,
    if (fillColor != null) 'fillColor': fillColor,
    'strokeWidth': strokeWidth,
    'shapeStyle': shapeStyle.toJson(),
    'flipX': flipX,
    'flipY': flipY,
    'isStamp': isStamp,
    if (connectorPoints.isNotEmpty)
      'connectorPoints': connectorPoints.map((p) => p.toJson()).toList(),
    'zIndex': zIndex,
  };
}

class UnknownNotebookElement extends NotebookElement {
  UnknownNotebookElement.fromJson(Map<String, dynamic> json)
    : raw = Map<String, dynamic>.from(json),
      super(
        id: json['id'] as String? ?? 'unknown',
        type: json['type'] as String? ?? 'unknown',
        zIndex: json['zIndex'] as int? ?? 0,
      );

  final Map<String, dynamic> raw;

  @override
  Map<String, dynamic> toJson({bool includeLocalData = true}) =>
      Map<String, dynamic>.from(raw);
}

NotebookTool _strokeTool(String? value) => switch (value) {
  'pencil' => NotebookTool.pencil,
  'highlighter' => NotebookTool.highlighter,
  _ => NotebookTool.pen,
};

double _normalized(Object? value, {double fallback = 0}) =>
    (value as num? ?? fallback).toDouble().clamp(0, 1);
