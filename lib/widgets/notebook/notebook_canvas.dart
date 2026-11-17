import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:uuid/uuid.dart';

import '../../data/notebook_element.dart';
import '../../data/notebook_annotation_options.dart';
import 'notebook_ruler.dart';
import 'notebook_shape_painter.dart';
import 'notebook_connector_geometry.dart';
import 'notebook_laser_sheet.dart';
import 'notebook_text_editor.dart';
import '../../data/notebook_ink_style.dart';
import '../../services/notebook_ink_eraser.dart';
import '../../services/document_media.dart';
import 'notebook_ink_painter.dart';
import 'notebook_view_transform.dart';

/// Routes contacts on neighboring pages into the gesture that started first.
/// A pinch spanning a page boundary must not create a stroke on either page.
class NotebookGestureSession {
  _NotebookCanvasState? _owner;
  Matrix4? _transform;
  final Set<int> _contacts = {};

  void _route(_NotebookCanvasState source, PointerEvent event) {
    if (event is PointerDownEvent) {
      if (event.buttons != kPrimaryButton) return;
      _owner ??= source;
      _contacts.add(event.pointer);
    }
    final owner = _owner;
    if (owner == null || !owner.mounted || !_contacts.contains(event.pointer)) {
      return;
    }
    final box = owner.context.findRenderObject()! as RenderBox;
    // Keep one coordinate frame while the document scrolls under the fingers.
    _transform ??= Matrix4.inverted(box.getTransformTo(null));
    final local = event.transformed(_transform);
    if (local is PointerDownEvent) owner._pointerDown(local, owner._size);
    if (local is PointerMoveEvent) owner._pointerMove(local, owner._size);
    if (local is PointerUpEvent || local is PointerCancelEvent) {
      owner._pointerUp(
        local,
        owner._size,
        cancelled: local is PointerCancelEvent,
      );
      _contacts.remove(event.pointer);
      if (_contacts.isEmpty) {
        _owner = null;
        _transform = null;
      }
    }
  }

  void _detach(_NotebookCanvasState state) {
    if (identical(state, _owner)) {
      _owner = null;
      _transform = null;
      _contacts.clear();
    }
  }
}

class NotebookCanvas extends StatefulWidget {
  const NotebookCanvas({
    super.key,
    required this.elements,
    required this.tool,
    required this.color,
    required this.selectedElementId,
    required this.onStrokeCompleted,
    required this.onInkErased,
    required this.onCanvasTap,
    required this.onSelectElement,
    required this.onEditText,
    required this.onInteractionStart,
    required this.onMoveElement,
    required this.onResizeElement,
    required this.onInteractionEnd,
    this.onInteractionCancel,
    this.onPageInteraction,
    this.onScroll,
    this.transformationController,
    this.background,
    this.readOnly = false,
    this.strokeWidth,
    this.gestureSession,
    this.eraserSize = 24,
    this.inkStyle = const NotebookInkStyle(),
    this.reduceLatency = true,
    this.drawAndHold = false,
    this.straightHighlighter = false,
    this.eraserOptions,
    this.onEraserFinished,
    this.shapeTemplate,
    this.onShapeCompleted,
    this.editingTextId,
    this.onTextChanged,
    this.onRotateElement,
    this.onResizeFrom,
    this.ruler,
    this.onHideRuler,
    this.laserMode = NotebookLaserMode.dot,
    this.onConnectorChanged,
    this.onSelectionGestureChanged,
    this.compactZoom = false,
    this.onViewportPinchStart,
    this.onViewportPinchUpdate,
    this.onViewportPinchEnd,
    this.onViewportPan,
    this.onViewportPanEnd,
    this.viewportScale = 1,
    this.cacheSavedInk = false,
    this.textSearchHighlight,
  });

  final List<NotebookElement> elements;
  final NotebookTool tool;
  final Color color;
  final String? selectedElementId;
  final ({
    String elementId,
    TextRange range,
    Animation<double> opacity,
    GlobalKey paragraphKey,
  })?
  textSearchHighlight;
  final ValueChanged<StrokeElement> onStrokeCompleted;
  final ValueChanged<List<NotebookElement>> onInkErased;
  final ValueChanged<Offset> onCanvasTap;
  final ValueChanged<String?> onSelectElement;
  final ValueChanged<String> onEditText;
  final VoidCallback onInteractionStart;
  final void Function(String id, Offset normalizedDelta) onMoveElement;
  final void Function(String id, Offset normalizedDelta) onResizeElement;
  final VoidCallback onInteractionEnd;
  final VoidCallback? onInteractionCancel;
  final VoidCallback? onPageInteraction;
  final ValueChanged<double>? onScroll;
  final TransformationController? transformationController;
  final Widget? background;
  final bool readOnly;
  final bool compactZoom;
  final double? Function(Offset globalFocalPoint)? onViewportPinchStart;
  final bool Function(double scale, Offset globalFocalPoint)?
  onViewportPinchUpdate;
  final ValueChanged<Offset>? onViewportPan;
  final ValueChanged<double>? onViewportPanEnd;
  final double viewportScale;
  final bool cacheSavedInk;
  final VoidCallback? onViewportPinchEnd;
  final double? strokeWidth;
  final NotebookGestureSession? gestureSession;
  final double eraserSize;
  final NotebookInkStyle inkStyle;
  final bool reduceLatency;
  final bool drawAndHold;
  final bool straightHighlighter;
  final NotebookEraserOptions? eraserOptions;
  final VoidCallback? onEraserFinished;
  final ShapeElement? shapeTemplate;
  final ValueChanged<ShapeElement>? onShapeCompleted;
  final String? editingTextId;
  final void Function(String id, String text)? onTextChanged;
  final void Function(String id, double angle)? onRotateElement;
  final void Function(String id, Offset delta, String corner)? onResizeFrom;
  final ValueNotifier<NotebookRuler>? ruler;
  final VoidCallback? onHideRuler;
  final NotebookLaserMode laserMode;
  final ValueChanged<ShapeElement>? onConnectorChanged;

