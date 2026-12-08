import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../services/booth_layout.dart';
import '../services/booth_settings.dart';
import '../services/dev_logger.dart';
import '../services/layout_picker_service.dart';
import 'framed_photo_view.dart';

/// Opens the modal Layout Picker & Placement Editor sheet so the user can pick
/// a layout from the iPad/device gallery and customize how the taken photo
/// fits inside it.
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
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.9,
      child: LayoutEditorSheet(
        settings: settings ?? BoothSettings.instance,
        logger: logger ?? DevLogger.instance,
        previewPhotoBytes: previewPhotoBytes,
        pickFromGallery: pickFromGallery,
      ),
    ),
  );
}

/// Interactive sheet for choosing a gallery layout image and configuring
/// where and how captured photos are placed inside the layout.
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
      widget.logger.error('Layout', 'Failed to load gallery layout', details: '$error');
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

  void _updateLayout(BoothLayoutConfig next) {
    widget.settings.setActiveLayout(next);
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
              padding: const EdgeInsets.fromLTRB(20, 4, 12, 12),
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
                              widget.logger.info('Layout', 'Cleared active layout');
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
                'Pick a PNG frame with a transparent cutout or any background '
                'layout from your iPad Photos gallery. Every captured photo will '
                'be placed inside it automatically.',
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
    final slot = layout.photoSlot;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 340, maxWidth: 480),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                ),
                child: FramedPhotoView(
                  layout: layout,
                  photoBytes: widget.previewPhotoBytes,
                  showSlotOutline: true,
                  onSlotChanged: (nextSlot) {
                    _updateLayout(layout.copyWith(photoSlot: nextSlot));
                  },
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Drag the teal box to move the photo, or drag the corner handle to resize.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            FilledButton.tonalIcon(
              onPressed: _isLoading ? null : _pickLayout,
              icon: _isLoading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.photo_library_outlined),
              label: const Text('Change Layout from Gallery'),
            ),
            if (layout.detectedCutout != null)
              ActionChip(
                avatar: const Icon(Icons.auto_fix_high, size: 18),
                label: const Text('Auto Cutout'),
                onPressed: () {
                  _updateLayout(
                    layout.copyWith(
                      placementMode: LayoutPlacementMode.behindLayout,
                      photoSlot: layout.detectedCutout,
                    ),
                  );
                },
              ),
            ActionChip(
              avatar: const Icon(Icons.crop_free, size: 18),
              label: const Text('Centered Card'),
              onPressed: () {
                _updateLayout(
                  layout.copyWith(photoSlot: NormalizedRect.centeredCard),
                );
              },
            ),
            ActionChip(
              avatar: const Icon(Icons.fullscreen, size: 18),
              label: const Text('Full Frame'),
              onPressed: () {
                _updateLayout(
                  layout.copyWith(photoSlot: NormalizedRect.fullFrame),
                );
              },
            ),
          ],
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Placement Layer', style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<LayoutPlacementMode>(
                    segments: [
                      for (final mode in LayoutPlacementMode.values)
                        ButtonSegment(
                          value: mode,
                          label: Text(mode.label),
                        ),
                    ],
                    selected: {layout.placementMode},
                    onSelectionChanged: (selected) {
                      _updateLayout(
                        layout.copyWith(placementMode: selected.first),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  layout.placementMode.description,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                Text('Photo Fit', style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<PhotoSlotFit>(
                    segments: [
                      for (final fit in PhotoSlotFit.values)
                        ButtonSegment(
                          value: fit,
                          label: Text(fit.label),
                        ),
                    ],
                    selected: {layout.photoFit},
                    onSelectionChanged: (selected) {
                      _updateLayout(layout.copyWith(photoFit: selected.first));
                    },
                  ),
                ),
                const SizedBox(height: 14),
                Text('Slot Width: ${(slot.width * 100).round()}%'),
                Slider(
                  value: slot.width,
                  min: 0.15,
                  max: 1.0,
                  onChanged: (value) {
                    _updateLayout(
                      layout.copyWith(photoSlot: slot.copyWith(width: value)),
                    );
                  },
                ),
                Text('Slot Height: ${(slot.height * 100).round()}%'),
                Slider(
                  value: slot.height,
                  min: 0.15,
                  max: 1.0,
                  onChanged: (value) {
                    _updateLayout(
                      layout.copyWith(photoSlot: slot.copyWith(height: value)),
                    );
                  },
                ),
                Text(
                  'Rounded Corners: ${(layout.cornerRadiusFraction * 100).round()}%',
                ),
                Slider(
                  value: layout.cornerRadiusFraction,
                  min: 0.0,
                  max: 0.2,
                  onChanged: (value) {
                    _updateLayout(
                      layout.copyWith(cornerRadiusFraction: value),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
