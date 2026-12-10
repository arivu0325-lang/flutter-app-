import 'dart:math' as math;
import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../services/booth_layout.dart';

/// Callback invoked when the user moves (1-finger drag) or zooms
/// (2-finger pinch) a photo.
typedef PhotoTransformCallback = void Function(double zoom, Offset offset);

/// Handles 1-finger drag-to-move and 2-finger pinch-to-zoom gestures cleanly,
/// normalizing finger deltas against [normalizedSize] (or its own render size),
/// zooming around the active pinch focal point, and suppressing focal-point
/// jumps when adding or lifting a second finger.
class PhotoTransformDetector extends StatefulWidget {
  const PhotoTransformDetector({
    super.key,
    required this.zoom,
    required this.offset,
    required this.child,
    this.normalizedSize,
    this.focalCenter,
    this.onTransformChanged,
    this.onGesturingChanged,
    this.onGestureEnd,
  });

  final double zoom;
  final Offset offset;
  final Widget child;
  final Size? normalizedSize;
  final Offset? focalCenter;
  final PhotoTransformCallback? onTransformChanged;
  final ValueChanged<bool>? onGesturingChanged;
  final VoidCallback? onGestureEnd;

  @override
  State<PhotoTransformDetector> createState() => _PhotoTransformDetectorState();
}

class _PhotoTransformDetectorState extends State<PhotoTransformDetector> {
  bool _isGesturing = false;
  late double _latestZoom;
  late Offset _latestOffset;
  double _startZoom = 1.0;
  double _scaleBaseline = 1.0;
  int _lastPointerCount = 0;

  @override
  void initState() {
    super.initState();
    _latestZoom = widget.zoom;
    _latestOffset = widget.offset;
  }

  @override
  void didUpdateWidget(covariant PhotoTransformDetector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isGesturing) {
      _latestZoom = widget.zoom;
      _latestOffset = widget.offset;
    }
  }

  void _handleScaleStart(ScaleStartDetails details) {
    _isGesturing = true;
    _latestZoom = widget.zoom;
    _latestOffset = widget.offset;
    _startZoom = widget.zoom;
    _scaleBaseline = 1.0;
    _lastPointerCount = details.pointerCount;
    widget.onGesturingChanged?.call(true);
  }

  void _handleScaleUpdate(ScaleUpdateDetails details) {
    final callback = widget.onTransformChanged;
    if (callback == null) return;

    final box = context.findRenderObject() as RenderBox?;
    final boxSize = box?.size ?? Size.zero;
    final size = widget.normalizedSize ?? boxSize;
    if (size.width <= 0 || size.height <= 0) return;

    // When a second finger touches down or lifts off, the focal midpoint shifts
    // abruptly; re-anchor scale and skip that single delta frame to avoid jumps.
    if (details.pointerCount != _lastPointerCount) {
      _startZoom = _latestZoom;
      _scaleBaseline = details.scale == 0 ? 1.0 : details.scale;
      _lastPointerCount = details.pointerCount;
      return;
    }

    final isPinching = details.pointerCount >= 2 ||
        (details.scale - _scaleBaseline).abs() > 0.001;
    final prevZoom = _latestZoom;
    final nextZoom = isPinching
        ? (_startZoom * (details.scale / _scaleBaseline)).clamp(
            BoothLayoutConfig.minPhotoZoom,
            BoothLayoutConfig.maxPhotoZoom,
          )
        : prevZoom;

    final deltaNorm = Offset(
      details.focalPointDelta.dx / size.width,
      details.focalPointDelta.dy / size.height,
    );

    final Offset rawNextOffset;
    if (isPinching && prevZoom > 0 && (nextZoom - prevZoom).abs() > 1e-6) {
      final center = widget.focalCenter ??
          Offset(boxSize.width / 2, boxSize.height / 2);
      final focalNorm = Offset(
        (details.localFocalPoint.dx - center.dx) / size.width,
        (details.localFocalPoint.dy - center.dy) / size.height,
      );
      final scaleRatio = nextZoom / prevZoom;
      rawNextOffset =
          focalNorm - (focalNorm - _latestOffset) * scaleRatio + deltaNorm;
    } else {
      rawNextOffset = _latestOffset + deltaNorm;
    }

    final nextOffset = Offset(
      rawNextOffset.dx.clamp(
        BoothLayoutConfig.minPhotoOffset,
        BoothLayoutConfig.maxPhotoOffset,
      ),
      rawNextOffset.dy.clamp(
        BoothLayoutConfig.minPhotoOffset,
        BoothLayoutConfig.maxPhotoOffset,
      ),
    );

    _latestZoom = nextZoom;
    _latestOffset = nextOffset;
    callback(nextZoom, nextOffset);
  }

  void _handleScaleEnd(ScaleEndDetails details) {
    _isGesturing = false;
    widget.onGesturingChanged?.call(false);
    widget.onGestureEnd?.call();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onTransformChanged == null) {
      return widget.child;
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onScaleStart: _handleScaleStart,
      onScaleUpdate: _handleScaleUpdate,
      onScaleEnd: _handleScaleEnd,
      child: widget.child,
    );
  }
}

