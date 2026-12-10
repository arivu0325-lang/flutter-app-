import 'dart:math' as math;
import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../services/booth_layout.dart';

/// Callback invoked when the user moves (1-finger drag) or zooms
/// (2-finger pinch) a photo.
typedef PhotoTransformCallback = void Function(double zoom, Offset offset);

/// Handles 1-finger drag-to-move and 2-finger pinch-to-zoom gestures cleanly,
/// normalizing finger deltas against [normalizedSize] (or its own render size)
/// and suppressing focal-point jumps when adding or lifting a second finger.
class PhotoTransformDetector extends StatefulWidget {
  const PhotoTransformDetector({
    super.key,
    required this.zoom,
    required this.offset,
    required this.child,
    this.normalizedSize,
    this.onTransformChanged,
    this.onGesturingChanged,
  });

  final double zoom;
  final Offset offset;
  final Widget child;
  final Size? normalizedSize;
  final PhotoTransformCallback? onTransformChanged;
  final ValueChanged<bool>? onGesturingChanged;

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
    final size = widget.normalizedSize ?? box?.size ?? Size.zero;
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
    final nextZoom = isPinching
        ? (_startZoom * (details.scale / _scaleBaseline)).clamp(
            BoothLayoutConfig.minPhotoZoom,
            BoothLayoutConfig.maxPhotoZoom,
          )
        : _latestZoom;

    final nextOffset = Offset(
      (_latestOffset.dx + details.focalPointDelta.dx / size.width).clamp(
        BoothLayoutConfig.minPhotoOffset,
        BoothLayoutConfig.maxPhotoOffset,
      ),
      (_latestOffset.dy + details.focalPointDelta.dy / size.height).clamp(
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
  });

  final double zoom;
  final Offset offset;
  final Widget child;
  final double borderRadius;
  final PhotoTransformCallback? onTransformChanged;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: PhotoTransformDetector(
        zoom: zoom,
        offset: offset,
        onTransformChanged: onTransformChanged,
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
class FramedPhotoView extends StatefulWidget {
  const FramedPhotoView({
    super.key,
    required this.layout,
    this.photoBytes,
    this.onTransformChanged,
  });

  final BoothLayoutConfig layout;
  final Uint8List? photoBytes;
  final PhotoTransformCallback? onTransformChanged;

  @override
  State<FramedPhotoView> createState() => _FramedPhotoViewState();
}

class _FramedPhotoViewState extends State<FramedPhotoView> {
  bool _isGesturing = false;

  @override
  Widget build(BuildContext context) {
    final layout = widget.layout;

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
              ? Image.memory(
                  widget.photoBytes!,
                  fit: fit,
                  gaplessPlayback: true,
                )
              : const _SamplePhotoPlaceholder();

          return PhotoTransformDetector(
            zoom: layout.photoZoom,
            offset: layout.photoOffset,
            normalizedSize: slotRect.size,
            onTransformChanged: widget.onTransformChanged,
            onGesturingChanged: widget.onTransformChanged == null
                ? null
                : (active) {
                    if (_isGesturing != active) {
                      setState(() => _isGesturing = active);
                    }
                  },
            child: Stack(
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
                if (_isGesturing)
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
              ],
            ),
          );
        },
      ),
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
