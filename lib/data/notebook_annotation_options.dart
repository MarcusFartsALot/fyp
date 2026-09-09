import 'notebook_element.dart';

bool isWritingTool(NotebookTool tool) =>
    tool == NotebookTool.pen ||
    tool == NotebookTool.pencil ||
    tool == NotebookTool.highlighter;

enum NotebookLaserMode { dot, line }

enum NotebookEraserMode {
  precision('Precision Eraser'),
  standard('Standard Eraser'),
  stroke('Stroke Eraser');

  const NotebookEraserMode(this.label);
  final String label;
}

class NotebookEraserOptions {
  const NotebookEraserOptions({
    this.mode = NotebookEraserMode.standard,
    this.size = 24,
    this.erasePen = true,
    this.erasePencil = true,
    this.eraseHighlighter = true,
    this.autoDeselect = false,
  });
  final NotebookEraserMode mode;
  final double size;
  final bool erasePen, erasePencil, eraseHighlighter, autoDeselect;
  Set<NotebookTool> get filters => {
    if (erasePen) NotebookTool.pen,
    if (erasePencil) NotebookTool.pencil,
    if (eraseHighlighter) NotebookTool.highlighter,
  };
  List<double> get sizes =>
      mode == NotebookEraserMode.precision
          ? const [4, 8, 12]
          : const [12, 24, 40];
  NotebookEraserOptions copyWith({
    NotebookEraserMode? mode,
    double? size,
    bool? erasePen,
    bool? erasePencil,
    bool? eraseHighlighter,
    bool? autoDeselect,
  }) => NotebookEraserOptions(
    mode: mode ?? this.mode,
    size: size ?? this.size,
    erasePen: erasePen ?? this.erasePen,
    erasePencil: erasePencil ?? this.erasePencil,
    eraseHighlighter: eraseHighlighter ?? this.eraseHighlighter,
    autoDeselect: autoDeselect ?? this.autoDeselect,
  );
}

class NotebookTextBoxStyle {
  const NotebookTextBoxStyle({
    this.background,
    this.borderColor = '#000000',
    this.borderWidth = 0,
    this.cornerRadius = 0,
    this.padding = 4,
    this.opacity = 1,
  });
  final String? background;
  final String borderColor;
  final double borderWidth, cornerRadius, padding, opacity;
  NotebookTextBoxStyle copyWith({
    String? background,
    bool clearBackground = false,
    String? borderColor,
    double? borderWidth,
    double? cornerRadius,
    double? padding,
    double? opacity,
  }) => NotebookTextBoxStyle(
    background: clearBackground ? null : background ?? this.background,
    borderColor: borderColor ?? this.borderColor,
    borderWidth: borderWidth ?? this.borderWidth,
    cornerRadius: cornerRadius ?? this.cornerRadius,
    padding: padding ?? this.padding,
    opacity: opacity ?? this.opacity,
  );
  factory NotebookTextBoxStyle.fromJson(Map<String, dynamic> json) =>
      NotebookTextBoxStyle(
        background: json['background'] as String?,
        borderColor: json['borderColor'] as String? ?? '#000000',
        borderWidth: _number(json['borderWidth'], 0, 0, 12),
        cornerRadius: _number(json['cornerRadius'], 0, 0, 40),
        padding: _number(json['padding'], 4, 0, 32),
        opacity: _number(json['opacity'], 1, 0, 1),
      );
  Map<String, dynamic> toJson() => {
    if (background != null) 'background': background,
    'borderColor': borderColor,
    'borderWidth': borderWidth,
    'cornerRadius': cornerRadius,
    'padding': padding,
    'opacity': opacity,
  };
}

class NotebookShapeStyle {
  const NotebookShapeStyle({
    this.pattern = 'solid',
    this.rounded = false,
    this.startArrow = 'none',
    this.endArrow = 'none',
    this.fillOpacity = .25,
  });
  final String pattern, startArrow, endArrow;
  final bool rounded;
  final double fillOpacity;
  NotebookShapeStyle copyWith({
    String? pattern,
    bool? rounded,
    String? startArrow,
    String? endArrow,
    double? fillOpacity,
  }) => NotebookShapeStyle(
    pattern: pattern ?? this.pattern,
    rounded: rounded ?? this.rounded,
    startArrow: startArrow ?? this.startArrow,
    endArrow: endArrow ?? this.endArrow,
    fillOpacity: fillOpacity ?? this.fillOpacity,
  );
  factory NotebookShapeStyle.fromJson(Map<String, dynamic> json) =>
      NotebookShapeStyle(
        pattern:
            ['solid', 'dashed', 'dotted'].contains(json['pattern'])
                ? json['pattern'] as String
                : 'solid',
        rounded: json['rounded'] == true,
        startArrow: _arrow(json['startArrow']),
        endArrow: _arrow(json['endArrow']),
        fillOpacity: _number(json['fillOpacity'], .25, 0, 1),
      );
  Map<String, dynamic> toJson() => {
    'pattern': pattern,
    'rounded': rounded,
    'startArrow': startArrow,
    'endArrow': endArrow,
    'fillOpacity': fillOpacity,
  };
}

String _arrow(Object? value) =>
    ['open', 'filled'].contains(value) ? value as String : 'none';
double _number(Object? value, double fallback, double min, double max) =>
    value is num && value.isFinite
        ? value.toDouble().clamp(min, max)
        : fallback;