/// Renders a photo clipped inside [borderRadius] with [zoom] and [offset],
/// optionally enabling direct 1-finger move and 2-finger pinch-zoom gestures.
class PinchPanPhotoBox extends StatelessWidget {
  const PinchPanPhotoBox({
    super.key,
    required this.zoom,
    required this.offset,
    required this.child,
    this.borderRadius = 0.0,
    this.onTransformChanged,
    this.onGestureEnd,
  });

  final double zoom;
  final Offset offset;
  final Widget child;
  final double borderRadius;
  final PhotoTransformCallback? onTransformChanged;
  final VoidCallback? onGestureEnd;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: PhotoTransformDetector(
        zoom: zoom,
        offset: offset,
        onTransformChanged: onTransformChanged,
        onGestureEnd: onGestureEnd,
        child: FractionalTranslation(
          translation: offset,
          child: Transform.scale(
            scale: zoom,
            alignment: Alignment.center,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Renders a captured photo (or sample placeholder) placed inside a [BoothLayoutConfig].
///
/// When [onTransformChanged] is provided, touching anywhere on the layout
/// allows moving the photo with 1 finger and zooming with 2 fingers (pinch),
/// while highlighting the photo area during adjustment.
///
/// When [onSlotChanged] is provided, shows an interactive frame box so the user
/// can drag and resize where the photo sits on the layout.
class FramedPhotoView extends StatefulWidget {
  const FramedPhotoView({
    super.key,
    required this.layout,
    this.photoBytes,
    this.onTransformChanged,
    this.onTransformGestureEnd,
    this.onSlotChanged,
    this.onSlotGestureEnd,
  });

  final BoothLayoutConfig layout;
  final Uint8List? photoBytes;
  final PhotoTransformCallback? onTransformChanged;
  final VoidCallback? onTransformGestureEnd;
  final ValueChanged<NormalizedRect>? onSlotChanged;
  final VoidCallback? onSlotGestureEnd;

  @override
  State<FramedPhotoView> createState() => _FramedPhotoViewState();
}

class _FramedPhotoViewState extends State<FramedPhotoView> {
  bool _isGesturing = false;

  @override
  Widget build(BuildContext context) {
    final layout = widget.layout;
    final editingSlot = widget.onSlotChanged != null;

    return AspectRatio(
      aspectRatio: layout.aspectRatio,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          final slotRect = layout.photoSlot.toPixelRect(size);
          final radius = math.min(slotRect.width, slotRect.height) *
              layout.cornerRadiusFraction;
          final fit = layout.photoFit == PhotoSlotFit.cover
              ? BoxFit.cover
              : BoxFit.contain;

          final photoChild = widget.photoBytes != null
              ? FittedBox(
                  fit: fit,
                  clipBehavior: Clip.none,
                  child: Image.memory(
                    widget.photoBytes!,
                    gaplessPlayback: true,
                  ),
                )
              : const _SamplePhotoPlaceholder();

          final content = Stack(
            fit: StackFit.expand,
            children: [
              if (layout.placementMode == LayoutPlacementMode.behindLayout)
                const ColoredBox(color: Colors.white)
              else
                Image.memory(
                  layout.imageBytes,
                  fit: BoxFit.fill,
                  gaplessPlayback: true,
                ),
              Positioned.fromRect(
                rect: slotRect,
                child: PinchPanPhotoBox(
                  zoom: layout.photoZoom,
                  offset: layout.photoOffset,
                  borderRadius: radius,
                  child: SizedBox.expand(child: photoChild),
                ),
              ),
              if (layout.placementMode == LayoutPlacementMode.behindLayout)
                IgnorePointer(
                  child: Image.memory(
                    layout.imageBytes,
                    fit: BoxFit.fill,
                    gaplessPlayback: true,
                  ),
                ),
              if (_isGesturing && !editingSlot)
                Positioned.fromRect(
                  rect: slotRect,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(radius),
                        border: Border.all(
                          color: Colors.tealAccent.withValues(alpha: 0.9),
                          width: 2,
                        ),
                      ),
                    ),
                  ),
                ),
              if (editingSlot)
                _SlotPlacementOverlay(
                  canvasSize: size,
                  slot: layout.photoSlot,
                  slotRect: slotRect,
                  cornerRadius: radius,
                  onSlotChanged: widget.onSlotChanged!,
                  onSlotGestureEnd: widget.onSlotGestureEnd,
                ),
            ],
          );

          if (editingSlot) {
            return content;
          }

          return PhotoTransformDetector(
            zoom: layout.photoZoom,
            offset: layout.photoOffset,
            normalizedSize: slotRect.size,
            focalCenter: slotRect.center,
            onTransformChanged: widget.onTransformChanged,
            onGestureEnd: widget.onTransformGestureEnd,
            onGesturingChanged: widget.onTransformChanged == null
                ? null
                : (active) {
                    if (_isGesturing != active) {
                      setState(() => _isGesturing = active);
                    }
                  },
            child: content,
          );
        },
      ),
    );
  }
}

