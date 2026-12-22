import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';

/// Persists the Admin Panel's selected printer across app restarts.
class PrinterPrefsService {
  const PrinterPrefsService._();

  static const String _fileName = 'selected_printer.json';
  static Future<void>? _pendingSave;

  /// Saves [printer] to the app documents directory, or deletes it when `null`.
  static Future<void> savePrinter(Printer? printer) {
    final future = (_pendingSave ?? Future<void>.value()).then(
      (_) => _savePrinterSequential(printer),
    );
    _pendingSave = future;
    return future;
  }

  static Future<void> _savePrinterSequential(Printer? printer) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}${Platform.pathSeparator}$_fileName');

      if (printer == null) {
        if (await file.exists()) await file.delete();
        return;
      }

      await file.writeAsString(jsonEncode(printer.toMap()), flush: true);
    } on MissingPluginException {
      // Ignored in unit/widget test environments without path_provider binding.
    } catch (_) {
      // Persistence failures should not block booth operation.
    }
  }

  /// Restores the previously saved printer from disk, or `null` if none exists.
  static Future<Printer?> loadSavedPrinter() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}${Platform.pathSeparator}$_fileName');
      if (!await file.exists()) {
        return null;
      }

      final rawJson = await file.readAsString();
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      final url = decoded['url'];
      final name = decoded['name'];
      if (url is! String || url.isEmpty || name is! String || name.isEmpty) {
        return null;
      }
      return Printer.fromMap(decoded);
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }
}
