// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../services/booth_layout.dart';

/// Shared Zoom In / Zoom Out control bar used on both the Layout Sheet and
/// Photo Preview screen.
class LayoutZoomControls extends StatelessWidget {
  const LayoutZoomControls({
    super.key,
    required this.zoom,
    required this.onZoomChanged,
    this.enabled = true,
  });

  final double zoom;
  final ValueChanged<double> onZoomChanged;
  final bool enabled;

  static const double _step = 0.1;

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
            divisions: 25,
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
        TextButton(
          onPressed: enabled && (zoom - 1.0).abs() > 0.001
              ? () => onZoomChanged(1.0)
              : null,
          child: Text('$percent%'),
        ),
      ],
    );
  }
}
