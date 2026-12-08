import 'dart:convert';
import 'dart:io';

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

  /// Opens the platform gallery picker (PHPicker on iPadOS/iOS, Photo Picker on
  /// Android, file dialog on desktop) and analyzes the chosen layout image.
  ///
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
    return LayoutCompositor.analyzeLayoutAsync(bytes, name: displayName);
  }

  /// Saves [layout] to the app documents directory, or deletes saved files when `null`.
  static Future<void> saveLayout(BoothLayoutConfig? layout) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final imageFile = File('${dir.path}${Platform.pathSeparator}$_imageFileName');
      final metaFile = File('${dir.path}${Platform.pathSeparator}$_metaFileName');

      if (layout == null) {
        if (await imageFile.exists()) await imageFile.delete();
        if (await metaFile.exists()) await metaFile.delete();
        return;
      }

      await imageFile.writeAsBytes(layout.imageBytes, flush: true);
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
      return BoothLayoutConfig.fromMetadataJson(decoded, bytes);
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }
}
