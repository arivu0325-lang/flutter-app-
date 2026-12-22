import 'package:face_print_booth/screens/admin_screen.dart';
import 'package:face_print_booth/services/booth_settings.dart';
import 'package:face_print_booth/services/dev_logger.dart';
import 'package:face_print_booth/services/photo_printer.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printing/printing.dart';

void main() {
  group('DevLogger', () {
    test('retains bounded entries and filters by level and query', () {
      final logger = DevLogger(maxEntries: 3);

      logger.info('Camera', 'Camera started');
      logger.debug('FaceDetect', 'Found 1 face');
      logger.warn('Printer', 'Print cancelled');
      logger.error('Capture', 'Capture failed', details: 'Timeout');

      // maxEntries=3 drops oldest entry ('Camera started')
      expect(logger.entries.length, 3);
      expect(logger.errorCount, 1);

      final errors = logger.filteredEntries(level: LogLevel.error);
      expect(errors.length, 1);
      expect(errors.first.message, 'Capture failed');

      final search = logger.filteredEntries(query: 'timeout');
      expect(search.length, 1);
      expect(search.first.tag, 'Capture');

      final dump = logger.exportAsText();
      expect(dump, contains('Face Print Booth Developer Logs'));
      expect(dump, contains('Capture failed'));
    });

    test('clearLogs clears entries and errors while resetAll clears counters', () {
      final logger = DevLogger();
      logger.recordFrameProcessed(inferenceMs: 24);
      logger.recordCaptureCompleted();
      logger.recordPrintCompleted();
      logger.error('App', 'Boom');

      logger.clearLogs();
      expect(logger.entries, isEmpty);
      expect(logger.errorCount, 0);
      expect(logger.capturesCompleted, 1);
      expect(logger.printsCompleted, 1);

      logger.resetAll();
      expect(logger.framesProcessed, 0);
      expect(logger.capturesCompleted, 0);
      expect(logger.printsCompleted, 0);
    });
  });

  group('BoothSettings', () {
    test('clamps numeric values, validates PIN, and resets defaults', () {
      final settings = BoothSettings();

      settings.setCountdownSeconds(99);
      expect(settings.countdownSeconds, 15);

      settings.setMissGracePeriodMs(50);
      expect(settings.missGracePeriodMs, 200);

      settings.setDefaultPaperSize(PrintPaperSize.a4);
      expect(settings.defaultPaperSize, PrintPaperSize.a4);

      const printer = Printer(url: 'ipp://printer.local', name: 'Canon SELPHY');
      settings.setSelectedPrinter(printer, persist: false);
      expect(settings.selectedPrinter?.name, 'Canon SELPHY');
      expect(settings.hasSelectedPrinter, isTrue);

      settings.clearSelectedPrinter(persist: false);
      expect(settings.selectedPrinter, isNull);
      expect(settings.hasSelectedPrinter, isFalse);

      settings.setSelectedPrinter(printer, persist: false);

      expect(settings.setAdminPin('12'), isFalse);
      expect(settings.verifyPin('1234'), isTrue);
      expect(settings.setAdminPin('9876'), isTrue);
      expect(settings.verifyPin('9876'), isTrue);

      settings.resetToDefaults();
      expect(settings.countdownSeconds, 5);
      expect(settings.defaultPaperSize, PrintPaperSize.photo4x6);
      expect(settings.selectedPrinter, isNull);
      expect(settings.verifyPin('9876'), isTrue);
    });
  });

  group('AdminScreen & PIN Dialog', () {
    testWidgets('AdminScreen displays Admin Panel and Developer Logs tabs',
        (WidgetTester tester) async {
      final settings = BoothSettings();
      final logger = DevLogger()..info('Test', 'Sample log line');

      await tester.pumpWidget(
        MaterialApp(
          home: AdminScreen(
            settings: settings,
            logger: logger,
            cameraSummary: 'Front Camera',
          ),
        ),
      );

      expect(find.text('Admin Panel'), findsOneWidget);
      expect(find.text('Developer Logs'), findsOneWidget);
      expect(find.text('Countdown Duration: 5s'), findsOneWidget);

      await tester.tap(find.text('Developer Logs'));
      await tester.pumpAndSettle();

      expect(find.text('Sample log line'), findsOneWidget);
      expect(find.text('[Test]'), findsOneWidget);
    });

    testWidgets('AdminScreen displays printer controls and clears printer',
        (WidgetTester tester) async {
      final settings = BoothSettings()
        ..setSelectedPrinter(
          const Printer(url: 'ipp://booth.local', name: 'Canon SELPHY'),
          persist: false,
        );
      final logger = DevLogger();

      await tester.pumpWidget(
        MaterialApp(
          home: AdminScreen(
            settings: settings,
            logger: logger,
          ),
        ),
      );

      final listScrollable = find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.text('Clear Printer'),
        300,
        scrollable: listScrollable,
      );
      await tester.ensureVisible(find.text('Clear Printer'));
      await tester.pumpAndSettle();

      expect(find.text('Default Printer: Canon SELPHY'), findsOneWidget);
      expect(find.text('Change Printer'), findsOneWidget);
      expect(find.text('Print Setup Dialog'), findsOneWidget);
      expect(find.text('Test Print'), findsOneWidget);
      expect(find.text('Clear Printer'), findsOneWidget);

      await tester.tap(find.text('Clear Printer'));
      await tester.pumpAndSettle();

      expect(settings.selectedPrinter, isNull);
      expect(find.text('Default Printer: None selected'), findsOneWidget);
      expect(find.text('Select Printer'), findsOneWidget);
    });

    testWidgets('showAdminPinDialog validates PIN before unlocking',
        (WidgetTester tester) async {
      final settings = BoothSettings();
      final logger = DevLogger();
      bool? result;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  result = await showAdminPinDialog(
                    context,
                    settings: settings,
                    logger: logger,
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '0000');
      await tester.tap(find.text('Unlock'));
      await tester.pumpAndSettle();
      expect(find.text('Incorrect PIN. Please try again.'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '1234');
      await tester.tap(find.text('Unlock'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });
  });
}
