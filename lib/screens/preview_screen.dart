import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../services/booth_layout.dart';
import '../services/booth_settings.dart';
import '../services/dev_logger.dart';
import '../services/photo_printer.dart';
import '../widgets/framed_photo_view.dart';
import '../widgets/layout_editor_sheet.dart';
import '../widgets/layout_zoom_controls.dart';

/// Displays the captured photo (placed inside the active gallery layout when
/// selected) and lets the user adjust layout, print, or retake.
class PreviewScreen extends StatefulWidget {
  const PreviewScreen({
    super.key,
    required this.imageBytes,
    this.initialPaperSize,
    this.settings,
    this.logger,
    this.pickLayoutFromGallery,
  });

  final Uint8List imageBytes;
  final PrintPaperSize? initialPaperSize;
  final BoothSettings? settings;
  final DevLogger? logger;
  final Future<BoothLayoutConfig?> Function()? pickLayoutFromGallery;

  @override
  State<PreviewScreen> createState() => _PreviewScreenState();
}

class _PreviewScreenState extends State<PreviewScreen> {
  late PrintPaperSize _selectedPaperSize;
  late final BoothSettings _settings;
  late final DevLogger _logger;
  bool _isPrinting = false;
  double _normalZoom = 1.0;
  Offset _normalOffset = Offset.zero;

  @override
  void initState() {
    super.initState();
    _settings = widget.settings ?? BoothSettings.instance;
    _selectedPaperSize =
        widget.initialPaperSize ?? _settings.defaultPaperSize;
    _logger = widget.logger ?? DevLogger.instance;
  }

  Future<void> _openLayoutSheet() {
    return showLayoutEditorSheet(
      context,
      settings: _settings,
      logger: _logger,
      previewPhotoBytes: widget.imageBytes,
      pickFromGallery: widget.pickLayoutFromGallery,
    );
  }

