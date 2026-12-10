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
/// selected) and lets the user adjust place/zoom, select paper size, print, or retake.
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
        paperSize: _selectedPaperSize,
        layout: activeLayout,
      );
      if (printed) {
        _logger.recordPrintCompleted();
        _logger.info(
          'Printer',
          'Photo sent to printer (${_selectedPaperSize.label})',
        );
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

  Widget _buildPaperSizeSelector({bool expanded = false}) {
    if (expanded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.description_outlined, size: 18),
              SizedBox(width: 8),
              Text('Paper size'),
            ],
          ),
          const SizedBox(height: 6),
          DropdownButton<PrintPaperSize>(
            isExpanded: true,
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
      );
    }

    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: [
        const Icon(Icons.description_outlined, size: 18),
        const Text('Paper size:'),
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
    );
  }

  Widget _buildLayoutControls(BoothLayoutConfig? activeLayout,
      {bool vertical = false}) {
    if (_settings.kioskMode) {
      return const SizedBox.shrink();
    }

    if (vertical) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.dashboard_customize_outlined, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  activeLayout != null
                      ? 'Layout: ${activeLayout.name}'
                      : 'Layout: None (Plain photo)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (activeLayout != null)
                IconButton(
                  tooltip: 'Remove Layout',
                  onPressed:
                      _isPrinting ? null : () => _settings.clearActiveLayout(),
                  icon: const Icon(Icons.close, size: 18),
                ),
            ],
          ),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            onPressed: _isPrinting ? null : _openLayoutSheet,
            icon: const Icon(Icons.photo_library_outlined, size: 18),
            label: Text(
              activeLayout != null
                  ? 'Adjust Place / Layout'
                  : 'Choose from Gallery',
            ),
          ),
          if (activeLayout != null) ...[
            const SizedBox(height: 8),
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
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (activeLayout != null) ...[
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
          const SizedBox(height: 4),
        ],
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Icon(Icons.dashboard_customize_outlined, size: 18),
            Text(
              activeLayout != null
                  ? 'Layout: ${activeLayout.name}'
                  : 'Layout: None (Plain photo)',
            ),
            OutlinedButton.icon(
              onPressed: _isPrinting ? null : _openLayoutSheet,
              icon: const Icon(Icons.photo_library_outlined, size: 18),
              label: Text(
                activeLayout != null
                    ? 'Adjust Place / Layout'
                    : 'Choose from Gallery',
              ),
            ),
            if (activeLayout != null)
              IconButton(
                tooltip: 'Remove Layout',
                onPressed:
                    _isPrinting ? null : () => _settings.clearActiveLayout(),
                icon: const Icon(Icons.close, size: 18),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildPrintButton() {
    return FilledButton.icon(
      onPressed: _isPrinting ? null : _handlePrint,
      icon: _isPrinting
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.print),
      label: Text(_isPrinting ? 'Opening Printer...' : 'Print Photo'),
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 16),
      ),
    );
  }

  Widget _buildRetakeButton() {
    return OutlinedButton.icon(
      onPressed: _isPrinting ? null : () => Navigator.of(context).pop(),
      icon: const Icon(Icons.refresh),
      label: const Text('Retake'),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 16),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final screenSize = MediaQuery.of(context).size;
    final isHorizontal = screenSize.width >= screenSize.height;

    return ListenableBuilder(
      listenable: _settings,
      builder: (context, _) {
        final activeLayout = _settings.activeLayout;

        final photoPreview = Padding(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: theme.colorScheme.outlineVariant,
                  ),
                ),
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
        );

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
            child: isHorizontal
                ? Row(
                    children: [
                      Expanded(child: photoPreview),
                      Container(
                        width: 280,
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest
                              .withValues(alpha: 0.45),
                          border: Border(
                            left: BorderSide(
                              color: theme.colorScheme.outlineVariant,
                            ),
                          ),
                        ),
                        child: Center(
                          child: SingleChildScrollView(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (!_settings.kioskMode) ...[
                                  _buildLayoutControls(
                                    activeLayout,
                                    vertical: true,
                                  ),
                                  const SizedBox(height: 16),
                                  const Divider(height: 1),
                                  const SizedBox(height: 16),
                                ],
                                _buildPaperSizeSelector(expanded: true),
                                const SizedBox(height: 20),
                                _buildPrintButton(),
                                const SizedBox(height: 12),
                                _buildRetakeButton(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : Column(
                    children: [
                      Expanded(child: photoPreview),
                      Container(
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest
                              .withValues(alpha: 0.45),
                          border: Border(
                            top: BorderSide(
                              color: theme.colorScheme.outlineVariant,
                            ),
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!_settings.kioskMode) ...[
                              _buildLayoutControls(activeLayout),
                              const SizedBox(height: 8),
                            ],
                            _buildPaperSizeSelector(),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(child: _buildRetakeButton()),
                                const SizedBox(width: 16),
                                Expanded(flex: 2, child: _buildPrintButton()),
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
