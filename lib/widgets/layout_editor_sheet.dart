import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../services/booth_layout.dart';
import '../services/booth_settings.dart';
import '../services/dev_logger.dart';
import '../services/layout_picker_service.dart';
import 'framed_photo_view.dart';
import 'layout_zoom_controls.dart';

/// Opens the modal Layout Picker & Place Adjustment sheet so the user can
/// choose a layout from the gallery and drag/resize where the taken photo sits.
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

/// Modal sheet for choosing a layout image from the gallery and adjusting
/// where the taken photo is placed inside the layout.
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
                'Pick a frame or background layout from your gallery, then '
                'drag the box or corners to set where your photo sits.',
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
    final nextFit = layout.photoFit == PhotoSlotFit.cover
        ? PhotoSlotFit.contain
        : PhotoSlotFit.cover;
    final nextLayer = layout.placementMode == LayoutPlacementMode.behindLayout
        ? LayoutPlacementMode.onTopOfLayout
        : LayoutPlacementMode.behindLayout;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(
            'Drag the box to move where your photo sits • Drag corners to resize',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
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
                    onSlotChanged: (nextSlot) {
                      widget.settings.setActiveLayout(
                        layout.copyWith(photoSlot: nextSlot),
                        persist: false,
                      );
                    },
                    onSlotGestureEnd: widget.settings.persistActiveLayout,
                  ),
                ),
              ),
            ),
          ),
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: BoxDecoration(
            color:
                theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
            border: Border(
              top: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 205),
            child: SingleChildScrollView(
              child: Column(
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
                        avatar: const Icon(
                          Icons.center_focus_strong_outlined,
                          size: 16,
                        ),
                        label: const Text('Centered'),
                        onPressed: () {
                          widget.settings.setActiveLayout(
                            layout.copyWith(
                              photoSlot: NormalizedRect.centeredCard,
                            ),
                          );
                        },
                      ),
                      ActionChip(
                        avatar: const Icon(Icons.fullscreen, size: 16),
                        label: const Text('Full Frame'),
                        onPressed: () {
                          widget.settings.setActiveLayout(
                            layout.copyWith(
                              photoSlot: NormalizedRect.fullFrame,
                            ),
                          );
                        },
                      ),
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
                            : const Icon(
                                Icons.photo_library_outlined,
                                size: 18,
                              ),
                        label: const Text('Change Layout'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  LayoutZoomControls(
                    zoom: layout.photoZoom,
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
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