enum _SlotCorner { topLeft, topRight, bottomLeft, bottomRight }

class _SlotPlacementOverlay extends StatefulWidget {
  const _SlotPlacementOverlay({
    required this.canvasSize,
    required this.slot,
    required this.slotRect,
    required this.cornerRadius,
    required this.onSlotChanged,
    this.onSlotGestureEnd,
  });

  final Size canvasSize;
  final NormalizedRect slot;
  final Rect slotRect;
  final double cornerRadius;
  final ValueChanged<NormalizedRect> onSlotChanged;
  final VoidCallback? onSlotGestureEnd;

  @override
  State<_SlotPlacementOverlay> createState() => _SlotPlacementOverlayState();
}

class _SlotPlacementOverlayState extends State<_SlotPlacementOverlay> {
  static const double _minSlotFraction = 0.15;
  static const double _handleHitSize = 36.0;

  late NormalizedRect _liveSlot;
  bool _isDragging = false;

  @override
  void initState() {
    super.initState();
    _liveSlot = widget.slot;
  }

  @override
  void didUpdateWidget(covariant _SlotPlacementOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isDragging) {
      _liveSlot = widget.slot;
    }
  }

  void _moveSlot(DragUpdateDetails details) {
    final w = widget.canvasSize.width;
    final h = widget.canvasSize.height;
    if (w <= 0 || h <= 0) return;

    final next = NormalizedRect(
      left: _liveSlot.left + details.delta.dx / w,
      top: _liveSlot.top + details.delta.dy / h,
      width: _liveSlot.width,
      height: _liveSlot.height,
    ).clamped(minSize: _minSlotFraction);

    _liveSlot = next;
    widget.onSlotChanged(next);
  }

  void _resizeCorner(_SlotCorner corner, DragUpdateDetails details) {
    final w = widget.canvasSize.width;
    final h = widget.canvasSize.height;
    if (w <= 0 || h <= 0) return;

    final dx = details.delta.dx / w;
    final dy = details.delta.dy / h;

    var left = _liveSlot.left;
    var top = _liveSlot.top;
    var right = _liveSlot.right;
    var bottom = _liveSlot.bottom;

    switch (corner) {
      case _SlotCorner.topLeft:
        left = (left + dx).clamp(0.0, right - _minSlotFraction);
        top = (top + dy).clamp(0.0, bottom - _minSlotFraction);
      case _SlotCorner.topRight:
        right = (right + dx).clamp(left + _minSlotFraction, 1.0);
        top = (top + dy).clamp(0.0, bottom - _minSlotFraction);
      case _SlotCorner.bottomLeft:
        left = (left + dx).clamp(0.0, right - _minSlotFraction);
        bottom = (bottom + dy).clamp(top + _minSlotFraction, 1.0);
      case _SlotCorner.bottomRight:
        right = (right + dx).clamp(left + _minSlotFraction, 1.0);
        bottom = (bottom + dy).clamp(top + _minSlotFraction, 1.0);
    }

    final next = NormalizedRect(
      left: left,
      top: top,
      width: right - left,
      height: bottom - top,
    ).clamped(minSize: _minSlotFraction);

    _liveSlot = next;
    widget.onSlotChanged(next);
  }

  void _startDrag() {
    _isDragging = true;
    _liveSlot = widget.slot;
  }

  void _endDrag() {
    _isDragging = false;
    widget.onSlotGestureEnd?.call();
  }

  @override
  Widget build(BuildContext context) {
    final rect = widget.slotRect;
    final maxLeft = math.max(0.0, widget.canvasSize.width - _handleHitSize);
    final maxTop = math.max(0.0, widget.canvasSize.height - _handleHitSize);

    Widget buildHandle(_SlotCorner corner, double x, double y, IconData icon) {
      return Positioned(
        left: (x - _handleHitSize / 2).clamp(0.0, maxLeft),
        top: (y - _handleHitSize / 2).clamp(0.0, maxTop),
        width: _handleHitSize,
        height: _handleHitSize,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (_) => _startDrag(),
          onPanUpdate: (d) => _resizeCorner(corner, d),
          onPanEnd: (_) => _endDrag(),
          onPanCancel: _endDrag,
          child: Center(
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: Colors.tealAccent,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.black87, width: 2),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black45,
                    blurRadius: 4,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
              child: Icon(icon, size: 13, color: Colors.black87),
            ),
          ),
        ),
      );
    }

    return Stack(
      children: [
        Positioned.fromRect(
          rect: rect,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) => _startDrag(),
            onPanUpdate: _moveSlot,
            onPanEnd: (_) => _endDrag(),
            onPanCancel: _endDrag,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.tealAccent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(widget.cornerRadius),
                border: Border.all(color: Colors.tealAccent, width: 2.5),
              ),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.open_with, size: 14, color: Colors.tealAccent),
                      SizedBox(width: 5),
                      Text(
                        'Drag to move',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        buildHandle(_SlotCorner.topLeft, rect.left, rect.top, Icons.north_west),
        buildHandle(
            _SlotCorner.topRight, rect.right, rect.top, Icons.north_east),
        buildHandle(
            _SlotCorner.bottomLeft, rect.left, rect.bottom, Icons.south_west),
        buildHandle(
            _SlotCorner.bottomRight, rect.right, rect.bottom, Icons.south_east),
      ],
    );
  }
}

class _SamplePhotoPlaceholder extends StatelessWidget {
  const _SamplePhotoPlaceholder();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF2B4C59),
            Color(0xFF1A2A33),
          ],
        ),
      ),
      alignment: Alignment.center,
      child: const FittedBox(
        fit: BoxFit.scaleDown,
        child: Padding(
          padding: EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.person_outline,
                size: 56,
                color: Colors.white70,
              ),
              SizedBox(height: 6),
              Text(
                'Photo Area',
                style: TextStyle(
                  color: Colors.white70,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
