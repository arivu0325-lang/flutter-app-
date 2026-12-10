import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../services/booth_layout.dart';
import '../services/booth_settings.dart';
import '../services/dev_logger.dart';
import '../services/layout_picker_service.dart';
import 'framed_photo_view.dart';
import 'layout_zoom_controls.dart';

/// Opens the modal Layout Picker & Adjustment sheet so the user can choose a
/// layout from the gallery, pinch/drag the taken photo, and adjust where the
/// photo sits on the layout.
Future<void> showLayoutEditorSheet(
  BuildContext context, {
  BoothSettings? settings,
  DevLogger? logger,
  Uint8List? previewPhotoBytes,
  Future<BoothLayoutConfig?> Function()? pickFromGallery,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    enableDrag: false,
    useSafeArea: true,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.92,
      child: LayoutEditorSheet(
        settings: settings ?? BoothSettings.instance,
        logger: logger ?? DevLogger.instance,
        previewPhotoBytes: previewPhotoBytes,
        pickFromGallery: pickFromGallery,
      ),
    ),
  );
}

enum _LayoutEditMode {
  adjustPhoto,
  adjustPlace,
}

/// Modal sheet for choosing a layout image from the gallery and interactively
/// adjusting the taken photo (finger zoom in/out & drag) as well as its
/// placement box on the layout.
class LayoutEditorSheet extends StatefulWidget {
  const LayoutEditorSheet({
    super.key,
    required this.settings,
    required this.logger,
    this.previewPhotoBytes,
    this.pickFromGallery,
  });

  final BoothSettings settings;
  final DevLogger logger;
  final Uint8List? previewPhotoBytes;
  final Future<BoothLayoutConfig?> Function()? pickFromGallery;

  @override
  State<LayoutEditorSheet> createState() => _LayoutEditorSheetState();
}

class _LayoutEditorSheetState extends State<LayoutEditorSheet> {
  bool _isLoading = false;
  _LayoutEditMode _editMode = _LayoutEditMode.adjustPhoto;

