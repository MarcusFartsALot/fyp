enum NotebookTool {
  select,
  pen,
  pencil,
  highlighter,
  eraser,
  text,
  image,
  shape,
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
  }) : super(type: 'stroke');

  final NotebookTool tool;
  final String color;
  final double width;
  final double opacity;
  final List<NotebookPoint> points;

  factory StrokeElement.fromJson(Map<String, dynamic> json) => StrokeElement(
        id: json['id'] as String,
        tool: _strokeTool(json['tool'] as String?),
        color: json['color'] as String? ?? '#000000',
        width: (json['width'] as num? ?? 3).toDouble(),
        opacity: (json['opacity'] as num? ?? 1).toDouble(),
        zIndex: json['zIndex'] as int? ?? 0,
        points: (json['points'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((point) =>
                NotebookPoint.fromJson(Map<String, dynamic>.from(point)))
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
      );

  TextElement copyWith({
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
  }) =>
      TextElement(
        id: id,
        x: x ?? this.x,
        y: y ?? this.y,
        width: width ?? this.width,
        height: height ?? this.height,
        rotation: rotation,
        zIndex: zIndex ?? this.zIndex,
        text: text ?? this.text,
        fontSize: fontSize ?? this.fontSize,
        fontFamily: fontFamily,
        color: color ?? this.color,
        bold: bold ?? this.bold,
        italic: italic ?? this.italic,
        underline: underline ?? this.underline,
        alignment: alignment ?? this.alignment,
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
      };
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
  }) =>
      ImageElement(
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
      );

  ShapeElement copyWith({
    double? x,
    double? y,
    double? width,
    double? height,
    int? zIndex,
  }) =>
      ShapeElement(
        id: id,
        shape: shape,
        x: x ?? this.x,
        y: y ?? this.y,
        width: width ?? this.width,
        height: height ?? this.height,
        rotation: rotation,
        strokeColor: strokeColor,
        fillColor: fillColor,
        strokeWidth: strokeWidth,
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
