import 'dart:typed_data';

import 'package:face_print_booth/services/photo_printer.dart';
import 'package:flutter_test/flutter_test.dart';

// Minimal valid 1x1 transparent PNG.
final Uint8List _samplePngBytes = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

void main() {
  test('buildPhotoPdf produces valid PDF bytes', () async {
    final pdfBytes = await PhotoPrinter.buildPhotoPdf(
      _samplePngBytes,
      format: PrintPaperSize.photo4x6.format,
    );

    expect(pdfBytes, isNotEmpty);
    // PDF files start with %PDF-
    final header = String.fromCharCodes(pdfBytes.take(5));
    expect(header, '%PDF-');
  });

  test('buildTestPagePdf produces valid PDF bytes', () async {
    final pdfBytes = await PhotoPrinter.buildTestPagePdf(
      format: PrintPaperSize.photo4x6.format,
      printerName: 'Booth Printer',
    );

    expect(pdfBytes, isNotEmpty);
    final header = String.fromCharCodes(pdfBytes.take(5));
    expect(header, '%PDF-');
  });

  test('printPhoto throws NoPrinterSelectedException when printer is null',
      () async {
    await expectLater(
      PhotoPrinter.printPhoto(
        _samplePngBytes,
        paperSize: PrintPaperSize.photo4x6,
      ),
      throwsA(isA<NoPrinterSelectedException>()),
    );
  });
}
