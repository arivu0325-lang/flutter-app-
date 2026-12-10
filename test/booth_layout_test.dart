import 'dart:typed_data';

import 'package:face_print_booth/screens/preview_screen.dart';
import 'package:face_print_booth/services/booth_layout.dart';
import 'package:face_print_booth/services/booth_settings.dart';
import 'package:face_print_booth/services/dev_logger.dart';
import 'package:face_print_booth/services/photo_printer.dart';
import 'package:face_print_booth/widgets/framed_photo_view.dart';
import 'package:face_print_booth/widgets/layout_editor_sheet.dart';
import 'package:face_print_booth/widgets/layout_zoom_controls.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List _createTransparentFramePng() {
  final image = img.Image(width: 100, height: 120, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(0, 60, 200, 255));
  // Cut out an interior transparent window: x in [20, 80), y in [15, 85).
  for (var y = 15; y < 85; y++) {
    for (var x = 20; x < 80; x++) {
      image.setPixelRgba(x, y, 0, 0, 0, 0);
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

Uint8List _createOpaqueCardPng() {
  final image = img.Image(width: 100, height: 120, numChannels: 3);
  img.fill(image, color: img.ColorRgb8(10, 140, 130));
  return Uint8List.fromList(img.encodePng(image));
}

Uint8List _createRedPhotoJpg() {
  final image = img.Image(width: 80, height: 80, numChannels: 3);
  img.fill(image, color: img.ColorRgb8(220, 30, 30));
  return Uint8List.fromList(img.encodeJpg(image, quality: 95));
}

void main() {
  group('LayoutCompositor', () {
    test('detects transparent interior cutout and sets behindLayout mode', () {
      final frameBytes = _createTransparentFramePng();
      final config = LayoutCompositor.analyzeLayout(
        frameBytes,
        name: 'Blue Frame',
      );

      expect(config.name, 'Blue Frame');
      expect(config.imageWidth, 100);
      expect(config.imageHeight, 120);
      expect(config.hasTransparentCutout, isTrue);
      expect(config.placementMode, LayoutPlacementMode.behindLayout);
      expect(config.detectedCutout, isNotNull);

      expect(config.photoSlot.left, closeTo(0.20, 0.03));
      expect(config.photoSlot.top, closeTo(0.125, 0.03));
      expect(config.photoSlot.width, closeTo(0.60, 0.04));
      expect(config.photoSlot.height, closeTo(0.583, 0.04));
    });

    test('uses onTopOfLayout mode for opaque layout images', () {
      final cardBytes = _createOpaqueCardPng();
      final config = LayoutCompositor.analyzeLayout(
        cardBytes,
        name: 'Teal Card',
      );

      expect(config.hasTransparentCutout, isFalse);
      expect(config.detectedCutout, isNull);
      expect(config.placementMode, LayoutPlacementMode.onTopOfLayout);
      expect(config.photoSlot, NormalizedRect.centeredCard);
    });

    test('composites photo behind transparent frame cutout', () {
      final frameBytes = _createTransparentFramePng();
      final photoBytes = _createRedPhotoJpg();
      final layout = LayoutCompositor.analyzeLayout(frameBytes);

      final resultBytes = LayoutCompositor.composeSync(
        photoBytes: photoBytes,
        layout: layout,
      );
      final composed = img.decodeImage(resultBytes);
      expect(composed, isNotNull);
      expect(composed!.width, 100);
      expect(composed.height, 120);

      // Center of cutout (50, 50) should be red from the photo.
      final center = composed.getPixel(50, 50);
      expect(center.r, greaterThan(180));
      expect(center.b, lessThan(80));

      // Top-left border (5, 5) should stay blue from the frame overlay.
      final border = composed.getPixel(5, 5);
      expect(border.b, greaterThan(160));
      expect(border.r, lessThan(60));
    });

    test('composites photo on top of opaque background layout', () {
      final cardBytes = _createOpaqueCardPng();
      final photoBytes = _createRedPhotoJpg();
      final layout = LayoutCompositor.analyzeLayout(cardBytes);

      final resultBytes = LayoutCompositor.composeSync(
        photoBytes: photoBytes,
        layout: layout,
      );
      final composed = img.decodeImage(resultBytes);
      expect(composed, isNotNull);

      // Center (50, 50) lies inside centeredCard slot -> red photo.
      final center = composed!.getPixel(50, 50);
      expect(center.r, greaterThan(180));
      expect(center.g, lessThan(80));

      // Bottom-left margin (5, 115) stays teal from background layout.
      final margin = composed.getPixel(5, 115);
      expect(margin.g, greaterThan(100));
      expect(margin.r, lessThan(50));
    });

    test('applies photoZoom out without cropping the slot bounds', () {
      final cardBytes = _createOpaqueCardPng();
      final photoBytes = _createRedPhotoJpg();
      final layout = LayoutCompositor.analyzeLayout(cardBytes)
          .copyWith(photoZoom: 0.5);

      final resultBytes = LayoutCompositor.composeSync(
        photoBytes: photoBytes,
        layout: layout,
      );
      final composed = img.decodeImage(resultBytes);
      expect(composed, isNotNull);

      // Center stays red photo.
      final center = composed!.getPixel(50, 50);
      expect(center.r, greaterThan(180));

      // Edge inside slot (12, 14) is now uncovered by the 0.5x zoomed-out photo
      // and reveals the teal background card.
      final slotEdge = composed.getPixel(12, 14);
      expect(slotEdge.g, greaterThan(100));
      expect(slotEdge.r, lessThan(50));
    });

    test('shifts photo position inside layout slot using photoOffset', () {
      final cardBytes = _createOpaqueCardPng();
      final photoBytes = _createRedPhotoJpg();
      // Zoomed out to 0.5x (41x41 inside 80x82 slot) and moved right (+0.25).
      final layout = LayoutCompositor.analyzeLayout(cardBytes).copyWith(
        photoZoom: 0.5,
        photoOffsetX: 0.25,
      );

      final resultBytes = LayoutCompositor.composeSync(
        photoBytes: photoBytes,
        layout: layout,
      );
      final composed = img.decodeImage(resultBytes);
      expect(composed, isNotNull);

      // Shifted right: x=70 is now covered by the red photo, while x=25 is teal.
      final shiftedRight = composed!.getPixel(70, 50);
      expect(shiftedRight.r, greaterThan(180));
      expect(shiftedRight.g, lessThan(80));

      final leftUncovered = composed.getPixel(25, 50);
      expect(leftUncovered.g, greaterThan(100));
      expect(leftUncovered.r, lessThan(50));
    });

    test('composites normal photo with zoom and offset onto white canvas', () {
      final photoBytes = _createRedPhotoJpg(); // 80x80
      final resultBytes = LayoutCompositor.composeNormalPhotoSync(
        photoBytes: photoBytes,
        photoZoom: 0.5,
        photoOffset: const Offset(0.25, 0.0),
      );
      final composed = img.decodeImage(resultBytes);
      expect(composed, isNotNull);
      expect(composed!.width, 80);
      expect(composed.height, 80);

      // Right side (60, 40) has shifted red photo; left edge (5, 40) is white canvas.
      final shiftedRed = composed.getPixel(60, 40);
      expect(shiftedRed.r, greaterThan(180));
      expect(shiftedRed.g, lessThan(80));

      final whiteCanvas = composed.getPixel(5, 40);
      expect(whiteCanvas.r, greaterThan(230));
      expect(whiteCanvas.g, greaterThan(230));
      expect(whiteCanvas.b, greaterThan(230));
    });
  });

  group('PhotoPrinter with layout and normal transform', () {
    test('buildPhotoPdf embeds composited photo when layout is provided', () async {
      final layout = LayoutCompositor.analyzeLayout(_createTransparentFramePng());
      final pdfBytes = await PhotoPrinter.buildPhotoPdf(
        _createRedPhotoJpg(),
        format: PrintPaperSize.photo4x6.format,
        layout: layout,
      );

      expect(pdfBytes, isNotEmpty);
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
    });

    test('buildPhotoPdf embeds transformed normal photo when zoomed/moved', () async {
      final pdfBytes = await PhotoPrinter.buildPhotoPdf(
        _createRedPhotoJpg(),
        format: PrintPaperSize.photo4x6.format,
        photoZoom: 1.5,
        photoOffset: const Offset(0.1, -0.1),
      );

      expect(pdfBytes, isNotEmpty);
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
    });
  });

  group('PreviewScreen & LayoutEditorSheet integration', () {
    testWidgets(
        'shows taken photo in layout sheet, supports finger zoom in/out, drag, and place adjustment',
        (WidgetTester tester) async {
      final settings = BoothSettings();
      final logger = DevLogger();
      final photoBytes = _createRedPhotoJpg();
      final pickedLayout = LayoutCompositor.analyzeLayout(
        _createTransparentFramePng(),
        name: 'Party Frame.png',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: PreviewScreen(
            imageBytes: photoBytes,
            settings: settings,
            logger: logger,
            pickLayoutFromGallery: () async => pickedLayout,
          ),
        ),
      );

      expect(find.text('Layout: None (Plain photo)'), findsOneWidget);
      expect(find.byType(FramedPhotoView), findsNothing);

      // Open Layout sheet and pick from gallery.
      await tester.tap(find.text('Choose from Gallery'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Choose from Gallery').last);
      await tester.pumpAndSettle();

      expect(settings.hasActiveLayout, isTrue);
      // Layout sheet displays the taken photo (not the placeholder) and mode switch.
      expect(find.text('Photo Area'), findsNothing);
      expect(find.text('Zoom & Move Photo'), findsOneWidget);
      expect(find.text('Adjust Place'), findsOneWidget);

      final sheetPreview = find.descendant(
        of: find.byType(LayoutEditorSheet),
        matching: find.byType(FramedPhotoView),
      );
      expect(sheetPreview, findsOneWidget);

      // 1-finger drag moves the taken photo inside the Layout sheet.
      await tester.drag(sheetPreview, const Offset(24, -18));
      await tester.pumpAndSettle();
      expect(settings.activeLayout!.photoOffsetX, greaterThan(0.0));
      expect(settings.activeLayout!.photoOffsetY, lessThan(0.0));

      // 2-finger pinch-in zooms OUT the taken photo inside the Layout sheet.
      final sheetCenter = tester.getCenter(sheetPreview);
      final zOut1 = await tester.startGesture(sheetCenter - const Offset(50, 0));
      final zOut2 = await tester.startGesture(sheetCenter + const Offset(50, 0));
      await tester.pump();
      await zOut1.moveBy(const Offset(18, 0));
      await zOut2.moveBy(const Offset(-18, 0));
      await tester.pump();
      await zOut1.moveBy(const Offset(12, 0));
      await zOut2.moveBy(const Offset(-12, 0));
      await tester.pump();
      await zOut1.up();
      await zOut2.up();
      await tester.pumpAndSettle();
      expect(settings.activeLayout!.photoZoom, lessThan(1.0));

      // 2-finger pinch-out zooms IN the taken photo inside the Layout sheet.
      final zoomBeforeIn = settings.activeLayout!.photoZoom;
      final zIn1 = await tester.startGesture(sheetCenter - const Offset(15, 0));
      final zIn2 = await tester.startGesture(sheetCenter + const Offset(15, 0));
      await tester.pump();
      await zIn1.moveBy(const Offset(-20, 0));
      await zIn2.moveBy(const Offset(20, 0));
      await tester.pump();
      await zIn1.moveBy(const Offset(-20, 0));
      await zIn2.moveBy(const Offset(20, 0));
      await tester.pump();
      await zIn1.up();
      await zIn2.up();
      await tester.pumpAndSettle();
      expect(settings.activeLayout!.photoZoom, greaterThan(zoomBeforeIn));

      // Switch to Adjust Place mode and drag the photo slot box.
      await tester.tap(find.text('Adjust Place'));
      await tester.pumpAndSettle();
      expect(find.text('Drag to move'), findsOneWidget);
      expect(find.text('Centered'), findsOneWidget);
      expect(find.text('Full Frame'), findsOneWidget);

      final slotBefore = settings.activeLayout!.photoSlot;
      await tester.drag(find.text('Drag to move'), const Offset(20, 15));
      await tester.pumpAndSettle();
      expect(settings.activeLayout!.photoSlot.left, greaterThan(slotBefore.left));
      expect(settings.activeLayout!.photoSlot.top, greaterThan(slotBefore.top));

      // Reset photo transform back to 100% before Done for preview checks.
      await tester.tap(find.text('Zoom & Move Photo'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.descendant(
            of: find.byType(LayoutEditorSheet),
            matching: find.byType(LayoutZoomControls),
          ),
          matching: find.byType(TextButton),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(find.text('Layout: Party Frame.png'), findsOneWidget);
      expect(find.byType(FramedPhotoView), findsOneWidget);

      // Zoom In & Zoom Out controls work directly on PreviewScreen.
      expect(find.text('100%'), findsOneWidget);
      await tester.tap(find.byTooltip('Zoom In'));
      await tester.pumpAndSettle();
      expect(settings.activeLayout!.photoZoom, closeTo(1.1, 0.001));
      expect(find.text('110%'), findsOneWidget);

      await tester.tap(find.byTooltip('Zoom Out'));
      await tester.pumpAndSettle();
      expect(settings.activeLayout!.photoZoom, closeTo(1.0, 0.001));
      expect(find.text('100%'), findsOneWidget);

      // 1-finger drag moves the taken photo inside the layout.
      final layoutView = find.byType(FramedPhotoView);
      await tester.drag(layoutView, const Offset(30, -20));
      await tester.pumpAndSettle();
      expect(settings.activeLayout!.photoOffsetX, greaterThan(0.0));
      expect(settings.activeLayout!.photoOffsetY, lessThan(0.0));
      expect(find.text('Center'), findsOneWidget);

      // 2-finger pinch zooms the taken photo inside the layout.
      final center = tester.getCenter(layoutView);
      final p1 = await tester.startGesture(center - const Offset(10, 0));
      final p2 = await tester.startGesture(center + const Offset(10, 0));
      await tester.pump();
      await p1.moveBy(const Offset(-12, 0));
      await p2.moveBy(const Offset(12, 0));
      await tester.pump();
      await p1.moveBy(const Offset(-15, 0));
      await p2.moveBy(const Offset(15, 0));
      await tester.pump();
      await p1.up();
      await p2.up();
      await tester.pumpAndSettle();
      expect(settings.activeLayout!.photoZoom, greaterThan(1.1));

      // Clear layout returns to plain photo.
      await tester.tap(find.byTooltip('Remove Layout'));
      await tester.pumpAndSettle();

      expect(settings.hasActiveLayout, isFalse);
      expect(find.text('Layout: None (Plain photo)'), findsOneWidget);
    });

    testWidgets(
        'LayoutEditorSheet falls back to placeholder when opened before capture',
        (WidgetTester tester) async {
      final settings = BoothSettings()
        ..setActiveLayout(
          LayoutCompositor.analyzeLayout(
            _createTransparentFramePng(),
            name: 'Pre-capture Frame.png',
          ),
          persist: false,
        );
      final logger = DevLogger();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LayoutEditorSheet(
              settings: settings,
              logger: logger,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Photo Area'), findsOneWidget);
    });

    testWidgets(
        'supports 1-finger move and 2-finger pinch zoom in normal photo mode',
        (WidgetTester tester) async {
      final settings = BoothSettings();
      final logger = DevLogger();
      final photoBytes = _createRedPhotoJpg();

      await tester.pumpWidget(
        MaterialApp(
          home: PreviewScreen(
            imageBytes: photoBytes,
            settings: settings,
            logger: logger,
          ),
        ),
      );

      final photoBox = find.byType(PinchPanPhotoBox);
      expect(photoBox, findsOneWidget);
      expect(find.text('100%'), findsOneWidget);

      // 1-finger drag moves normal photo and reveals Center reset button.
      await tester.drag(photoBox, const Offset(20, 10));
      await tester.pumpAndSettle();
      expect(find.text('Center'), findsOneWidget);

      // 2-finger pinch zooms normal photo.
      final center = tester.getCenter(photoBox);
      final g1 = await tester.startGesture(center - const Offset(10, 0));
      final g2 = await tester.startGesture(center + const Offset(10, 0));
      await tester.pump();
      await g1.moveBy(const Offset(-12, 0));
      await g2.moveBy(const Offset(12, 0));
      await tester.pump();
      await g1.moveBy(const Offset(-15, 0));
      await g2.moveBy(const Offset(15, 0));
      await tester.pump();
      await g1.up();
      await g2.up();
      await tester.pumpAndSettle();
      expect(find.text('100%'), findsNothing);
      expect(find.text('Center'), findsNothing);

      // Reset returns to 100%.
      final resetFinder = find.descendant(
        of: find.byType(LayoutZoomControls),
        matching: find.byType(TextButton),
      );
      await tester.tap(resetFinder);
      await tester.pumpAndSettle();
      expect(find.text('100%'), findsOneWidget);
    });
  });
}
