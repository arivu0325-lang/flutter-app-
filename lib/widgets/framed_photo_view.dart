import 'dart:math' as math;
import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../services/booth_layout.dart';

/// Renders a captured photo (or sample placeholder) placed inside a [BoothLayoutConfig].
///
/// When [onSlotChanged] is provided, displays an interactive box with corner
/// handles so the user can drag to move where the photo sits on the layout and
/// drag any corner to resize it.
class FramedPhotoView extends StatelessWidget {
  const FramedPhotoView({
    super.key,
    required this.layout,
    this.photoBytes,
    this.onSlotChanged,
    this.onSlotGestureEnd,
  });

  final BoothLayoutConfig layout;
  final Uint8List? photoBytes;
  final ValueChanged<NormalizedRect>? onSlotChanged;
  final VoidCallback? onSlotGestureEnd;

  @override
  Widget build(BuildContext context) {
    final editingSlot = onSlotChanged != null;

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

          final photoChild = photoBytes != null
              ? FittedBox(
                  fit: fit,
                  clipBehavior: Clip.none,
                  child: Image.memory(
                    photoBytes!,
                    gaplessPlayback: true,
                  ),
                )
              : const _SamplePhotoPlaceholder();

          return Stack(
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
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(radius),
                  child: Transform.scale(
                    scale: layout.photoZoom,
                    alignment: Alignment.center,
                    child: SizedBox.expand(child: photoChild),
                  ),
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
              if (editingSlot)
                _SlotPlacementOverlay(
                  canvasSize: size,
                  slot: layout.photoSlot,
                  slotRect: slotRect,
                  cornerRadius: radius,
                  onSlotChanged: onSlotChanged!,
                  onSlotGestureEnd: onSlotGestureEnd,
                ),
            ],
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
            key: const ValueKey('slot_drag_area'),
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) => _startDrag(),
            onPanUpdate: _moveSlot,
            onPanEnd: (_) => _endDrag(),
            onPanCancel: _endDrag,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.tealAccent.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(widget.cornerRadius),
                border: Border.all(color: Colors.tealAccent, width: 2.5),
              ),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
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
                          Icon(
                            Icons.open_with,
                            size: 14,
                            color: Colors.tealAccent,
                          ),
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
