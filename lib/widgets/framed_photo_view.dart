import 'dart:math' as math;
import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../services/booth_layout.dart';

/// Renders a captured photo (or sample placeholder) placed inside a [BoothLayoutConfig].
class FramedPhotoView extends StatelessWidget {
  const FramedPhotoView({
    super.key,
    required this.layout,
    this.photoBytes,
  });

  final BoothLayoutConfig layout;
  final Uint8List? photoBytes;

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
            ],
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