  /// Suppresses contextual controls until every contact in this gesture lifts.
  final ValueChanged<bool>? onSelectionGestureChanged;

  @override
  State<NotebookCanvas> createState() => _NotebookCanvasState();
}

class _NotebookCanvasState extends State<NotebookCanvas>
    with AutomaticKeepAliveClientMixin {
  final NotebookGestureSession _ownSession = NotebookGestureSession();
  NotebookGestureSession get _session => widget.gestureSession ?? _ownSession;
  Size _size = Size.zero;
  @override
  bool get wantKeepAlive => _pointers.isNotEmpty;
  final List<NotebookPoint> _activePoints = [];
  Timer? _holdTimer;
  Duration? _lastInkTime;
  NotebookRulerGuide? _rulerGuide;
  Offset? _shapeOrigin;
  ShapeElement? _shapeDraft;
  final List<Offset> _shapeTrail = [];
  int? _connectorIndex;
  ShapeElement? _connectorBase;
  List<Offset> _connectorStartPoints = [];
  final List<Offset> _laserPoints = [];
  Timer? _laserTimer;
  double _laserOpacity = 1;
  bool _rotating = false;
  String _resizeCorner = 'bottomRight';
  bool _heldStraight = false;
  List<NotebookPoint> get _visiblePoints =>
      (_heldStraight ||
                  (widget.tool == NotebookTool.highlighter &&
                      widget.straightHighlighter)) &&
              _activePoints.length > 1
          ? [_activePoints.first, _activePoints.last]
          : List<NotebookPoint>.from(_activePoints);
  final TransformationController _ownedController = TransformationController();
  final Map<int, Offset> _pointers = {};
  List<NotebookElement>? _eraserDraft;
  Offset? _eraserPosition;
  final Set<int> _ignoredPointers = {};
  TransformationController get _view =>
      widget.transformationController ?? _ownedController;
  Offset? _downPosition;
  Offset? _lastScenePosition;
  Offset _pinchAnchor = Offset.zero;
  Offset _lastFocal = Offset.zero;
  double _pinchSpan = 1;
  double _pinchScale = 1;
  bool _navigating = false;
  bool _startedOnWorkspace = false;
  bool _dragging = false;
  bool _selectionGestureActive = false;

  void _setSelectionGestureActive(bool active) {
    if (_selectionGestureActive == active) return;
    _selectionGestureActive = active;
    widget.onSelectionGestureChanged?.call(active);
  }

  bool _resizing = false;
  bool _moved = false;
  VelocityTracker? _panVelocity;
  int? _stylusPointer;
  String? _dragId;
  String? _lastTapId;
  Duration? _lastTapTime;

  @override
  void didUpdateWidget(covariant NotebookCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tool != widget.tool ||
        oldWidget.readOnly != widget.readOnly ||
        oldWidget.laserMode != widget.laserMode) {
      _cancelEdit();
      _navigating = _pointers.isNotEmpty;
    }
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _laserTimer?.cancel();
    _session._detach(this);
    _ownedController.dispose();
    super.dispose();
  }

  bool get _isStrokeTool => switch (widget.tool) {
    NotebookTool.pen || NotebookTool.pencil || NotebookTool.highlighter => true,
    _ => false,
  };

  bool get _isObjectTool => [
    NotebookTool.select,
    NotebookTool.text,
    NotebookTool.shape,
    NotebookTool.element,
    NotebookTool.image,
  ].contains(widget.tool);

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        _size = size;
        final sorted = List<NotebookElement>.from(
          _eraserDraft ?? widget.elements,
        )..sort((a, b) => a.zIndex.compareTo(b.zIndex));
        final selected =
            widget.elements
                .where((e) => e.id == widget.selectedElementId)
                .firstOrNull;
        final selectedRect =
            selected == null ? null : _elementRect(selected, size);
        final editing =
            widget.elements
                .whereType<TextElement>()
                .where((e) => e.id == widget.editingTextId)
                .firstOrNull;
        return ClipRect(
          child: ValueListenableBuilder<Matrix4>(
            valueListenable: _view,
            builder:
                (_, matrix, __) => Stack(
                  children: [
                    Positioned.fill(
                      child: RawGestureDetector(
                        behavior: HitTestBehavior.opaque,
                        gestures: {
                          EagerGestureRecognizer:
                              GestureRecognizerFactoryWithHandlers<
                                EagerGestureRecognizer
                              >(EagerGestureRecognizer.new, (_) {}),
                        },
                        child: Listener(
                          behavior: HitTestBehavior.opaque,
                          onPointerDown:
                              (event) => _session._route(this, event),
                          onPointerMove:
                              (event) => _session._route(this, event),
                          onPointerUp: (event) => _session._route(this, event),
                          onPointerCancel:
                              (event) => _session._route(this, event),
                          child: Transform(
                            transform: matrix,
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: RepaintBoundary(
                                    child: Stack(
                                      children: [
                                        Positioned.fill(
                                          child:
                                              widget.background ??
                                              const ColoredBox(
                                                color: Colors.white,
                                              ),
                                        ),
                                        ..._buildPageElements(sorted, size),
                                      ],
                                    ),
                                  ),
                                ),
                                if (_activePoints.isNotEmpty)
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: CustomPaint(
                                        painter: NotebookInkPainter(
                                          StrokeElement(
                                            id: 'active',
                                            tool: widget.tool,
                                            color: _colorToHex(widget.color),
                                            width:
                                                widget.strokeWidth ??
                                                _strokeWidth(widget.tool),
                                            opacity: _strokeOpacity(
                                              widget.tool,
                                            ),
                                            inkStyle: widget.inkStyle,
                                            zIndex: 0,
                                            points: _visiblePoints,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                if (_shapeDraft != null)
                                  _buildElement(_shapeDraft!, size),
                                if (selected != null &&
                                    selectedRect != null &&
                                    !widget.readOnly)
                                  _selectionOverlay(
                                    selected,
                                    selectedRect,
                                    size,
                                  ),
                                if (_laserPoints.isNotEmpty)
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: CustomPaint(
                                        key: const ValueKey(
                                          'notebook_laser_trail',
                                        ),
                                        painter: _LaserPainter(
                                          List.of(_laserPoints),
                                          notebookLaserRed,
                                          _laserOpacity,
                                        ),
                                      ),
                                    ),
                                  ),
                                if (_eraserPosition != null && !widget.readOnly)
                                  Positioned.fromRect(
                                    rect: Rect.fromCircle(
                                      center: _eraserPosition!,
                                      radius: _eraserRadius(size),
                                    ),
                                    child: IgnorePointer(
                                      child: DecoratedBox(
                                        key: const ValueKey(
                                          'notebook_eraser_cursor',
                                        ),
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: Colors.blue.withValues(
                                            alpha: .06,
                                          ),
                                          border: Border.all(
                                            color: const Color(0xFF607D8B),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (!widget.readOnly &&
                        (editing != null || widget.ruler != null))
                      Positioned.fill(
                        child: Transform(
                          transform: matrix,
                          child: Stack(
                            children: [
                              if (widget.ruler != null)
                                Positioned.fill(
                                  child: NotebookRulerOverlay(
                                    controller: widget.ruler!,
                                    onClose: widget.onHideRuler ?? () {},
                                  ),
                                ),
                              if (editing != null)
                                Positioned.fromRect(
                                  rect: _elementRect(editing, size)!,
                                  child: Transform.rotate(
                                    angle: editing.rotation,
                                    child: NotebookInlineTextEditor(
                                      key: ValueKey(
                                        'notebook_editing_${editing.id}',
                                      ),
                                      element: editing,
                                      scale:
                                          size.width / notebookReferenceWidth,
                                      onChanged:
                                          (text) => widget.onTextChanged?.call(
                                            editing.id,
                                            text,
                                          ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
          ),
        );
      },
    );
  }

  void _pointerDown(PointerDownEvent event, Size size) {
    if (event.buttons != kPrimaryButton || size.isEmpty) return;
    if (_stylusPointer != null && event.kind == PointerDeviceKind.touch) {
      _ignoredPointers.add(event.pointer);
      return;
    }
    if (event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus) {
      _stylusPointer = event.pointer;
    }
    widget.onPageInteraction?.call();
    _pointers[event.pointer] = event.localPosition;
    updateKeepAlive();
    if (_pointers.length > 1) {
      _panVelocity = null;
      _setSelectionGestureActive(true);
      _cancelEdit();
      _navigating = true;
      _startPinch();
    } else if (!_navigating) {
      final position = _view.toScene(event.localPosition);
      _downPosition = event.localPosition;
      _lastScenePosition = position;
      _startedOnWorkspace = !(Offset.zero & size).contains(position);
      _moved = false;
      _dragId = null;
      _resizing = false;
      _rotating = false;
      _shapeOrigin = null;
      _shapeDraft = null;
      _shapeTrail.clear();
      _connectorIndex = null;
      _connectorBase = null;
      _rulerGuide = null;
      if (!widget.readOnly && !_startedOnWorkspace) {
        if (_isStrokeTool) {
          _rulerGuide = widget.ruler?.value.guideFor(
            position,
            size,
            inkWidth:
                (widget.strokeWidth ?? 3) * size.width / notebookReferenceWidth,
          );
          _activePoints.add(_point(position, size, event));
        }
        if (widget.tool == NotebookTool.laser) {
          _laserTimer?.cancel();
          _laserPoints.clear();
          _laserPoints.add(position);
          _laserOpacity = 1;
        }
        if (widget.tool == NotebookTool.eraser) {
          _eraseBetween(position, position, size);
        }
        if (_isObjectTool) {
          final selected =
              widget.elements
                  .where((e) => e.id == widget.selectedElementId)
                  .firstOrNull;
          final rect = selected == null ? null : _elementRect(selected, size);
          final locked = selected is TextElement && selected.locked;
          if (selected is ShapeElement &&
              isNotebookConnector(selected.shape) &&
              widget.onConnectorChanged != null) {
            final anchors = connectorScenePoints(selected, size);
            final zoom = _view.value.getMaxScaleOnAxis() * widget.viewportScale;
            var closest = 16 / zoom;
            for (var i = 0; i < anchors.length; i++) {
              final distance = (anchors[i] - position).distance;
              if (distance <= closest) {
                closest = distance;
                _connectorIndex = i;
              }
            }
            _connectorStartPoints = anchors;
            if (_connectorIndex == null) {
              final mids = connectorMidpoints(selected);
              for (var i = 0; i < mids.length; i++) {
                final point = connectorToScene(selected, mids[i], size);
                if ((point - position).distance <= 12 / zoom) {
                  _connectorStartPoints = List.of(anchors)
                    ..insert(i + 1, point);
                  _connectorIndex = i + 1;
                  break;
                }
              }
            }
            if (_connectorIndex != null) _connectorBase = selected;
          }
          if (rect != null &&
              !locked &&
              !(selected is ShapeElement &&
                  isNotebookConnector(selected.shape))) {
            final local = _unrotate(
              position,
              rect.center,
              _rotationOf(selected!),
            );
            final tolerance =
                22 / (_view.value.getMaxScaleOnAxis() * widget.viewportScale);
            final corners = {
              'bottomRight': rect.bottomRight,
              if (widget.onResizeFrom != null) 'topLeft': rect.topLeft,
              if (widget.onResizeFrom != null) 'topRight': rect.topRight,
              if (widget.onResizeFrom != null) 'bottomLeft': rect.bottomLeft,
            };
            for (final entry in corners.entries) {
              if (selected is! StrokeElement &&
                  (entry.value - local).distance <= tolerance) {
                _resizing = true;
                _resizeCorner = entry.key;
                break;
              }
            }
            _rotating =
                widget.onRotateElement != null &&
                (selected is TextElement || selected is ShapeElement) &&
                (local - Offset(rect.center.dx, rect.bottom + 26)).distance <=
                    tolerance;
          }
          _dragId =
              _resizing || _rotating || _connectorIndex != null
                  ? selected?.id
                  : _hitTest(position, size);
          final hit = widget.elements.where((e) => e.id == _dragId).firstOrNull;
          if (hit is TextElement && hit.locked) _dragId = null;
        }
        if (widget.tool == NotebookTool.shape && _dragId == null) {
          _shapeOrigin = position;
          _shapeTrail.add(position);
        }
      }
    }
    if (!widget.readOnly) setState(() {});
  }

  void _startPinch() {
    final points = _pointers.values.take(2).toList();
    _lastFocal = (points[0] + points[1]) / 2;
    _pinchAnchor = _view.toScene(_lastFocal);
    _pinchSpan = math.max(1, (points[0] - points[1]).distance);
    _pinchScale = _view.value.getMaxScaleOnAxis();
    final frame = _session._transform;
    final globalFocal =
        frame == null
            ? _lastFocal
            : MatrixUtils.transformPoint(Matrix4.inverted(frame), _lastFocal);
    _pinchScale = widget.onViewportPinchStart?.call(globalFocal) ?? _pinchScale;
  }

  void _pointerMove(PointerMoveEvent event, Size size) {
    if (!_pointers.containsKey(event.pointer)) return;
    _pointers[event.pointer] = event.localPosition;
    if (_pointers.length >= 2) {
      final points = _pointers.values.take(2).toList();
      final focal = (points[0] + points[1]) / 2;
      final scale = _pinchScale * (points[0] - points[1]).distance / _pinchSpan;
      final frame = _session._transform;
      final globalFocal =
          frame == null
              ? focal
              : MatrixUtils.transformPoint(Matrix4.inverted(frame), focal);
      if (widget.onViewportPinchUpdate?.call(scale, globalFocal) ?? false) {
        if (_view.value != Matrix4.identity()) _view.value = Matrix4.identity();
        _lastFocal = focal;
        return;
      }
      // Scroll only a two-finger translation, never the inward pinch itself.
      if ((scale - _pinchScale).abs() < .025 &&
          _view.value.getMaxScaleOnAxis() <= 1.02) {
        widget.onScroll?.call(-(focal - _lastFocal).dy);
      }
      transformNotebookView(
        _view,
        size,
        scale: scale,
        sceneAnchor: _pinchAnchor,
        focalPoint: focal,
        compactPage: widget.compactZoom,
      );
      _lastFocal = focal;
      return;
    }
    // A finger left on the screen after a pinch must never resume writing.
    if (_navigating) return;
    if (_startedOnWorkspace) {
      if (widget.onViewportPan != null) {
        _panViewport(event);
      } else {
        widget.onScroll?.call(-event.localDelta.dy);
      }
      return;
    }
    final position = _view.toScene(event.localPosition);
    _moved = _moved || (event.localPosition - _downPosition!).distance > 4;
    if (!widget.readOnly && _isStrokeTool) {
      if ((position - _lastScenePosition!).distance >= .4) {
        var sample = position;
        if (!widget.reduceLatency && _activePoints.isNotEmpty) {
          final previous = _activePoints.last;
          sample =
              Offset.lerp(
                Offset(previous.x * size.width, previous.y * size.height),
                position,
                .7,
              )!;
        }
        _activePoints.add(_point(sample, size, event));
        _holdTimer?.cancel();
        if (widget.tool == NotebookTool.pencil &&
            widget.drawAndHold &&
            !_heldStraight &&
            _activePoints.length > 2) {
          _holdTimer = Timer(const Duration(milliseconds: 450), () {
            if (mounted && _activePoints.length > 2 && !_navigating) {
              setState(() => _heldStraight = true);
            }
          });
        }
      }
    } else if (!widget.readOnly && widget.tool == NotebookTool.laser) {
      if (widget.laserMode == NotebookLaserMode.dot) _laserPoints.clear();
      _laserPoints.add(position);
    } else if (!widget.readOnly &&
        widget.tool == NotebookTool.shape &&
        _shapeOrigin != null &&
        _dragId == null) {
      if (_shapeTrail.isEmpty || (position - _shapeTrail.last).distance > 2) {
        _shapeTrail.add(position);
      }
      _shapeDraft = _shapeFromDrag(_shapeOrigin!, position, size);
    } else if (!widget.readOnly && widget.tool == NotebookTool.eraser) {
      _eraseBetween(_lastScenePosition!, position, size);
    } else if (!widget.readOnly && _isObjectTool && _dragId != null && _moved) {
      if (!_dragging) {
        _setSelectionGestureActive(true);
        widget.onSelectElement(_dragId);
        widget.onInteractionStart();
        _dragging = true;
      }
      if (_connectorIndex != null && _connectorBase != null) {
        final points = moveConnectorAnchor(
          _connectorBase!,
          _connectorStartPoints,
          _connectorIndex!,
          position,
        );
        widget.onConnectorChanged?.call(
          connectorFromScenePoints(_connectorBase!, points, size),
        );
        _lastScenePosition = position;
        setState(() {});
        return;
      }
      var delta = position - _lastScenePosition!;
      final element = widget.elements.where((e) => e.id == _dragId).firstOrNull;
      if (_rotating && element != null) {
        final rect = _elementRect(element, size)!;
        final direction = position - rect.center;
        widget.onRotateElement?.call(
          _dragId!,
          math.atan2(direction.dy, direction.dx) - math.pi / 2,
        );
        _lastScenePosition = position;
        setState(() {});
        return;
      }
      if (_resizing && element != null) {
        delta = _rotateVector(delta, -_rotationOf(element));
      }
      final normalized = Offset(delta.dx / size.width, delta.dy / size.height);
      if (_resizing) {
        if (widget.onResizeFrom != null) {
          widget.onResizeFrom!(_dragId!, normalized, _resizeCorner);
        } else {
          widget.onResizeElement(_dragId!, normalized);
        }
      } else {
        widget.onMoveElement(_dragId!, normalized);
      }
    } else if (_moved) {
      if (widget.onViewportPan != null) {
        _panViewport(event);
      } else if (_view.value.getMaxScaleOnAxis() > 1.001) {
        transformNotebookView(
          _view,
          size,
          scale: _view.value.getMaxScaleOnAxis(),
          sceneAnchor: _view.toScene(event.localPosition - event.localDelta),
          focalPoint: event.localPosition,
          compactPage: widget.compactZoom,
        );
      } else {
        widget.onScroll?.call(-event.localDelta.dy);
      }
    }
    _lastScenePosition = position;
    setState(() {});
  }

  void _pointerUp(PointerEvent event, Size size, {bool cancelled = false}) {
    if (_ignoredPointers.remove(event.pointer)) return;
    if (!_pointers.containsKey(event.pointer)) return;
    if (_pointers.length == 1 && _panVelocity != null) {
      final tracker = _panVelocity!;
      tracker.addPosition(event.timeStamp, event.position);
      widget.onViewportPanEnd?.call(
        cancelled ? 0 : tracker.getVelocity().pixelsPerSecond.dy,
      );
      _panVelocity = null;
    }
    if (cancelled) _cancelEdit();
    if (!cancelled &&
        !_navigating &&
        !widget.readOnly &&
        !_startedOnWorkspace) {
      if (widget.tool == NotebookTool.eraser) {
        _eraseBetween(
          _lastScenePosition!,
          _view.toScene(event.localPosition),
          size,
        );
      }
      if (widget.tool == NotebookTool.laser) {
        _fadeLaser();
      } else if (_shapeDraft != null && _moved) {
        widget.onShapeCompleted?.call(
          _shapeFromDrag(
            _shapeOrigin!,
            _view.toScene(event.localPosition),
            size,
          ).copyWith(id: const Uuid().v4(), zIndex: _nextZIndex),
        );
      } else if (_activePoints.isNotEmpty) {
        final end = _view.toScene(event.localPosition);
        if ((end - _lastScenePosition!).distance > .4) {
          _activePoints.add(_point(end, size, event));
        }
        widget.onStrokeCompleted(
          StrokeElement(
            id: const Uuid().v4(),
            tool: widget.tool,
            color: _colorToHex(widget.color),
            width: widget.strokeWidth ?? _strokeWidth(widget.tool),
            opacity: _strokeOpacity(widget.tool),
            inkStyle: widget.inkStyle,
            zIndex: _nextZIndex,
            points: _visiblePoints,
          ),
        );
      } else if (_eraserDraft != null) {
        widget.onInkErased(_eraserDraft!);
        widget.onInteractionEnd();
        widget.onEraserFinished?.call();
      } else if (_dragging) {
        widget.onInteractionEnd();
      } else if (!_moved) {
        final position = _view.toScene(event.localPosition);
        if (widget.tool == NotebookTool.select) {
          final id = _hitTest(position, size);
          widget.onSelectElement(id);
          if (id != null &&
              id == _lastTapId &&
              _lastTapTime != null &&
              event.timeStamp - _lastTapTime! <
                  const Duration(milliseconds: 350)) {
            widget.onEditText(id);
            _lastTapId = null;
          } else {
            _lastTapId = id;
            _lastTapTime = event.timeStamp;
          }
        } else if (_isObjectTool) {
          final id = _hitTest(position, size);
          if (id != null) {
            widget.onSelectElement(id);
            if (widget.tool == NotebookTool.text) widget.onEditText(id);
          } else {
            widget.onCanvasTap(_normalizedOffset(position, size));
          }
        }
      }
    }
    _holdTimer?.cancel();
    _shapeDraft = null;
    _shapeOrigin = null;
    _shapeTrail.clear();
    _connectorIndex = null;
    _connectorBase = null;
    _rulerGuide = null;
    _heldStraight = false;
    _activePoints.clear();
    _eraserDraft = null;
    _eraserPosition = null;
    _dragging = false;
    _pointers.remove(event.pointer);
    updateKeepAlive();
    if (event.pointer == _stylusPointer) _stylusPointer = null;
    if (_pointers.length >= 2) _startPinch();
    if (_pointers.isEmpty) {
      if (_navigating) widget.onViewportPinchEnd?.call();
      _navigating = false;
      _startedOnWorkspace = false;
      _setSelectionGestureActive(false);
    }
    if (cancelled && _pointers.isNotEmpty) _navigating = true;
    if (!widget.readOnly) setState(() {});
  }

  void _cancelEdit() {
    _laserTimer?.cancel();
    _laserPoints.clear();
    _shapeDraft = null;
    _shapeOrigin = null;
    _shapeTrail.clear();
    _connectorIndex = null;
    _connectorBase = null;
    _rulerGuide = null;
    _holdTimer?.cancel();
    _heldStraight = false;
    _activePoints.clear();
    if (_dragging || _eraserDraft != null) widget.onInteractionCancel?.call();
    _eraserDraft = null;
    _eraserPosition = null;
    _dragging = false;
  }

  void _panViewport(PointerMoveEvent event) {
    if (widget.onViewportPanEnd != null) {
      (_panVelocity ??= VelocityTracker.withKind(event.kind)).addPosition(
        event.timeStamp,
        event.position,
      );
    }
    widget.onViewportPan!(event.delta);
  }

  Iterable<Widget> _buildPageElements(
    List<NotebookElement> elements,
    Size size,
  ) sync* {
    var index = 0;
    var hasCachedLayer = false;
    while (index < elements.length) {
      final element = elements[index];
      if (element is StrokeElement) {
        // Keep ink above or below other annotations according to z-order.
        final strokes = <StrokeElement>[];
        var pointCount = 0;
        while (index < elements.length && elements[index] is StrokeElement) {
          final stroke = elements[index++] as StrokeElement;
          strokes.add(stroke);
          pointCount += stroke.points.length;
        }
        final complex = strokes.length > 8 || pointCount >= 64;
        final cache =
            widget.cacheSavedInk &&
            widget.readOnly &&
            !hasCachedLayer &&
            complex;
        hasCachedLayer |= cache;
        yield Positioned.fill(
          key: ValueKey(strokes.first.id),
          child: IgnorePointer(
            child:
                cache
                    ? NotebookSavedInk(
                      strokes: strokes,
                      size: size,
                      useRaster: widget.viewportScale <= 1.25,
                    )
                    : CustomPaint(
                      painter: NotebookInkPainter.strokes(strokes),
                      isComplex: complex,
                    ),
          ),
        );
      } else {
        if (element.id != widget.editingTextId) {
          yield _buildElement(element, size);
        }
        index++;
      }
    }
  }

  Widget _buildElement(NotebookElement element, Size size) {
    final rect = _elementRect(element, size);
    if (rect == null || element is UnknownNotebookElement) {
      return const SizedBox.shrink();
    }
    return Positioned.fromRect(
      rect: rect,
      child: IgnorePointer(
        child: Transform.rotate(
          angle: _rotationOf(element),
          child: _elementVisual(element, size.width / notebookReferenceWidth),
        ),
      ),
    );
  }

  Widget _elementVisual(NotebookElement element, double paperScale) =>
      switch (element) {
        TextElement text => _textVisual(text, paperScale),
        ImageElement image =>
          image.localPath == null
              ? const ColoredBox(
                color: Color(0xFFE9EDF3),
                child: Center(child: Icon(Icons.image_not_supported_outlined)),
              )
              : Image(
                image: documentImage(image.localPath!),
                fit: BoxFit.contain,
                errorBuilder:
                    (_, __, ___) => const ColoredBox(
                      color: Color(0xFFE9EDF3),
                      child: Center(child: Icon(Icons.broken_image_outlined)),
                    ),
              ),
        ShapeElement shape => CustomPaint(
          painter: NotebookShapePainter(shape, paperScale: paperScale),
          child: const SizedBox.expand(),
        ),
        _ => const SizedBox.shrink(),
      };

  Widget _textVisual(TextElement text, double scale) {
    final match = widget.textSearchHighlight;
    if (match == null || match.elementId != text.id) {
      return NotebookTextVisual(text: text, scale: scale);
    }
    return NotebookTextVisual(
      text: text,
      scale: scale,
      highlight: match.range,
      highlightOpacity: match.opacity,
      paragraphKey: match.paragraphKey,
    );
  }

  Widget _selectionOverlay(
    NotebookElement element,
    Rect rect,
    Size canvasSize,
  ) =>
      element is ShapeElement && isNotebookConnector(element.shape)
          ? _connectorSelection(element, canvasSize)
          : Positioned.fromRect(
            rect: rect,
            child: Transform.rotate(
              angle: _rotationOf(element),
              child: IgnorePointer(
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: Theme.of(context).colorScheme.primary,
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                    if (element is! StrokeElement &&
                        !(element is TextElement && element.locked))
                      for (final alignment in [
                        Alignment.topLeft,
                        Alignment.topRight,
                        Alignment.bottomLeft,
                        Alignment.bottomRight,
                      ])
                        Align(
                          alignment: alignment,
                          child: FractionalTranslation(
                            translation: Offset(
                              alignment.x * .5,
                              alignment.y * .5,
                            ),
                            child: Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Theme.of(context).colorScheme.primary,
                                  width: 2,
                                ),
                              ),
                            ),
                          ),
                        ),
                    if (widget.onRotateElement != null &&
                        (element is TextElement || element is ShapeElement) &&
                        !(element is TextElement && element.locked))
                      Positioned(
                        left: rect.width / 2 - 12,
                        bottom: -38,
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.rotate_right,
                            size: 22,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ),
                    if (element is TextElement && element.locked)
                      const Positioned(
                        right: 0,
                        top: 0,
                        child: Icon(Icons.push_pin, size: 16),
                      ),
                  ],
                ),
              ),
            ),
          );

  Widget _connectorSelection(ShapeElement shape, Size size) {
    final zoom = _view.value.getMaxScaleOnAxis() * widget.viewportScale;
    Widget handle(Offset point, int index, bool midpoint) {
      final diameter = (midpoint ? 8.0 : 13.0) / zoom;
      return Positioned(
        key: ValueKey(
          'notebook_connector_${midpoint ? 'mid' : 'anchor'}_$index',
        ),
        left: point.dx - diameter / 2,
        top: point.dy - diameter / 2,
        width: diameter,
        height: diameter,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(
              color: const Color(0xFF1998DC),
              width: (midpoint ? 1.5 : 2) / zoom,
            ),
          ),
        ),
      );
    }

    final anchors = connectorScenePoints(shape, size);
    final mids = connectorMidpoints(shape);
    return Positioned.fill(
      child: IgnorePointer(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (var i = 0; i < mids.length; i++)
              handle(connectorToScene(shape, mids[i], size), i, true),
            for (var i = 0; i < anchors.length; i++)
              handle(anchors[i], i, false),
          ],
        ),
      ),
    );
  }

  double _eraserRadius(Size size) =>
      widget.eraserSize * size.width / notebookReferenceWidth / 2;

  void _eraseBetween(Offset from, Offset to, Size size) {
    _eraserPosition = to;
    final before = _eraserDraft ?? widget.elements;
    final after = eraseNotebookInk(
      before,
      canvasSize: size,
      from: from,
      to: to,
      radius: _eraserRadius(size),
      strokeScale: size.width / notebookReferenceWidth,
      createId: const Uuid().v4,
      mode: widget.eraserOptions?.mode ?? NotebookEraserMode.standard,
      filters: widget.eraserOptions?.filters,
    );
    if (identical(before, after)) return;
    if (_eraserDraft == null) widget.onInteractionStart();
    _eraserDraft = after;
  }

  String? _hitTest(Offset position, Size size) {
    final sorted = List<NotebookElement>.from(widget.elements)
      ..sort((a, b) => b.zIndex.compareTo(a.zIndex));
    for (final element in sorted) {
      if (element is StrokeElement) {
        final tolerance = math.max(
          10,
          element.width * size.width / notebookReferenceWidth + 5,
        );
        Offset? previous;
        for (final point in element.points) {
          final actual = Offset(point.x * size.width, point.y * size.height);
          if ((actual - position).distance <= tolerance ||
              (previous != null &&
                  _distanceToSegment(position, previous, actual) <=
                      tolerance)) {
            return element.id;
          }
          previous = actual;
        }
      } else if (element is ShapeElement &&
          isNotebookConnector(element.shape)) {
        final rect = _elementRect(element, size)!;
        var local =
            _unrotate(position, rect.center, element.rotation) - rect.topLeft;
        local = Offset(
          element.flipX ? rect.width - local.dx : local.dx,
          element.flipY ? rect.height - local.dy : local.dy,
        );
        final tolerance = math.max(
          8 / (_view.value.getMaxScaleOnAxis() * widget.viewportScale),
          element.strokeWidth * size.width / notebookReferenceWidth / 2 + 3,
        );
        for (final metric
            in connectorPath(
              element,
              Offset.zero & rect.size,
            ).computeMetrics()) {
          Offset? previous;
          for (
            var distance = 0.0;
            distance < metric.length + 4;
            distance += 4
          ) {
            final point =
                metric
                    .getTangentForOffset(math.min(distance, metric.length))
                    ?.position;
            if (point == null) continue;
            if ((point - local).distance <= tolerance ||
                (previous != null &&
                    _distanceToSegment(local, previous, point) <= tolerance)) {
              return element.id;
            }
            previous = point;
          }
        }
      } else if (_elementRect(element, size)
              ?.inflate(6)
              .contains(
                _unrotate(
                  position,
                  _elementRect(element, size)!.center,
                  _rotationOf(element),
                ),
              ) ??
          false) {
        return element.id;
      }
    }
    return null;
  }

  Rect? _elementRect(NotebookElement element, Size size) => switch (element) {
    TextElement value => Rect.fromLTWH(
      value.x * size.width,
      value.y * size.height,
      value.width * size.width,
      value.height * size.height,
    ),
    ImageElement value => Rect.fromLTWH(
      value.x * size.width,
      value.y * size.height,
      value.width * size.width,
      value.height * size.height,
    ),
    ShapeElement value => Rect.fromLTWH(
      value.x * size.width,
      value.y * size.height,
      value.width * size.width,
      value.height * size.height,
    ),
    StrokeElement value when value.points.isNotEmpty => _strokeBounds(
      value,
      size,
    ),
    _ => null,
  };

  Rect _strokeBounds(StrokeElement stroke, Size size) {
    var left = 1.0;
    var top = 1.0;
    var right = 0.0;
    var bottom = 0.0;
    for (final point in stroke.points) {
      left = math.min(left, point.x);
      top = math.min(top, point.y);
      right = math.max(right, point.x);
      bottom = math.max(bottom, point.y);
    }
    return Rect.fromLTRB(
      left * size.width,
      top * size.height,
      right * size.width,
      bottom * size.height,
    ).inflate(stroke.width * size.width / notebookReferenceWidth + 3);
  }

  NotebookPoint _point(Offset position, Size size, PointerEvent event) {
    position = _rulerGuide?.project(position) ?? position;
    double? pressure;
    if ((event.kind == PointerDeviceKind.stylus ||
            event.kind == PointerDeviceKind.invertedStylus) &&
        event.pressureMax > event.pressureMin) {
      pressure = ((event.pressure - event.pressureMin) /
              (event.pressureMax - event.pressureMin))
          .clamp(0, 1);
    } else if (widget.tool == NotebookTool.pen &&
        widget.inkStyle.pen == NotebookPenStyle.brush) {
      pressure = .6;
      if (_activePoints.isNotEmpty && _lastInkTime != null) {
        final last = _activePoints.last;
        final elapsed =
            (event.timeStamp - _lastInkTime!).inMicroseconds.clamp(
              8000,
              80000,
            ) /
            1000000;
        final distance =
            (position - Offset(last.x * size.width, last.y * size.height))
                .distance;
        final speed = distance / elapsed * notebookReferenceWidth / size.width;
        final target = (1 / (1 + speed / 800)).clamp(.25, .95);
        // Store the simulated pressure, so erasing and reopening preserve it.
        pressure = (last.pressure ?? .6) * .65 + target * .35;
      }
    }
    _lastInkTime = event.timeStamp;
    return NotebookPoint(
      x: (position.dx / size.width).clamp(0, 1),
      y: (position.dy / size.height).clamp(0, 1),
      pressure: pressure,
    );
  }

  Offset _normalizedOffset(Offset position, Size size) => Offset(
    (position.dx / size.width).clamp(0, 1),
    (position.dy / size.height).clamp(0, 1),
  );

  ShapeElement _shapeFromDrag(Offset from, Offset to, Size size) {
    final template =
        widget.shapeTemplate ??
        const ShapeElement(
          id: 'draft',
          x: 0,
          y: 0,
          width: .2,
          height: .15,
          zIndex: 0,
        );
    if (template.shape == 'curve') {
      final samples = [..._shapeTrail];
      if (samples.isEmpty) samples.add(from);
      if (samples.length == 1 || (samples.last - to).distance > .1) {
        samples.add(to);
      }
      var tolerance = 3 * size.width / notebookReferenceWidth;
      var anchors = simplifyConnectorPoints(samples, tolerance);
      while (anchors.length > 64) {
        tolerance *= 1.5;
        anchors = simplifyConnectorPoints(samples, tolerance);
      }
      return connectorFromScenePoints(
        template.copyWith(id: 'shape-draft'),
        anchors,
        size,
      );
    }
    final a = _normalizedOffset(from, size), b = _normalizedOffset(to, size);
    return template.copyWith(
      id: 'shape-draft',
      connectorPoints: const [],
      x: math.min(a.dx, b.dx),
      y: math.min(a.dy, b.dy),
      width: math.max(.002, (a.dx - b.dx).abs()),
      height: math.max(.002, (a.dy - b.dy).abs()),
      flipX: a.dx > b.dx,
      flipY: a.dy > b.dy,
      rotation: 0,
    );
  }

  void _fadeLaser() {
    _laserTimer?.cancel();
    _laserTimer = Timer.periodic(const Duration(milliseconds: 70), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        _laserOpacity = math.max(0, _laserOpacity - .1);
        if (_laserOpacity <= .001) {
          _laserPoints.clear();
          timer.cancel();
        }
      });
    });
  }

  int get _nextZIndex =>
      widget.elements.fold<int>(
        0,
        (highest, element) => math.max(highest, element.zIndex),
      ) +
      1;
}

double _distanceToSegment(Offset point, Offset start, Offset end) {
  final line = end - start;
  if (line.distanceSquared == 0) return (point - start).distance;
  final t = (((point.dx - start.dx) * line.dx +
              (point.dy - start.dy) * line.dy) /
          line.distanceSquared)
      .clamp(0.0, 1.0);
  return (point - (start + line * t)).distance;
}

class _LaserPainter extends CustomPainter {
  const _LaserPainter(this.points, this.color, this.opacity);
  final List<Offset> points;
  final Color color;
  final double opacity;
  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: .2 * opacity)
        ..strokeWidth = 12
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: opacity)
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );
    canvas.drawCircle(
      points.last,
      10,
      Paint()
        ..color = color.withValues(alpha: .3 * opacity)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawCircle(
      points.last,
      4,
      Paint()..color = color.withValues(alpha: opacity),
    );
  }

  @override
  bool shouldRepaint(covariant _LaserPainter oldDelegate) => true;
}

double _rotationOf(NotebookElement element) => switch (element) {
  TextElement e => e.rotation,
  ShapeElement e => e.rotation,
  ImageElement e => e.rotation,
  _ => 0,
};
Offset _rotateVector(Offset p, double a) => Offset(
  p.dx * math.cos(a) - p.dy * math.sin(a),
  p.dx * math.sin(a) + p.dy * math.cos(a),
);
Offset _unrotate(Offset p, Offset center, double a) =>
    center + _rotateVector(p - center, -a);

String _colorToHex(Color color) =>
    '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';

double _strokeWidth(NotebookTool tool) => switch (tool) {
  NotebookTool.pencil => 2,
  NotebookTool.highlighter => 18,
  _ => 3,
};

double _strokeOpacity(NotebookTool tool) => switch (tool) {
  NotebookTool.pencil => .72,
  NotebookTool.highlighter => .35,
  _ => 1,
};
