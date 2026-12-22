import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'booth_layout.dart';

/// Thrown when booth printing is requested before a printer has been
/// configured in the Admin Panel.
class NoPrinterSelectedException implements Exception {
  const NoPrinterSelectedException([
    this.message =
        'No printer selected. Open Admin Panel -> Printing to choose a printer.',
  ]);

  final String message;

  @override
  String toString() => message;
}

/// Supported print paper sizes for captured photos.
enum PrintPaperSize {
  a4('A4', PdfPageFormat.a4),
  letter('US Letter', PdfPageFormat.letter),
  photo4x6('4 x 6 in', PdfPageFormat(4 * PdfPageFormat.inch, 6 * PdfPageFormat.inch)),
  photo5x7('5 x 7 in', PdfPageFormat(5 * PdfPageFormat.inch, 7 * PdfPageFormat.inch));

  const PrintPaperSize(this.label, this.format);

  final String label;
  final PdfPageFormat format;
}

/// Builds printable PDF documents from captured JPEG/PNG bytes and sends them
/// directly to the printer configured in the Admin Panel.
class PhotoPrinter {
  const PhotoPrinter._();

  /// Generates a single-page PDF containing the captured photo (placed inside
  /// [layout] when provided, or adjusted with [photoZoom]/[photoOffset] for
  /// normal photo printing) centered with clean print margins.
  static Future<Uint8List> buildPhotoPdf(
    Uint8List imageBytes, {
    PdfPageFormat format = PdfPageFormat.a4,
    String title = 'Face Print Booth Photo',
    BoothLayoutConfig? layout,
    double photoZoom = 1.0,
    Offset photoOffset = Offset.zero,
  }) async {
    final Uint8List printableBytes;
    if (layout != null) {
      printableBytes = await LayoutCompositor.compose(
        photoBytes: imageBytes,
        layout: layout,
      );
    } else if ((photoZoom - 1.0).abs() > 0.001 || photoOffset != Offset.zero) {
      printableBytes = await LayoutCompositor.composeNormalPhoto(
        photoBytes: imageBytes,
        photoZoom: photoZoom,
        photoOffset: photoOffset,
      );
    } else {
      printableBytes = imageBytes;
    }

    final doc = pw.Document(title: title);
    final image = pw.MemoryImage(printableBytes);

    doc.addPage(
      pw.Page(
        pageFormat: format,
        margin: const pw.EdgeInsets.all(16),
        build: (context) {
          return pw.Center(
            child: pw.Image(
              image,
              fit: pw.BoxFit.contain,
            ),
          );
        },
      ),
    );

    return doc.save();
  }

  /// Generates a lightweight test-page PDF for verifying the selected printer
  /// from the Admin Panel.
  static Future<Uint8List> buildTestPagePdf({
    PdfPageFormat format = PdfPageFormat.a4,
    String printerName = 'Default Printer',
  }) async {
    final doc = pw.Document(title: 'Face Print Booth Test Page');
    doc.addPage(
      pw.Page(
        pageFormat: format,
        margin: const pw.EdgeInsets.all(24),
        build: (context) => pw.Center(
          child: pw.Column(
            mainAxisSize: pw.MainAxisSize.min,
            children: [
              pw.Text(
                'Face Print Booth',
                style: pw.TextStyle(
                  fontSize: 22,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 8),
              pw.Text('Printer test page: $printerName'),
            ],
          ),
        ),
      ),
    );
    return doc.save();
  }

  /// Opens the native printer picker dialog (from the Admin Panel) so the
  /// operator can choose the printer used for silent direct printing.
  static Future<Printer?> pickPrinter(
    BuildContext context, {
    Rect? bounds,
  }) async {
    final info = await Printing.info();
    if (!context.mounted) return null;

    try {
      final picked = await Printing.pickPrinter(
        context: context,
        bounds: bounds,
        title: 'Select Booth Printer',
      );
      if (picked != null) {
        return picked;
      }
    } on UnimplementedError {
      // Desktop platforms without native pickPrinter fall back to listPrinters.
    }

    if (!info.canListPrinters || !context.mounted) {
      return null;
    }

    final printers = await Printing.listPrinters();
    if (printers.isEmpty || !context.mounted) {
      return null;
    }

    return showDialog<Printer>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Select Booth Printer'),
        content: SizedBox(
          width: 360,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: printers.length,
            itemBuilder: (context, index) {
              final item = printers[index];
              return ListTile(
                leading: const Icon(Icons.print_outlined),
                title: Text(item.name),
                subtitle: item.model != null && item.model!.isNotEmpty
                    ? Text(item.model!)
                    : null,
                trailing: item.isDefault ? const Text('Default') : null,
                onTap: () => Navigator.of(dialogContext).pop(item),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  /// Opens the system print popup dialog from the Admin Panel to test printing
  /// or configure print options without interrupting photo capture flow.
  static Future<bool> printTestPage({
    Printer? printer,
    PrintPaperSize paperSize = PrintPaperSize.photo4x6,
    bool openSystemDialog = false,
  }) async {
    Future<Uint8List> renderTest(PdfPageFormat format) => buildTestPagePdf(
          format: format,
          printerName: printer?.name ?? 'System Print Dialog',
        );

    if (printer != null && !openSystemDialog) {
      return await Printing.directPrintPdf(
        printer: printer,
        name: 'Face Print Booth Test Page',
        format: paperSize.format,
        onLayout: renderTest,
      );
    }

    return Printing.layoutPdf(
      name: 'Face Print Booth Test Page',
      format: paperSize.format,
      onLayout: renderTest,
    );
  }

  /// Sends [imageBytes] directly to [printer] without opening an OS print
  /// popup dialog. Throws [NoPrinterSelectedException] when [printer] is
  /// `null` and [allowSystemDialog] is `false`.
  static Future<bool> printPhoto(
    Uint8List imageBytes, {
    Printer? printer,
    PrintPaperSize paperSize = PrintPaperSize.a4,
    String jobName = 'Photo Booth Print',
    BoothLayoutConfig? layout,
    double photoZoom = 1.0,
    Offset photoOffset = Offset.zero,
    bool allowSystemDialog = false,
  }) async {
    final preferredFormat = (layout != null && layout.aspectRatio > 1.05)
        ? paperSize.format.landscape
        : paperSize.format;

    Future<Uint8List> renderLayout(PdfPageFormat format) => buildPhotoPdf(
          imageBytes,
          format: format,
          title: jobName,
          layout: layout,
          photoZoom: photoZoom,
          photoOffset: photoOffset,
        );

    if (printer != null) {
      return await Printing.directPrintPdf(
        printer: printer,
        name: jobName,
        format: preferredFormat,
        onLayout: renderLayout,
      );
    }

    if (!allowSystemDialog) {
      throw const NoPrinterSelectedException();
    }

    return Printing.layoutPdf(
      name: jobName,
      format: preferredFormat,
      onLayout: renderLayout,
    );
  }
}
