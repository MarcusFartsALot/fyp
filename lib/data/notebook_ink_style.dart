enum NotebookPenStyle {
  fountain('Fountain Pen'),
  ball('Ball Pen'),
  brush('Brush Pen');

  const NotebookPenStyle(this.label);
  final String label;
}

enum NotebookStrokePattern { solid, dashed, dotted }

/// Stored with each stroke so changing tools never changes existing ink.
class NotebookInkStyle {
  const NotebookInkStyle({
    this.pen = NotebookPenStyle.ball,
    this.tipSharpness = .5,
    this.pressureSensitivity = .5,
    this.tipFlatness = 0,
    this.pattern = NotebookStrokePattern.solid,
  });

  final NotebookPenStyle pen;
  final double tipSharpness;
  final double pressureSensitivity;
  final double tipFlatness;
  final NotebookStrokePattern pattern;

  NotebookInkStyle copyWith({
    NotebookPenStyle? pen,
    double? tipSharpness,
    double? pressureSensitivity,
    double? tipFlatness,
    NotebookStrokePattern? pattern,
  }) => NotebookInkStyle(
    pen: pen ?? this.pen,
    tipSharpness: tipSharpness ?? this.tipSharpness,
    pressureSensitivity: pressureSensitivity ?? this.pressureSensitivity,
    tipFlatness: tipFlatness ?? this.tipFlatness,
    pattern: pattern ?? this.pattern,
  );

  factory NotebookInkStyle.fromJson(Map<String, dynamic> json) =>
      NotebookInkStyle(
        pen:
            NotebookPenStyle.values
                .where((p) => p.name == json['pen'])
                .firstOrNull ??
            NotebookPenStyle.ball,
        tipSharpness: _fraction(json['tipSharpness'], .5),
        pressureSensitivity: _fraction(json['pressureSensitivity'], .5),
        tipFlatness: _fraction(json['tipFlatness'], 0),
        pattern:
            NotebookStrokePattern.values
                .where((p) => p.name == json['pattern'])
                .firstOrNull ??
            NotebookStrokePattern.solid,
      );

  Map<String, dynamic> toJson() => {
    'pen': pen.name,
    'tipSharpness': tipSharpness,
    'pressureSensitivity': pressureSensitivity,
    'tipFlatness': tipFlatness,
    'pattern': pattern.name,
  };
}

double _fraction(Object? value, double fallback) =>
    value is num && value.isFinite ? value.toDouble().clamp(0, 1) : fallback;

/// Current tool preferences. Each tool keeps its own width and drawing aids.
class NotebookToolOptions {
  const NotebookToolOptions({
    this.width = 3,
    this.inkStyle = const NotebookInkStyle(pen: NotebookPenStyle.fountain),
    this.reduceLatency = true,
    this.drawAndHold = false,
    this.straightLine = false,
  });

  final double width;
  final NotebookInkStyle inkStyle;
  final bool reduceLatency;
  final bool drawAndHold;
  final bool straightLine;

  NotebookToolOptions copyWith({
    double? width,
    NotebookInkStyle? inkStyle,
    bool? reduceLatency,
    bool? drawAndHold,
    bool? straightLine,
  }) => NotebookToolOptions(
    width: width ?? this.width,
    inkStyle: inkStyle ?? this.inkStyle,
    reduceLatency: reduceLatency ?? this.reduceLatency,
    drawAndHold: drawAndHold ?? this.drawAndHold,
    straightLine: straightLine ?? this.straightLine,
  );
}
