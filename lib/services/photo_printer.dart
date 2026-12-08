import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'booth_layout.dart';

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
/// to the system print dialog across Windows, macOS, iOS/iPadOS, and Android.
class PhotoPrinter {
  const PhotoPrinter._();

  /// Generates a single-page PDF containing the captured photo (placed inside
  /// [layout] when provided) centered with clean print margins.
  static Future<Uint8List> buildPhotoPdf(
    Uint8List imageBytes, {
    PdfPageFormat format = PdfPageFormat.a4,
    String title = 'Face Print Booth Photo',
    BoothLayoutConfig? layout,
  }) async {
    final printableBytes = layout == null
        ? imageBytes
        : await LayoutCompositor.compose(
            photoBytes: imageBytes,
            layout: layout,
          );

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

  /// Opens the native OS print dialog / AirPrint / Android Print Service
  /// to print [imageBytes] (composited into [layout] when provided).
  /// Returns `true` if the user confirmed printing.
  static Future<bool> printPhoto(
    Uint8List imageBytes, {
    PrintPaperSize paperSize = PrintPaperSize.a4,
    String jobName = 'Photo Booth Print',
    BoothLayoutConfig? layout,
  }) async {
    final preferredFormat = (layout != null && layout.aspectRatio > 1.05)
        ? paperSize.format.landscape
        : paperSize.format;

    return Printing.layoutPdf(
      name: jobName,
      format: preferredFormat,
      onLayout: (PdfPageFormat format) => buildPhotoPdf(
        imageBytes,
        format: format,
        title: jobName,
        layout: layout,
      ),
    );
  }
}
