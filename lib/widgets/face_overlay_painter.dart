// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Draws corner-bracket bounding boxes over detected faces in the camera preview.
class FaceOverlayPainter extends CustomPainter {
  FaceOverlayPainter({
    required this.faceBoxes,
    required this.imageSize,
    required this.isFrontCamera,
    required this.isCountingDown,
  });

  /// Normalized or pixel-space bounding rectangles in the source image coordinates.
  final List<Rect> faceBoxes;

  /// Source camera image dimensions (width x height).
  final Size imageSize;

  /// Mirrors horizontal coordinates when rendering a front-facing preview.
  final bool isFrontCamera;

  /// Highlights brackets green when the 5-second countdown is active.
  final bool isCountingDown;

  @override
  void paint(Canvas canvas, Size size) {
    if (faceBoxes.isEmpty || imageSize.width <= 0 || imageSize.height <= 0) {
      return;
    }

    final color = isCountingDown ? Colors.greenAccent : Colors.amberAccent;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;

    final scaleX = size.width / imageSize.width;
    final scaleY = size.height / imageSize.height;

    for (final rawRect in faceBoxes) {
      final left = isFrontCamera
          ? size.width - (rawRect.right * scaleX)
          : rawRect.left * scaleX;
      final right = isFrontCamera
          ? size.width - (rawRect.left * scaleX)
          : rawRect.right * scaleX;
      final top = rawRect.top * scaleY;
      final bottom = rawRect.bottom * scaleY;

      final rect = Rect.fromLTRB(left, top, right, bottom);
      final corner = (rect.shortestSide * 0.22).clamp(14.0, 36.0);

      // Top-left bracket
      canvas.drawLine(rect.topLeft, rect.topLeft + Offset(corner, 0), paint);
      canvas.drawLine(rect.topLeft, rect.topLeft + Offset(0, corner), paint);

      // Top-right bracket
      canvas.drawLine(rect.topRight, rect.topRight + Offset(-corner, 0), paint);
      canvas.drawLine(rect.topRight, rect.topRight + Offset(0, corner), paint);

      // Bottom-left bracket
      canvas.drawLine(rect.bottomLeft, rect.bottomLeft + Offset(corner, 0), paint);
      canvas.drawLine(rect.bottomLeft, rect.bottomLeft + Offset(0, -corner), paint);

      // Bottom-right bracket
      canvas.drawLine(rect.bottomRight, rect.bottomRight + Offset(-corner, 0), paint);
      canvas.drawLine(rect.bottomRight, rect.bottomRight + Offset(0, -corner), paint);
    }
  }

  @override
  bool shouldRepaint(covariant FaceOverlayPainter oldDelegate) {
    return oldDelegate.faceBoxes != faceBoxes ||
        oldDelegate.imageSize != imageSize ||
        oldDelegate.isFrontCamera != isFrontCamera ||
        oldDelegate.isCountingDown != isCountingDown;
  }
}
