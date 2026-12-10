import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'booth_layout.dart';

/// Picks layout template images from the device photo gallery (e.g. iPad Photos)
/// and persists the active layout configuration locally across app restarts.
class LayoutPickerService {
  const LayoutPickerService._();

  static const String _imageFileName = 'active_booth_layout.bin';
  static const String _metaFileName = 'active_booth_layout.json';
  static Uint8List? _lastSavedImageBytes;
  static Future<void>? _pendingSave;

  /// Opens the platform gallery picker (PHPicker on iPadOS/iOS, Photo Picker on
  /// Android, file dialog on desktop) and analyzes the chosen layout image.
  ///
  /// Falls back to platform `dart:ui` PNG transcoding when the gallery returns a
  /// native format such as iPadOS HEIC/HEIF that `package:image` cannot decode.
  /// Returns `null` if the user cancels selection.
  static Future<BoothLayoutConfig?> pickFromGallery({
    ImagePicker? picker,
  }) async {
    final effectivePicker = picker ?? ImagePicker();
    final XFile? file = await effectivePicker.pickImage(
      source: ImageSource.gallery,
      requestFullMetadata: false,
    );
    if (file == null) {
      return null;
    }

    final bytes = await file.readAsBytes();
    final rawName = file.name.trim();
    final displayName = rawName.isEmpty ? 'Gallery Layout' : rawName;

    try {
      return await LayoutCompositor.analyzeLayoutAsync(
        bytes,
        name: displayName,
      );
    } on FormatException {
      final pngBytes = await _transcodeToPngViaUi(bytes);
      return LayoutCompositor.analyzeLayoutAsync(
        pngBytes,
        name: displayName,
      );
    }
  }

  static Future<Uint8List> _transcodeToPngViaUi(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      final frame = await codec.getNextFrame();
      try {
        final data = await frame.image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        if (data == null) {
          throw const FormatException('Could not encode layout image as PNG.');
        }
        return data.buffer.asUint8List();
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  /// Saves [layout] to the app documents directory, or deletes saved files when `null`.
  static Future<void> saveLayout(BoothLayoutConfig? layout) {
    final future = (_pendingSave ?? Future<void>.value()).then(
      (_) => _saveLayoutSequential(layout),
    );
    _pendingSave = future;
    return future;
  }

  static Future<void> _saveLayoutSequential(BoothLayoutConfig? layout) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final imageFile = File('${dir.path}${Platform.pathSeparator}$_imageFileName');
      final metaFile = File('${dir.path}${Platform.pathSeparator}$_metaFileName');

      if (layout == null) {
        _lastSavedImageBytes = null;
        if (await imageFile.exists()) await imageFile.delete();
        if (await metaFile.exists()) await metaFile.delete();
        return;
      }

      if (!identical(_lastSavedImageBytes, layout.imageBytes)) {
        await imageFile.writeAsBytes(layout.imageBytes, flush: true);
        _lastSavedImageBytes = layout.imageBytes;
      }
      await metaFile.writeAsString(
        jsonEncode(layout.toMetadataJson()),
        flush: true,
      );
    } on MissingPluginException {
      // Ignored in unit/widget test environments without path_provider binding.
    } catch (_) {
      // Persistence failures should not block booth operation.
    }
  }

  /// Restores the previously saved layout from the app documents directory, if any.
  static Future<BoothLayoutConfig?> loadSavedLayout() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final imageFile = File('${dir.path}${Platform.pathSeparator}$_imageFileName');
      final metaFile = File('${dir.path}${Platform.pathSeparator}$_metaFileName');

      if (!await imageFile.exists() || !await metaFile.exists()) {
        return null;
      }

      final bytes = await imageFile.readAsBytes();
      final rawJson = await metaFile.readAsString();
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      _lastSavedImageBytes = bytes;
      return BoothLayoutConfig.fromMetadataJson(decoded, bytes);
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }
}
