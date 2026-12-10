// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../services/booth_layout.dart';
import '../services/booth_settings.dart';
import '../services/dev_logger.dart';
import '../services/layout_picker_service.dart';
import 'framed_photo_view.dart';
import 'layout_zoom_controls.dart';

/// Opens the modal Layout Picker sheet so the user can choose a layout from the
/// iPad/device gallery and adjust photo zoom.
Future<void> showLayoutEditorSheet(
  BuildContext context, {
  BoothSettings? settings,
  DevLogger? logger,
  Future<BoothLayoutConfig?> Function()? pickFromGallery,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.85,
      child: LayoutEditorSheet(
        settings: settings ?? BoothSettings.instance,
        logger: logger ?? DevLogger.instance,
        pickFromGallery: pickFromGallery,
      ),
    ),
  );
}

/// Modal sheet for choosing a layout image from the gallery and adjusting
/// only photo zoom (zoom in / zoom out) using a placeholder preview.
class LayoutEditorSheet extends StatefulWidget {
  const LayoutEditorSheet({
    super.key,
    required this.settings,
    required this.logger,
    this.pickFromGallery,
  });

  final BoothSettings settings;
  final DevLogger logger;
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
                'Pick a frame or background layout from your iPad Photos gallery. '
                'Captured photos will be placed into the layout automatically.',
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

    return LayoutBuilder(
      builder: (context, constraints) {
        final previewMaxHeight =
            (constraints.maxHeight * 0.46).clamp(160.0, 340.0);

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: previewMaxHeight,
                  maxWidth: 480,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: theme.colorScheme.outlineVariant,
                      ),
                    ),
                    // Always show the sample placeholder in layout setup (not the live photo).
                    child: FramedPhotoView(
                      layout: layout,
                      onTransformChanged: (zoom, offset) {
                        widget.settings.setActiveLayout(
                          layout.copyWith(
                            photoZoom: zoom,
                            photoOffsetX: offset.dx,
                            photoOffsetY: offset.dy,
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Center(
              child: FilledButton.tonalIcon(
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
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Photo Zoom', style: theme.textTheme.titleSmall),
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
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