  Future<void> _pickLayout() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);

    try {
      final pickerFn =
          widget.pickFromGallery ?? LayoutPickerService.pickFromGallery;
      final picked = await pickerFn();
      if (picked == null) return;

      widget.settings.setActiveLayout(picked);
      widget.logger.info(
        'Layout',
        'Selected layout "${picked.name}" '
            '(${picked.imageWidth}x${picked.imageHeight}, '
            'mode=${picked.placementMode.name}, '
            'cutout=${picked.hasTransparentCutout})',
      );
    } catch (error) {
      widget.logger
          .error('Layout', 'Failed to load gallery layout', details: '$error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Theme.of(context).colorScheme.error,
          content: Text('Could not load layout: $error'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ListenableBuilder(
      listenable: widget.settings,
      builder: (context, _) {
        final layout = widget.settings.activeLayout;

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 12, 10),
              child: Row(
                children: [
                  const Icon(Icons.dashboard_customize_outlined),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Photo Layout',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  if (layout != null)
                    TextButton.icon(
                      onPressed: _isLoading
                          ? null
                          : () {
                              widget.settings.clearActiveLayout();
                              widget.logger
                                  .info('Layout', 'Cleared active layout');
                            },
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Remove'),
                    ),
                  const SizedBox(width: 4),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Done'),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: layout == null
                  ? _buildEmptyState(context)
                  : _buildEditorBody(context, layout),
            ),
          ],
        );
      },
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.photo_library_outlined,
                size: 64,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text(
                'Choose a Layout from Gallery',
                style: theme.textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'Pick a frame or background layout from your gallery. '
                'Your photo can be zoomed with fingers and placed cleanly inside it.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _isLoading ? null : _pickLayout,
                icon: _isLoading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.add_photo_alternate_outlined),
                label: Text(
                  _isLoading ? 'Loading Layout...' : 'Choose from Gallery',
                ),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 16,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEditorBody(BuildContext context, BoothLayoutConfig layout) {
    final theme = Theme.of(context);
    final isPhotoMode = _editMode == _LayoutEditMode.adjustPhoto;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: Column(
            children: [
              SegmentedButton<_LayoutEditMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: _LayoutEditMode.adjustPhoto,
                    icon: Icon(Icons.pinch_outlined, size: 18),
                    label: Text('Zoom & Move Photo'),
                  ),
                  ButtonSegment(
                    value: _LayoutEditMode.adjustPlace,
                    icon: Icon(Icons.crop_free, size: 18),
                    label: Text('Adjust Place'),
                  ),
                ],
                selected: {_editMode},
                onSelectionChanged: (selected) {
                  setState(() => _editMode = selected.first);
                },
              ),
              const SizedBox(height: 6),
              Text(
                isPhotoMode
                    ? 'Drag with 1 finger to move photo • Pinch with 2 fingers to zoom'
                    : 'Drag box to move photo place • Drag corners to resize',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: theme.colorScheme.outlineVariant,
                    ),
                  ),
                  child: FramedPhotoView(
                    layout: layout,
                    photoBytes: widget.previewPhotoBytes,
                    onTransformChanged: isPhotoMode
                        ? (zoom, offset) {
                            widget.settings.setActiveLayout(
                              layout.copyWith(
                                photoZoom: zoom,
                                photoOffsetX: offset.dx,
                                photoOffsetY: offset.dy,
                              ),
                              persist: false,
                            );
                          }
                        : null,
                    onTransformGestureEnd: isPhotoMode
                        ? widget.settings.persistActiveLayout
                        : null,
                    onSlotChanged: !isPhotoMode
                        ? (nextSlot) {
                            widget.settings.setActiveLayout(
                              layout.copyWith(photoSlot: nextSlot),
                              persist: false,
                            );
                          }
                        : null,
                    onSlotGestureEnd: !isPhotoMode
                        ? widget.settings.persistActiveLayout
                        : null,
                  ),
                ),
              ),
            ),
          ),
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          decoration: BoxDecoration(
            color:
                theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
            border: Border(
              top: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 200),
            child: SingleChildScrollView(
              child: isPhotoMode
                  ? _buildPhotoControls(context, layout)
                  : _buildPlaceControls(context, layout),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPhotoControls(BuildContext context, BoothLayoutConfig layout) {
    final nextFit = layout.photoFit == PhotoSlotFit.cover
        ? PhotoSlotFit.contain
        : PhotoSlotFit.cover;
    final nextLayer = layout.placementMode == LayoutPlacementMode.behindLayout
        ? LayoutPlacementMode.onTopOfLayout
        : LayoutPlacementMode.behindLayout;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LayoutZoomControls(
          zoom: layout.photoZoom,
          offset: layout.photoOffset,
          onZoomChanged: (zoom) {
            widget.settings.setActiveLayout(
              layout.copyWith(photoZoom: zoom),
            );
          },
          onReset: () {
            widget.settings.setActiveLayout(
              layout.copyWith(
                photoZoom: 1.0,
                photoOffsetX: 0.0,
                photoOffsetY: 0.0,
              ),
            );
          },
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          alignment: WrapAlignment.center,
          children: [
            ActionChip(
              avatar: Icon(
                layout.photoFit == PhotoSlotFit.cover
                    ? Icons.fit_screen_outlined
                    : Icons.aspect_ratio_outlined,
                size: 16,
              ),
              label: Text(
                layout.photoFit == PhotoSlotFit.cover
                    ? 'Fit: Fill Slot'
                    : 'Fit: Entire Photo',
              ),
              onPressed: () {
                widget.settings.setActiveLayout(
                  layout.copyWith(photoFit: nextFit),
                );
              },
            ),
            ActionChip(
              avatar: const Icon(Icons.layers_outlined, size: 16),
              label: Text('Layer: ${layout.placementMode.label}'),
              onPressed: () {
                widget.settings.setActiveLayout(
                  layout.copyWith(placementMode: nextLayer),
                );
              },
            ),
            FilledButton.tonalIcon(
              onPressed: _isLoading ? null : _pickLayout,
              icon: _isLoading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.photo_library_outlined, size: 18),
              label: const Text('Change Layout'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPlaceControls(BuildContext context, BoothLayoutConfig layout) {
    final nextLayer = layout.placementMode == LayoutPlacementMode.behindLayout
        ? LayoutPlacementMode.onTopOfLayout
        : LayoutPlacementMode.behindLayout;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          alignment: WrapAlignment.center,
          children: [
            if (layout.detectedCutout != null)
              ActionChip(
                avatar: const Icon(Icons.auto_fix_high, size: 16),
                label: const Text('Auto Cutout'),
                onPressed: () {
                  widget.settings.setActiveLayout(
                    layout.copyWith(
                      photoSlot: layout.detectedCutout,
                      placementMode: LayoutPlacementMode.behindLayout,
                    ),
                  );
                },
              ),
            ActionChip(
              avatar: const Icon(Icons.center_focus_strong_outlined, size: 16),
              label: const Text('Centered'),
              onPressed: () {
                widget.settings.setActiveLayout(
                  layout.copyWith(photoSlot: NormalizedRect.centeredCard),
                );
              },
            ),
            ActionChip(
              avatar: const Icon(Icons.fullscreen, size: 16),
              label: const Text('Full Frame'),
              onPressed: () {
                widget.settings.setActiveLayout(
                  layout.copyWith(photoSlot: NormalizedRect.fullFrame),
                );
              },
            ),
            ActionChip(
              avatar: const Icon(Icons.layers_outlined, size: 16),
              label: Text('Layer: ${layout.placementMode.label}'),
              onPressed: () {
                widget.settings.setActiveLayout(
                  layout.copyWith(placementMode: nextLayer),
                );
              },
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            const Text('Corners'),
            Expanded(
              child: Slider(
                value: layout.cornerRadiusFraction,
                min: 0.0,
                max: 0.2,
                divisions: 20,
                label: '${(layout.cornerRadiusFraction * 100).round()}%',
                onChanged: (value) {
                  widget.settings.setActiveLayout(
                    layout.copyWith(cornerRadiusFraction: value),
                    persist: false,
                  );
                },
                onChangeEnd: (_) => widget.settings.persistActiveLayout(),
              ),
            ),
            Text('${(layout.cornerRadiusFraction * 100).round()}%'),
          ],
        ),
      ],
    );
  }
}