  Future<void> _handlePrint() async {
    if (_isPrinting) return;
    setState(() => _isPrinting = true);
    final activeLayout = _settings.activeLayout;
    _logger.info(
      'Printer',
      'Print requested (${_selectedPaperSize.label}'
          '${activeLayout != null ? ', layout=${activeLayout.name}' : ''})',
    );

    try {
      final printed = await PhotoPrinter.printPhoto(
        widget.imageBytes,
        paperSize: _selectedPaperSize,
        layout: activeLayout,
        photoZoom: _normalZoom,
        photoOffset: _normalOffset,
      );
      if (printed) {
        _logger.recordPrintCompleted();
        _logger.info('Printer', 'Photo sent to printer (${_selectedPaperSize.label})');
      } else {
        _logger.warn('Printer', 'Print job cancelled by user');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            printed
                ? 'Sent photo to printer.'
                : 'Print job was cancelled.',
          ),
        ),
      );
    } catch (error) {
      _logger.error('Printer', 'Print job failed', details: '$error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Theme.of(context).colorScheme.error,
          content: Text('Failed to print: $error'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isPrinting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ListenableBuilder(
      listenable: _settings,
      builder: (context, _) {
        final activeLayout = _settings.activeLayout;
        final isNormalAdjusted = activeLayout == null &&
            ((_normalZoom - 1.0).abs() > 0.001 ||
                _normalOffset != Offset.zero);

        return Scaffold(
          appBar: AppBar(
            title: const Text('Photo Preview'),
            leading: IconButton(
              icon: const Icon(Icons.arrow_back),
              tooltip: 'Retake',
              onPressed: () => Navigator.of(context).pop(),
            ),
            actions: [
              if (!_settings.kioskMode)
                TextButton.icon(
                  onPressed: _isPrinting ? null : _openLayoutSheet,
                  icon: Icon(
                    activeLayout != null
                        ? Icons.dashboard_customize
                        : Icons.photo_library_outlined,
                  ),
                  label: Text(activeLayout != null ? 'Change Layout' : 'Layout'),
                ),
            ],
          ),
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Center(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: isNormalAdjusted ? Colors.white : Colors.black,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: theme.colorScheme.outlineVariant,
                            ),
                          ),
                          child: activeLayout != null
                              ? FramedPhotoView(
                                  layout: activeLayout,
                                  photoBytes: widget.imageBytes,
                                  onTransformChanged: _isPrinting
                                      ? null
                                      : (zoom, offset) {
                                          _settings.setActiveLayout(
                                            activeLayout.copyWith(
                                              photoZoom: zoom,
                                              photoOffsetX: offset.dx,
                                              photoOffsetY: offset.dy,
                                            ),
                                            persist: false,
                                          );
                                        },
                                  onTransformGestureEnd: _isPrinting
                                      ? null
                                      : _settings.persistActiveLayout,
                                )
                              : PinchPanPhotoBox(
                                  zoom: _normalZoom,
                                  offset: _normalOffset,
                                  borderRadius: 16,
                                  onTransformChanged: _isPrinting
                                      ? null
                                      : (zoom, offset) {
                                          setState(() {
                                            _normalZoom = zoom;
                                            _normalOffset = offset;
                                          });
                                        },
                                  child: SizedBox.expand(
                                    child: FittedBox(
                                      fit: BoxFit.contain,
                                      clipBehavior: Clip.none,
                                      child: Image.memory(
                                        widget.imageBytes,
                                        gaplessPlayback: true,
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest
                        .withValues(alpha: 0.45),
                    border: Border(
                      top: BorderSide(color: theme.colorScheme.outlineVariant),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Drag with 1 finger to move • Pinch with 2 fingers to zoom',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      LayoutZoomControls(
                        zoom: activeLayout?.photoZoom ?? _normalZoom,
                        offset: activeLayout?.photoOffset ?? _normalOffset,
                        enabled: !_isPrinting,
                        onZoomChanged: (zoom) {
                          if (activeLayout != null) {
                            _settings.setActiveLayout(
                              activeLayout.copyWith(photoZoom: zoom),
                            );
                          } else {
                            setState(() => _normalZoom = zoom);
                          }
                        },
                        onReset: () {
                          if (activeLayout != null) {
                            _settings.setActiveLayout(
                              activeLayout.copyWith(
                                photoZoom: 1.0,
                                photoOffsetX: 0.0,
                                photoOffsetY: 0.0,
                              ),
                            );
                          } else {
                            setState(() {
                              _normalZoom = 1.0;
                              _normalOffset = Offset.zero;
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 4),
                      if (!_settings.kioskMode) ...[
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Icon(
                              Icons.dashboard_customize_outlined,
                              size: 18,
                            ),
                            Text(
                              activeLayout != null
                                  ? 'Layout: ${activeLayout.name}'
                                  : 'Layout: None (Plain photo)',
                            ),
                            OutlinedButton.icon(
                              onPressed: _isPrinting ? null : _openLayoutSheet,
                              icon: const Icon(
                                Icons.photo_library_outlined,
                                size: 18,
                              ),
                              label: Text(
                                activeLayout != null
                                    ? 'Change Layout'
                                    : 'Choose from Gallery',
                              ),
                            ),
                            if (activeLayout != null)
                              IconButton(
                                tooltip: 'Remove Layout',
                                onPressed: _isPrinting
                                    ? null
                                    : () => _settings.clearActiveLayout(),
                                icon: const Icon(Icons.close, size: 18),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                      ],
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.description_outlined, size: 18),
                          const SizedBox(width: 8),
                          const Text('Paper size:'),
                          const SizedBox(width: 12),
                          DropdownButton<PrintPaperSize>(
                            value: _selectedPaperSize,
                            onChanged: _isPrinting
                                ? null
                                : (size) {
                                    if (size != null) {
                                      setState(() => _selectedPaperSize = size);
                                    }
                                  },
                            items: PrintPaperSize.values
                                .map(
                                  (size) => DropdownMenuItem(
                                    value: size,
                                    child: Text(size.label),
                                  ),
                                )
                                .toList(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _isPrinting
                                  ? null
                                  : () => Navigator.of(context).pop(),
                              icon: const Icon(Icons.refresh),
                              label: const Text('Retake'),
                              style: OutlinedButton.styleFrom(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 16),
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            flex: 2,
                            child: FilledButton.icon(
                              onPressed: _isPrinting ? null : _handlePrint,
                              icon: _isPrinting
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.print),
                              label: Text(
                                _isPrinting
                                    ? 'Preparing Print...'
                                    : 'Print Photo',
                              ),
                              style: FilledButton.styleFrom(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 16),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
