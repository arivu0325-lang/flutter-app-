import 'dart:math' as math;
import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../services/booth_layout.dart';

/// Renders a captured photo (or placeholder) placed inside a [BoothLayoutConfig].
///
/// When [onSlotChanged] is provided, the user can drag the photo slot to
/// reposition it and drag the bottom-right handle to resize it directly.
class FramedPhotoView extends StatelessWidget {
  const FramedPhotoView({
    super.key,
    required this.layout,
    this.photoBytes,
    this.showSlotOutline = false,
    this.onSlotChanged,
  });

  final BoothLayoutConfig layout;
  final Uint8List? photoBytes;
  final bool showSlotOutline;
  final ValueChanged<NormalizedRect>? onSlotChanged;

  @override
  Widget build(BuildContext context) {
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
              ? Image.memory(
                  photoBytes!,
                  fit: fit,
                  gaplessPlayback: true,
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
              if (showSlotOutline || onSlotChanged != null)
                _SlotInteractionOverlay(
                  canvasSize: size,
                  slot: layout.photoSlot,
                  slotRect: slotRect,
                  onSlotChanged: onSlotChanged,
                ),
            ],
          );
        },
      ),
    );
  }
}

class _SlotInteractionOverlay extends StatelessWidget {
  const _SlotInteractionOverlay({
    required this.canvasSize,
    required this.slot,
    required this.slotRect,
    required this.onSlotChanged,
  });

  final Size canvasSize;
  final NormalizedRect slot;
  final Rect slotRect;
  final ValueChanged<NormalizedRect>? onSlotChanged;

  @override
  Widget build(BuildContext context) {
    final handleSize = 28.0;
    final maxHandleLeft = math.max(0.0, canvasSize.width - handleSize);
    final maxHandleTop = math.max(0.0, canvasSize.height - handleSize);
    final handleLeft = (slotRect.right - handleSize / 2).clamp(0.0, maxHandleLeft);
    final handleTop = (slotRect.bottom - handleSize / 2).clamp(0.0, maxHandleTop);

    return Stack(
      children: [
        Positioned.fromRect(
          rect: slotRect,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onPanUpdate: onSlotChanged == null ||
                    canvasSize.width <= 0 ||
                    canvasSize.height <= 0
                ? null
                : (details) {
                    final dx = details.delta.dx / canvasSize.width;
                    final dy = details.delta.dy / canvasSize.height;
                    onSlotChanged!(
                      slot.copyWith(
                        left: slot.left + dx,
                        top: slot.top + dy,
                      ),
                    );
                  },
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(
                  color: Colors.tealAccent,
                  width: 2,
                ),
              ),
            ),
          ),
        ),
        if (onSlotChanged != null)
          Positioned(
            left: handleLeft,
            top: handleTop,
            width: handleSize,
            height: handleSize,
            child: GestureDetector(
              onPanUpdate: canvasSize.width <= 0 || canvasSize.height <= 0
                  ? null
                  : (details) {
                      final dw = details.delta.dx / canvasSize.width;
                      final dh = details.delta.dy / canvasSize.height;
                      onSlotChanged!(
                        slot.copyWith(
                          width: slot.width + dw,
                          height: slot.height + dh,
                        ),
                      );
                    },
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.tealAccent,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.black87, width: 2),
                ),
                child: const Icon(
                  Icons.open_in_full,
                  size: 14,
                  color: Colors.black87,
                ),
              ),
            ),
          ),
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
                'Taken Photo',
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
