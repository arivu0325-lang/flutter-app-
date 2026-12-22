import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:printing/printing.dart';

import 'booth_layout.dart';
import 'layout_picker_service.dart';
import 'photo_printer.dart';
import 'printer_prefs_service.dart';

/// Runtime-configurable booth and developer settings managed via the Admin Panel.
class BoothSettings extends ChangeNotifier {
  BoothSettings();

  /// Shared singleton used across screens.
  static final BoothSettings instance = BoothSettings();

  /// iOS (`camera_avfoundation`) and Windows (`camera_desktop`) already mirror
  /// front-camera stream frames; Android/macOS/Web need overlay mirroring.
  static bool get defaultMirrorFrontOverlay =>
      kIsWeb || (!Platform.isWindows && !Platform.isIOS);

  String _eventTitle = 'Face Print Booth';
  int _countdownSeconds = 5;
  int _missGracePeriodMs = 600;
  int _inferenceIntervalMs = 150;
  bool _showFaceOverlay = true;
  bool _mirrorFrontOverlay = defaultMirrorFrontOverlay;
  bool _kioskMode = false;
  PrintPaperSize _defaultPaperSize = PrintPaperSize.photo4x6;
  bool _requireAdminPin = true;
  String _adminPin = '1234';
  bool _verboseDetectionLogs = false;
  BoothLayoutConfig? _activeLayout;
  bool _layoutLoaded = false;
  Printer? _selectedPrinter;
  bool _printerLoaded = false;

  String get eventTitle => _eventTitle;
  int get countdownSeconds => _countdownSeconds;
  int get missGracePeriodMs => _missGracePeriodMs;
  Duration get missGracePeriod => Duration(milliseconds: _missGracePeriodMs);
  int get inferenceIntervalMs => _inferenceIntervalMs;
  bool get showFaceOverlay => _showFaceOverlay;
  bool get mirrorFrontOverlay => _mirrorFrontOverlay;
  bool get kioskMode => _kioskMode;
  PrintPaperSize get defaultPaperSize => _defaultPaperSize;
  bool get requireAdminPin => _requireAdminPin;
  String get adminPin => _adminPin;
  bool get verboseDetectionLogs => _verboseDetectionLogs;
  BoothLayoutConfig? get activeLayout => _activeLayout;
  bool get hasActiveLayout => _activeLayout != null;
  Printer? get selectedPrinter => _selectedPrinter;
  bool get hasSelectedPrinter => _selectedPrinter != null;

  void setEventTitle(String value) {
    final trimmed = value.trim();
    final next = trimmed.isEmpty ? 'Face Print Booth' : trimmed;
    if (_eventTitle == next) return;
    _eventTitle = next;
    notifyListeners();
  }

  void setCountdownSeconds(int value) {
    final clamped = value.clamp(1, 15);
    if (_countdownSeconds == clamped) return;
    _countdownSeconds = clamped;
    notifyListeners();
  }

  void setMissGracePeriodMs(int value) {
    final clamped = value.clamp(200, 2000);
    if (_missGracePeriodMs == clamped) return;
    _missGracePeriodMs = clamped;
    notifyListeners();
  }

  void setInferenceIntervalMs(int value) {
    final clamped = value.clamp(50, 1000);
    if (_inferenceIntervalMs == clamped) return;
    _inferenceIntervalMs = clamped;
    notifyListeners();
  }

  void setShowFaceOverlay(bool value) {
    if (_showFaceOverlay == value) return;
    _showFaceOverlay = value;
    notifyListeners();
  }

  void setMirrorFrontOverlay(bool value) {
    if (_mirrorFrontOverlay == value) return;
    _mirrorFrontOverlay = value;
    notifyListeners();
  }

  void setKioskMode(bool value) {
    if (_kioskMode == value) return;
    _kioskMode = value;
    notifyListeners();
  }

  void setDefaultPaperSize(PrintPaperSize value) {
    if (_defaultPaperSize == value) return;
    _defaultPaperSize = value;
    notifyListeners();
  }

  void setRequireAdminPin(bool value) {
    if (_requireAdminPin == value) return;
    _requireAdminPin = value;
    notifyListeners();
  }

  /// Updates the admin PIN if [pin] is non-empty (4-12 digits/chars).
  bool setAdminPin(String pin) {
    final trimmed = pin.trim();
    if (trimmed.length < 4 || trimmed.length > 12) {
      return false;
    }
    _adminPin = trimmed;
    notifyListeners();
    return true;
  }

  bool verifyPin(String input) => input.trim() == _adminPin;

  void setVerboseDetectionLogs(bool value) {
    if (_verboseDetectionLogs == value) return;
    _verboseDetectionLogs = value;
    notifyListeners();
  }

  /// Sets or clears the active photo layout (persisting to disk by default).
  void setActiveLayout(BoothLayoutConfig? layout, {bool persist = true}) {
    _activeLayout = layout;
    _layoutLoaded = true;
    notifyListeners();
    if (persist) {
      unawaited(LayoutPickerService.saveLayout(layout));
    }
  }

  void clearActiveLayout({bool persist = true}) =>
      setActiveLayout(null, persist: persist);

  /// Persists the current [_activeLayout] to disk (e.g., after a gesture ends).
  void persistActiveLayout() {
    unawaited(LayoutPickerService.saveLayout(_activeLayout));
  }

  /// Loads any previously saved gallery layout once at app startup.
  Future<void> loadPersistedLayout() async {
    if (_layoutLoaded) return;
    _layoutLoaded = true;
    final saved = await LayoutPickerService.loadSavedLayout();
    if (saved != null && _activeLayout == null) {
      _activeLayout = saved;
      notifyListeners();
    }
  }

  /// Sets or clears the default direct-print printer (persisted by default).
  void setSelectedPrinter(Printer? printer, {bool persist = true}) {
    _selectedPrinter = printer;
    _printerLoaded = true;
    notifyListeners();
    if (persist) {
      unawaited(PrinterPrefsService.savePrinter(printer));
    }
  }

  void clearSelectedPrinter({bool persist = true}) =>
      setSelectedPrinter(null, persist: persist);

  /// Loads any previously saved printer once at app startup.
  Future<void> loadPersistedPrinter() async {
    if (_printerLoaded) return;
    _printerLoaded = true;
    final saved = await PrinterPrefsService.loadSavedPrinter();
    if (saved != null && _selectedPrinter == null) {
      _selectedPrinter = saved;
      notifyListeners();
    }
  }

  /// Restores all booth settings to factory defaults (keeps current PIN unless [resetPin] is true).
  void resetToDefaults({bool resetPin = false}) {
    _eventTitle = 'Face Print Booth';
    _countdownSeconds = 5;
    _missGracePeriodMs = 600;
    _inferenceIntervalMs = 150;
    _showFaceOverlay = true;
    _mirrorFrontOverlay = defaultMirrorFrontOverlay;
    _kioskMode = false;
    _defaultPaperSize = PrintPaperSize.photo4x6;
    _requireAdminPin = true;
    _verboseDetectionLogs = false;
    _activeLayout = null;
    unawaited(LayoutPickerService.saveLayout(null));
    _selectedPrinter = null;
    unawaited(PrinterPrefsService.savePrinter(null));
    if (resetPin) {
      _adminPin = '1234';
    }
    notifyListeners();
  }
}
