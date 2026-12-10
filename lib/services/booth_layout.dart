import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Determines whether the captured photo sits behind a transparent frame cutout
/// or on top of an opaque background template.
enum LayoutPlacementMode {
  behindLayout('Behind Frame', 'Photo sits underneath transparent cutouts'),
  onTopOfLayout('On Top', 'Photo sits on top of background artwork');

  const LayoutPlacementMode(this.label, this.description);

  final String label;
  final String description;
}

/// How the captured photo fits inside the layout's target photo slot.
enum PhotoSlotFit {
  cover('Fill Slot'),
  contain('Fit Entire Photo');

  const PhotoSlotFit(this.label);

  final String label;
}

/// Normalized `[0.0, 1.0]` rectangle specifying where a photo is placed
/// relative to the layout image's width and height.
class NormalizedRect {
  const NormalizedRect({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  static const NormalizedRect fullFrame = NormalizedRect(
    left: 0.0,
    top: 0.0,
    width: 1.0,
    height: 1.0,
  );

  static const NormalizedRect centeredCard = NormalizedRect(
    left: 0.1,
    top: 0.1,
    width: 0.8,
    height: 0.68,
  );

  final double left;
  final double top;
  final double width;
  final double height;

  double get right => left + width;
  double get bottom => top + height;

  /// Returns a clamped copy that stays inside `[0.0, 1.0]` with at least [minSize].
  NormalizedRect clamped({double minSize = 0.1}) {
    final safeW = width.clamp(minSize, 1.0);
    final safeH = height.clamp(minSize, 1.0);
    final safeL = left.clamp(0.0, 1.0 - safeW);
    final safeT = top.clamp(0.0, 1.0 - safeH);
    return NormalizedRect(
      left: safeL,
      top: safeT,
      width: safeW,
      height: safeH,
    );
  }

  Rect toPixelRect(Size size) {
    return Rect.fromLTWH(
      left * size.width,
      top * size.height,
      width * size.width,
      height * size.height,
    );
  }

  NormalizedRect copyWith({
    double? left,
    double? top,
    double? width,
    double? height,
  }) {
    return NormalizedRect(
      left: left ?? this.left,
      top: top ?? this.top,
      width: width ?? this.width,
      height: height ?? this.height,
    ).clamped();
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'left': left,
        'top': top,
        'width': width,
        'height': height,
      };

  factory NormalizedRect.fromJson(Map<String, dynamic> json) {
    return NormalizedRect(
      left: (json['left'] as num?)?.toDouble() ?? 0.0,
      top: (json['top'] as num?)?.toDouble() ?? 0.0,
      width: (json['width'] as num?)?.toDouble() ?? 1.0,
      height: (json['height'] as num?)?.toDouble() ?? 1.0,
    ).clamped();
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NormalizedRect &&
          left == other.left &&
          top == other.top &&
          width == other.width &&
          height == other.height;

  @override
  int get hashCode => Object.hash(left, top, width, height);
}

/// Active gallery-picked layout configuration applied to captured photos.
class BoothLayoutConfig {
  const BoothLayoutConfig({
    required this.imageBytes,
    required this.imageWidth,
    required this.imageHeight,
    required this.name,
    required this.hasTransparentCutout,
    this.detectedCutout,
    required this.placementMode,
    required this.photoSlot,
    this.photoFit = PhotoSlotFit.cover,
    this.cornerRadiusFraction = 0.0,
    this.photoZoom = 1.0,
    this.photoOffsetX = 0.0,
    this.photoOffsetY = 0.0,
  });

  static const double minPhotoZoom = 0.5;
  static const double maxPhotoZoom = 3.0;
  static const double minPhotoOffset = -1.0;
  static const double maxPhotoOffset = 1.0;

  final Uint8List imageBytes;
  final int imageWidth;
  final int imageHeight;
  final String name;
  final bool hasTransparentCutout;
  final NormalizedRect? detectedCutout;
  final LayoutPlacementMode placementMode;
  final NormalizedRect photoSlot;
  final PhotoSlotFit photoFit;
  final double cornerRadiusFraction;
  final double photoZoom;
  final double photoOffsetX;
  final double photoOffsetY;

  Offset get photoOffset => Offset(photoOffsetX, photoOffsetY);

  double get aspectRatio =>
      imageWidth > 0 && imageHeight > 0 ? imageWidth / imageHeight : 1.0;

  BoothLayoutConfig copyWith({
    Uint8List? imageBytes,
    int? imageWidth,
    int? imageHeight,
    String? name,
    bool? hasTransparentCutout,
    NormalizedRect? detectedCutout,
    LayoutPlacementMode? placementMode,
    NormalizedRect? photoSlot,
    PhotoSlotFit? photoFit,
    double? cornerRadiusFraction,
    double? photoZoom,
    double? photoOffsetX,
    double? photoOffsetY,
  }) {
    return BoothLayoutConfig(
      imageBytes: imageBytes ?? this.imageBytes,
      imageWidth: imageWidth ?? this.imageWidth,
      imageHeight: imageHeight ?? this.imageHeight,
      name: name ?? this.name,
      hasTransparentCutout: hasTransparentCutout ?? this.hasTransparentCutout,
      detectedCutout: detectedCutout ?? this.detectedCutout,
      placementMode: placementMode ?? this.placementMode,
      photoSlot: (photoSlot ?? this.photoSlot).clamped(),
      photoFit: photoFit ?? this.photoFit,
      cornerRadiusFraction:
          (cornerRadiusFraction ?? this.cornerRadiusFraction).clamp(0.0, 0.2),
      photoZoom:
          (photoZoom ?? this.photoZoom).clamp(minPhotoZoom, maxPhotoZoom),
      photoOffsetX: (photoOffsetX ?? this.photoOffsetX)
          .clamp(minPhotoOffset, maxPhotoOffset),
      photoOffsetY: (photoOffsetY ?? this.photoOffsetY)
          .clamp(minPhotoOffset, maxPhotoOffset),
    );
  }

  Map<String, dynamic> toMetadataJson() => <String, dynamic>{
        'imageWidth': imageWidth,
        'imageHeight': imageHeight,
        'name': name,
        'hasTransparentCutout': hasTransparentCutout,
        'detectedCutout': detectedCutout?.toJson(),
        'placementMode': placementMode.name,
        'photoSlot': photoSlot.toJson(),
        'photoFit': photoFit.name,
        'cornerRadiusFraction': cornerRadiusFraction,
        'photoZoom': photoZoom,
        'photoOffsetX': photoOffsetX,
        'photoOffsetY': photoOffsetY,
      };

  static BoothLayoutConfig fromMetadataJson(
    Map<String, dynamic> json,
    Uint8List imageBytes,
  ) {
    final placementName = json['placementMode'] as String?;
    final fitName = json['photoFit'] as String?;
    final detectedJson = json['detectedCutout'] as Map<String, dynamic>?;
    final slotJson = json['photoSlot'] as Map<String, dynamic>?;

    return BoothLayoutConfig(
      imageBytes: imageBytes,
      imageWidth: (json['imageWidth'] as num?)?.toInt() ?? 1000,
      imageHeight: (json['imageHeight'] as num?)?.toInt() ?? 1500,
      name: (json['name'] as String?) ?? 'Gallery Layout',
      hasTransparentCutout: (json['hasTransparentCutout'] as bool?) ?? false,
      detectedCutout:
          detectedJson != null ? NormalizedRect.fromJson(detectedJson) : null,
      placementMode: LayoutPlacementMode.values.firstWhere(
        (m) => m.name == placementName,
        orElse: () => LayoutPlacementMode.behindLayout,
      ),
      photoSlot: slotJson != null
          ? NormalizedRect.fromJson(slotJson)
          : NormalizedRect.centeredCard,
      photoFit: PhotoSlotFit.values.firstWhere(
        (f) => f.name == fitName,
        orElse: () => PhotoSlotFit.cover,
      ),
      cornerRadiusFraction:
          ((json['cornerRadiusFraction'] as num?)?.toDouble() ?? 0.0)
              .clamp(0.0, 0.2),
      photoZoom: ((json['photoZoom'] as num?)?.toDouble() ?? 1.0)
          .clamp(minPhotoZoom, maxPhotoZoom),
      photoOffsetX: ((json['photoOffsetX'] as num?)?.toDouble() ?? 0.0)
          .clamp(minPhotoOffset, maxPhotoOffset),
      photoOffsetY: ((json['photoOffsetY'] as num?)?.toDouble() ?? 0.0)
          .clamp(minPhotoOffset, maxPhotoOffset),
    );
  }
}

class _ComposeRequest {
  const _ComposeRequest({
    required this.photoBytes,
    required this.layoutBytes,
    required this.placementMode,
    required this.photoSlot,
    required this.photoFit,
    required this.cornerRadiusFraction,
    required this.photoZoom,
    required this.photoOffsetX,
    required this.photoOffsetY,
    required this.maxOutputDimension,
  });

  final Uint8List photoBytes;
  final Uint8List? layoutBytes;
  final LayoutPlacementMode placementMode;
  final NormalizedRect photoSlot;
  final PhotoSlotFit photoFit;
  final double cornerRadiusFraction;
  final double photoZoom;
  final double photoOffsetX;
  final double photoOffsetY;
  final int maxOutputDimension;
}

/// Inspects gallery layout images (e.g., transparent cutout detection) and
/// composites captured booth photos into the active layout.
class LayoutCompositor {
  const LayoutCompositor._();

  /// Decodes a gallery image, detects any transparent cutout window, and
  /// returns an initial [BoothLayoutConfig] with sensible defaults.
  static BoothLayoutConfig analyzeLayout(
    Uint8List bytes, {
    String name = 'Gallery Layout',
  }) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) {
      throw const FormatException('Could not decode selected layout image.');
    }

    final oriented = img.bakeOrientation(decoded);
    final width = oriented.width;
    final height = oriented.height;
    final cutout = _detectTransparentCutout(oriented);

    if (cutout != null) {
      return BoothLayoutConfig(
        imageBytes: bytes,
        imageWidth: width,
        imageHeight: height,
        name: name,
        hasTransparentCutout: true,
        detectedCutout: cutout,
        placementMode: LayoutPlacementMode.behindLayout,
        photoSlot: cutout,
        photoFit: PhotoSlotFit.cover,
        cornerRadiusFraction: 0.0,
      );
    }

    return BoothLayoutConfig(
      imageBytes: bytes,
      imageWidth: width,
      imageHeight: height,
      name: name,
      hasTransparentCutout: false,
      detectedCutout: null,
      placementMode: LayoutPlacementMode.onTopOfLayout,
      photoSlot: NormalizedRect.centeredCard,
      photoFit: PhotoSlotFit.cover,
      cornerRadiusFraction: 0.03,
    );
  }

  /// Async wrapper for [analyzeLayout] that runs on a background isolate.
  static Future<BoothLayoutConfig> analyzeLayoutAsync(
    Uint8List bytes, {
    String name = 'Gallery Layout',
  }) {
    return compute(
      (Map<String, Object> args) => analyzeLayout(
        args['bytes']! as Uint8List,
        name: args['name']! as String,
      ),
      <String, Object>{'bytes': bytes, 'name': name},
    );
  }

  /// Composites [photoBytes] into [layout] and returns encoded JPEG bytes.
  static Future<Uint8List> compose({
    required Uint8List photoBytes,
    required BoothLayoutConfig layout,
    int maxOutputDimension = 2400,
  }) {
    return compute(
      _composeSync,
      _ComposeRequest(
        photoBytes: photoBytes,
        layoutBytes: layout.imageBytes,
        placementMode: layout.placementMode,
        photoSlot: layout.photoSlot,
        photoFit: layout.photoFit,
        cornerRadiusFraction: layout.cornerRadiusFraction,
        photoZoom: layout.photoZoom,
        photoOffsetX: layout.photoOffsetX,
        photoOffsetY: layout.photoOffsetY,
        maxOutputDimension: maxOutputDimension,
      ),
    );
  }

  /// Synchronous variant of [compose] useful in unit tests or direct callers.
  static Uint8List composeSync({
    required Uint8List photoBytes,
    required BoothLayoutConfig layout,
    int maxOutputDimension = 2400,
  }) {
    return _composeSync(
      _ComposeRequest(
        photoBytes: photoBytes,
        layoutBytes: layout.imageBytes,
        placementMode: layout.placementMode,
        photoSlot: layout.photoSlot,
        photoFit: layout.photoFit,
        cornerRadiusFraction: layout.cornerRadiusFraction,
        photoZoom: layout.photoZoom,
        photoOffsetX: layout.photoOffsetX,
        photoOffsetY: layout.photoOffsetY,
        maxOutputDimension: maxOutputDimension,
      ),
    );
  }

  /// Renders a normal photo (no layout) with user-adjusted [photoZoom] and
  /// [photoOffset] onto a clean white print canvas.
  static Future<Uint8List> composeNormalPhoto({
    required Uint8List photoBytes,
    double photoZoom = 1.0,
    Offset photoOffset = Offset.zero,
    int maxOutputDimension = 2400,
  }) {
    return compute(
      _composeSync,
      _ComposeRequest(
        photoBytes: photoBytes,
        layoutBytes: null,
        placementMode: LayoutPlacementMode.onTopOfLayout,
        photoSlot: NormalizedRect.fullFrame,
        photoFit: PhotoSlotFit.contain,
        cornerRadiusFraction: 0.0,
        photoZoom: photoZoom,
        photoOffsetX: photoOffset.dx,
        photoOffsetY: photoOffset.dy,
        maxOutputDimension: maxOutputDimension,
      ),
    );
  }

  /// Synchronous variant of [composeNormalPhoto] useful in tests.
  static Uint8List composeNormalPhotoSync({
    required Uint8List photoBytes,
    double photoZoom = 1.0,
    Offset photoOffset = Offset.zero,
    int maxOutputDimension = 2400,
  }) {
    return _composeSync(
      _ComposeRequest(
        photoBytes: photoBytes,
        layoutBytes: null,
        placementMode: LayoutPlacementMode.onTopOfLayout,
        photoSlot: NormalizedRect.fullFrame,
        photoFit: PhotoSlotFit.contain,
        cornerRadiusFraction: 0.0,
        photoZoom: photoZoom,
        photoOffsetX: photoOffset.dx,
        photoOffsetY: photoOffset.dy,
        maxOutputDimension: maxOutputDimension,
      ),
    );
  }

  static Uint8List _composeSync(_ComposeRequest req) {
    final rawPhoto = img.decodeImage(req.photoBytes);
    if (rawPhoto == null) {
      throw const FormatException('Could not decode captured photo.');
    }
    final photo = img.bakeOrientation(rawPhoto);

    final layoutBytes = req.layoutBytes;
    if (layoutBytes == null) {
      final maxSide = math.max(photo.width, photo.height);
      final scale = maxSide > req.maxOutputDimension
          ? req.maxOutputDimension / maxSide
          : 1.0;
      final canvasW = math.max(1, (photo.width * scale).round());
      final canvasH = math.max(1, (photo.height * scale).round());

      final canvas = img.Image(width: canvasW, height: canvasH, numChannels: 4)
        ..letFillWhite();

      _compositePhotoIntoSlot(
        canvas: canvas,
        photo: photo,
        slotX: 0,
        slotY: 0,
        slotW: canvasW,
        slotH: canvasH,
        fit: req.photoFit,
        cornerRadiusFraction: req.cornerRadiusFraction,
        photoZoom: req.photoZoom,
        photoOffsetX: req.photoOffsetX,
        photoOffsetY: req.photoOffsetY,
      );

      return Uint8List.fromList(img.encodeJpg(canvas, quality: 95));
    }

    final rawLayout = img.decodeImage(layoutBytes);
    if (rawLayout == null) {
      throw const FormatException('Could not decode layout image.');
    }

    final layoutOriented = img.bakeOrientation(rawLayout);

    // Cap canvas size for crisp printing without excessive memory use.
    final maxSide = math.max(layoutOriented.width, layoutOriented.height);
    final scale = maxSide > req.maxOutputDimension
        ? req.maxOutputDimension / maxSide
        : 1.0;
    final canvasW = math.max(1, (layoutOriented.width * scale).round());
    final canvasH = math.max(1, (layoutOriented.height * scale).round());

    final layoutImg = (canvasW == layoutOriented.width &&
            canvasH == layoutOriented.height)
        ? layoutOriented
        : img.copyResize(
            layoutOriented,
            width: canvasW,
            height: canvasH,
            interpolation: img.Interpolation.linear,
          );

    final canvas = req.placementMode == LayoutPlacementMode.behindLayout
        ? (img.Image(width: canvasW, height: canvasH, numChannels: 4)
          ..letFillWhite())
        : layoutImg.convert(numChannels: 4);

    // Target pixel rectangle for the photo slot.
    final slot = req.photoSlot.clamped();
    final slotX = (slot.left * canvasW).round().clamp(0, canvasW - 1);
    final slotY = (slot.top * canvasH).round().clamp(0, canvasH - 1);
    final slotW = math.max(1, (slot.width * canvasW).round());
    final slotH = math.max(1, (slot.height * canvasH).round());

    _compositePhotoIntoSlot(
      canvas: canvas,
      photo: photo,
      slotX: slotX,
      slotY: slotY,
      slotW: slotW,
      slotH: slotH,
      fit: req.photoFit,
      cornerRadiusFraction: req.cornerRadiusFraction,
      photoZoom: req.photoZoom,
      photoOffsetX: req.photoOffsetX,
      photoOffsetY: req.photoOffsetY,
    );

    if (req.placementMode == LayoutPlacementMode.behindLayout) {
      img.compositeImage(
        canvas,
        layoutImg,
        dstX: 0,
        dstY: 0,
      );
    }

    return Uint8List.fromList(img.encodeJpg(canvas, quality: 95));
  }

  static void _compositePhotoIntoSlot({
    required img.Image canvas,
    required img.Image photo,
    required int slotX,
    required int slotY,
    required int slotW,
    required int slotH,
    required PhotoSlotFit fit,
    required double cornerRadiusFraction,
    required double photoZoom,
    required double photoOffsetX,
    required double photoOffsetY,
  }) {
    final clampedZoom = photoZoom.clamp(
      BoothLayoutConfig.minPhotoZoom,
      BoothLayoutConfig.maxPhotoZoom,
    );
    final clampedOffsetX = photoOffsetX.clamp(
      BoothLayoutConfig.minPhotoOffset,
      BoothLayoutConfig.maxPhotoOffset,
    );
    final clampedOffsetY = photoOffsetY.clamp(
      BoothLayoutConfig.minPhotoOffset,
      BoothLayoutConfig.maxPhotoOffset,
    );

    final baseScale = fit == PhotoSlotFit.cover
        ? math.max(slotW / photo.width, slotH / photo.height)
        : math.min(slotW / photo.width, slotH / photo.height);
    final effectiveScale = baseScale * clampedZoom;

    final scaledW = math.max(1, (photo.width * effectiveScale).round());
    final scaledH = math.max(1, (photo.height * effectiveScale).round());
    final resized = img.copyResize(
      photo,
      width: scaledW,
      height: scaledH,
      interpolation: img.Interpolation.linear,
    );

    final rgba = resized.numChannels == 4
        ? resized
        : resized.convert(numChannels: 4);

    if (cornerRadiusFraction > 0) {
      final radius =
          math.min(slotW, slotH) * cornerRadiusFraction.clamp(0.0, 0.2);
      if (radius >= 1.0) {
        _applyRoundedCorners(rgba, radius);
      }
    }

    // Position relative to the slot top-left, matching Transform.translate + Transform.scale.
    final relX = ((slotW - rgba.width) / 2).round() +
        (clampedOffsetX * slotW).round();
    final relY = ((slotH - rgba.height) / 2).round() +
        (clampedOffsetY * slotH).round();

    final visibleLeft = math.max(0, relX);
    final visibleTop = math.max(0, relY);
    final visibleRight = math.min(slotW, relX + rgba.width);
    final visibleBottom = math.min(slotH, relY + rgba.height);

    if (visibleRight <= visibleLeft || visibleBottom <= visibleTop) {
      return;
    }

    final srcX = visibleLeft - relX;
    final srcY = visibleTop - relY;
    final cropW = visibleRight - visibleLeft;
    final cropH = visibleBottom - visibleTop;

    final clipped = (srcX == 0 &&
            srcY == 0 &&
            cropW == rgba.width &&
            cropH == rgba.height)
        ? rgba
        : img.copyCrop(
            rgba,
            x: srcX,
            y: srcY,
            width: cropW,
            height: cropH,
          );

    img.compositeImage(
      canvas,
      clipped,
      dstX: slotX + visibleLeft,
      dstY: slotY + visibleTop,
    );
  }

  static void _applyRoundedCorners(img.Image image, double radius) {
    final w = image.width;
    final h = image.height;
    final r = radius;

    for (var y = 0; y < h; y++) {
      final inTop = y < r;
      final inBottom = y >= h - r;
      if (!inTop && !inBottom) continue;

      final cy = inTop ? r : (h - r);
      for (var x = 0; x < w; x++) {
        final inLeft = x < r;
        final inRight = x >= w - r;
        if (!inLeft && !inRight) continue;

        final cx = inLeft ? r : (w - r);
        final dx = (x + 0.5) - cx;
        final dy = (y + 0.5) - cy;
        final dist = math.sqrt(dx * dx + dy * dy);
        if (dist > r + 0.5) {
          image.getPixel(x, y).a = 0;
        } else if (dist > r - 0.5) {
          final coverage = (r + 0.5 - dist).clamp(0.0, 1.0);
          final p = image.getPixel(x, y);
          p.a = (p.a * coverage).round();
        }
      }
    }
  }

  /// Scans [oriented] for a transparent window cutout (connected component of
  /// alpha < 0.5). Returns `null` if the image is opaque or has no usable cutout.
  static NormalizedRect? _detectTransparentCutout(img.Image oriented) {
    if (!oriented.hasAlpha) return null;

    const int maxScanDim = 160;
    final maxSide = math.max(oriented.width, oriented.height);
    final scanScale = maxSide > maxScanDim ? maxScanDim / maxSide : 1.0;
    final scanW = math.max(1, (oriented.width * scanScale).round());
    final scanH = math.max(1, (oriented.height * scanScale).round());

    final sample = (scanW == oriented.width && scanH == oriented.height)
        ? oriented
        : img.copyResize(
            oriented,
            width: scanW,
            height: scanH,
            interpolation: img.Interpolation.nearest,
          );

    final totalPixels = scanW * scanH;
    final isTransparent = List<bool>.filled(totalPixels, false);
    var transparentCount = 0;

    for (var y = 0; y < scanH; y++) {
      for (var x = 0; x < scanW; x++) {
        final pixel = sample.getPixel(x, y);
        if (pixel.aNormalized < 0.5) {
          isTransparent[y * scanW + x] = true;
          transparentCount++;
        }
      }
    }

    // Must have enough transparency to form a window, but not be mostly empty.
    if (transparentCount < totalPixels * 0.03 ||
        transparentCount > totalPixels * 0.96) {
      return null;
    }

    final visited = List<bool>.filled(totalPixels, false);
    final queue = Queue<int>();

    _CutoutComponent? bestInterior;
    _CutoutComponent? bestAny;

    for (var start = 0; start < totalPixels; start++) {
      if (!isTransparent[start] || visited[start]) continue;

      visited[start] = true;
      queue.add(start);

      var count = 0;
      var minX = scanW;
      var maxX = 0;
      var minY = scanH;
      var maxY = 0;
      var touchesBorder = false;

      while (queue.isNotEmpty) {
        final idx = queue.removeFirst();
        final x = idx % scanW;
        final y = idx ~/ scanW;

        count++;
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
        if (x == 0 || y == 0 || x == scanW - 1 || y == scanH - 1) {
          touchesBorder = true;
        }

        // 4-neighbor BFS
        if (x > 0) {
          final n = idx - 1;
          if (isTransparent[n] && !visited[n]) {
            visited[n] = true;
            queue.add(n);
          }
        }
        if (x + 1 < scanW) {
          final n = idx + 1;
          if (isTransparent[n] && !visited[n]) {
            visited[n] = true;
            queue.add(n);
          }
        }
        if (y > 0) {
          final n = idx - scanW;
          if (isTransparent[n] && !visited[n]) {
            visited[n] = true;
            queue.add(n);
          }
        }
        if (y + 1 < scanH) {
          final n = idx + scanW;
          if (isTransparent[n] && !visited[n]) {
            visited[n] = true;
            queue.add(n);
          }
        }
      }

      final areaFraction = count / totalPixels;
      if (areaFraction < 0.03) continue;

      final candidate = _CutoutComponent(
        count: count,
        minX: minX,
        maxX: maxX,
        minY: minY,
        maxY: maxY,
        touchesBorder: touchesBorder,
      );

      if (!touchesBorder) {
        if (bestInterior == null || candidate.count > bestInterior.count) {
          bestInterior = candidate;
        }
      }
      if (bestAny == null || candidate.count > bestAny.count) {
        bestAny = candidate;
      }
    }

    final chosen = bestInterior ?? bestAny;
    if (chosen == null) return null;

    // Add a small bleed (0.8%) so anti-aliased cutout edges have no gap.
    const double bleed = 0.008;
    final left = ((chosen.minX / scanW) - bleed).clamp(0.0, 1.0);
    final top = ((chosen.minY / scanH) - bleed).clamp(0.0, 1.0);
    final right = (((chosen.maxX + 1) / scanW) + bleed).clamp(0.0, 1.0);
    final bottom = (((chosen.maxY + 1) / scanH) + bleed).clamp(0.0, 1.0);

    return NormalizedRect(
      left: left,
      top: top,
      width: right - left,
      height: bottom - top,
    ).clamped();
  }
}

class _CutoutComponent {
  const _CutoutComponent({
    required this.count,
    required this.minX,
    required this.maxX,
    required this.minY,
    required this.maxY,
    required this.touchesBorder,
  });

  final int count;
  final int minX;
  final int maxX;
  final int minY;
  final int maxY;
  final bool touchesBorder;
}

extension on img.Image {
  void letFillWhite() {
    img.fill(this, color: img.ColorRgba8(255, 255, 255, 255));
  }
}
