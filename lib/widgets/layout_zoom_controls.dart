// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../services/booth_layout.dart';

/// Shared Zoom In / Zoom Out and position-reset control bar used on both the
/// Layout Sheet and Photo Preview screen.
class LayoutZoomControls extends StatelessWidget {
  const LayoutZoomControls({
    super.key,
    required this.zoom,
    required this.onZoomChanged,
    this.offset = Offset.zero,
    this.onReset,
    this.enabled = true,
  });

  final double zoom;
  final ValueChanged<double> onZoomChanged;
  final Offset offset;
  final VoidCallback? onReset;
  final bool enabled;

  static const double _step = 0.1;
  static final int _sliderDivisions =
      ((BoothLayoutConfig.maxPhotoZoom - BoothLayoutConfig.minPhotoZoom) /
              _step)
          .round();

  double _clampZoom(double value) => value.clamp(
        BoothLayoutConfig.minPhotoZoom,
        BoothLayoutConfig.maxPhotoZoom,
      );

  @override
  Widget build(BuildContext context) {
    final canZoomOut =
        enabled && zoom > BoothLayoutConfig.minPhotoZoom + 0.001;
    final canZoomIn =
        enabled && zoom < BoothLayoutConfig.maxPhotoZoom - 0.001;
    final isZoomModified = (zoom - 1.0).abs() > 0.001;
    final isMoved = offset.dx.abs() > 0.001 || offset.dy.abs() > 0.001;
    final canReset = enabled && (isZoomModified || isMoved);
    final percent = (zoom * 100).round();

    return Row(
      children: [
        IconButton(
          tooltip: 'Zoom Out',
          onPressed: canZoomOut
              ? () => onZoomChanged(_clampZoom(zoom - _step))
              : null,
          icon: const Icon(Icons.zoom_out),
        ),
        Expanded(
          child: Slider(
            value: _clampZoom(zoom),
            min: BoothLayoutConfig.minPhotoZoom,
            max: BoothLayoutConfig.maxPhotoZoom,
            divisions: _sliderDivisions,
            label: '$percent%',
            onChanged: enabled ? onZoomChanged : null,
          ),
        ),
        IconButton(
          tooltip: 'Zoom In',
          onPressed: canZoomIn
              ? () => onZoomChanged(_clampZoom(zoom + _step))
              : null,
          icon: const Icon(Icons.zoom_in),
        ),
        Tooltip(
          message: canReset ? 'Reset Zoom & Position' : 'Current Zoom',
          child: TextButton(
            onPressed: canReset
                ? () {
                    if (onReset != null) {
                      onReset!();
                    } else {
                      onZoomChanged(1.0);
                    }
                  }
                : null,
            child: Text(isMoved && !isZoomModified ? 'Center' : '$percent%'),
          ),
        ),
      ],
    );
  }
}
