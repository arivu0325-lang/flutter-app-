import 'dart:typed_data';

import 'package:face_print_booth/screens/preview_screen.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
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
  testWidgets('PreviewScreen displays Print Photo and Retake controls',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PreviewScreen(imageBytes: _samplePngBytes),
      ),
    );

    expect(find.text('Photo Preview'), findsOneWidget);
    expect(find.text('Print Photo'), findsOneWidget);
    expect(find.text('Retake'), findsOneWidget);
    expect(find.text('4 x 6 in'), findsOneWidget);

    // Default test surface (800x600) is horizontal, placing preview and controls side by side.
    final previewRect = tester.getRect(find.byType(Image));
    final printRect = tester.getRect(find.text('Print Photo'));
    expect(printRect.left, greaterThan(previewRect.right));
  });
}
