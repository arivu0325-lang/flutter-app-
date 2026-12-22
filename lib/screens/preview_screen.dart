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

/// Displays the captured photo on a full print-paper preview canvas (matching
/// the selected paper ratio and active layout) with a slim top bar and slim
/// bottom bar that work in both Portrait and Landscape orientations.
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
        printer: _settings.selectedPrinter,
        paperSize: _selectedPaperSize,
        layout: activeLayout,
      );
      if (printed) {
        _logger.recordPrintCompleted();
        _logger.info(
          'Printer',
          'Photo sent directly to printer (${_selectedPaperSize.label})',
        );
      } else {
        _logger.warn('Printer', 'Print job was not completed by printer');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            printed
                ? 'Sent photo directly to printer.'
                : 'Print job was cancelled.',
          ),
        ),
      );
    } on NoPrinterSelectedException catch (error) {
      _logger.warn('Printer', error.message);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Theme.of(context).colorScheme.error,
          content: Text(error.message),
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

  double _paperAspectRatio(BoothLayoutConfig? activeLayout) {
    final baseFormat = (activeLayout != null && activeLayout.aspectRatio > 1.05)
        ? _selectedPaperSize.format.landscape
        : _selectedPaperSize.format;
    if (baseFormat.height <= 0) return 4 / 6;
    return baseFormat.width / baseFormat.height;
  }

  Widget _buildBottomBar(
    BuildContext context,
    BoothLayoutConfig? activeLayout,
  ) {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
        border: Border(
          top: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!_settings.kioskMode && activeLayout != null) ...[
            Row(
              children: [
                const Icon(Icons.dashboard_customize_outlined, size: 16),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Layout: ${activeLayout.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium,
                  ),
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: _isPrinting ? null : _openLayoutSheet,
                  icon: const Icon(Icons.tune, size: 16),
                  label: const Text('Adjust Place'),
                ),
                IconButton(
                  tooltip: 'Remove Layout',
                  visualDensity: VisualDensity.compact,
                  onPressed:
                      _isPrinting ? null : () => _settings.clearActiveLayout(),
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
            LayoutZoomControls(
              zoom: activeLayout.photoZoom,
              enabled: !_isPrinting,
              onZoomChanged: (zoom) {
                _settings.setActiveLayout(
                  activeLayout.copyWith(photoZoom: zoom),
                );
              },
              onReset: () {
                _settings.setActiveLayout(
                  activeLayout.copyWith(
                    photoZoom: 1.0,
                    photoOffsetX: 0.0,
                    photoOffsetY: 0.0,
                  ),
                );
              },
            ),
          ],
          Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (!_settings.kioskMode && activeLayout == null) ...[
                    Text(
                      'Layout: None (Plain photo)',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _isPrinting ? null : _openLayoutSheet,
                      icon: const Icon(Icons.photo_library_outlined, size: 18),
                      label: const Text('Choose from Gallery'),
                    ),
                  ],
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.description_outlined, size: 18),
                      const SizedBox(width: 6),
                      DropdownButton<PrintPaperSize>(
                        isDense: true,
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
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    onPressed:
                        _isPrinting ? null : () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Retake'),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: _isPrinting ? null : _handlePrint,
                    icon: _isPrinting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.print, size: 18),
                    label: Text(
                      _isPrinting ? 'Opening Printer...' : 'Print Photo',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ListenableBuilder(
      listenable: _settings,
      builder: (context, _) {
        final activeLayout = _settings.activeLayout;
        final paperRatio = _paperAspectRatio(activeLayout);

        return Scaffold(
          appBar: AppBar(
            toolbarHeight: 48,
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
                    size: 18,
                  ),
                  label: Text(activeLayout != null ? 'Edit Layout' : 'Layout'),
                ),
            ],
          ),
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: Container(
                    width: double.infinity,
                    color: theme.colorScheme.surfaceContainerLowest,
                    padding: const EdgeInsets.all(14),
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: paperRatio,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(4),
                            boxShadow: const [
                              BoxShadow(
                                color: Colors.black38,
                                blurRadius: 14,
                                offset: Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: CustomPaint(
                              painter: _DashedBorderPainter(),
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: Center(
                                  child: activeLayout != null
                                      ? FramedPhotoView(
                                          layout: activeLayout,
                                          photoBytes: widget.imageBytes,
                                        )
                                      : Image.memory(
                                          widget.imageBytes,
                                          fit: BoxFit.contain,
                                        ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                _buildBottomBar(context, activeLayout),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black26
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    const dash = 4.0;
    const gap = 3.0;

    void drawDashedLine(Offset start, Offset end) {
      final total = (end - start).distance;
      if (total <= 0) return;
      final dir = (end - start) / total;
      var dist = 0.0;
      while (dist < total) {
        final next = (dist + dash).clamp(0.0, total);
        canvas.drawLine(start + dir * dist, start + dir * next, paint);
        dist += dash + gap;
      }
    }

    drawDashedLine(Offset.zero, Offset(size.width, 0));
    drawDashedLine(
      Offset(size.width, 0),
      Offset(size.width, size.height),
    );
    drawDashedLine(
      Offset(size.width, size.height),
      Offset(0, size.height),
    );
    drawDashedLine(Offset(0, size.height), Offset.zero);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
