import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:face_detection_tflite/face_detection_tflite_native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../services/booth_settings.dart';
import '../services/countdown_controller.dart';
import '../services/dev_logger.dart';
import '../widgets/face_overlay_painter.dart';
import '../widgets/layout_editor_sheet.dart';
import 'admin_screen.dart';
import 'preview_screen.dart';

/// Main photo-booth screen: streams camera frames, runs offline face detection,
/// counts down 5 seconds when a face is present, captures a photo, and opens
/// the print preview screen.
class BoothScreen extends StatefulWidget {
  const BoothScreen({
    super.key,
    this.settings,
    this.logger,
  });

  final BoothSettings? settings;
  final DevLogger? logger;

  @override
  State<BoothScreen> createState() => _BoothScreenState();
}

class _BoothScreenState extends State<BoothScreen> with WidgetsBindingObserver {
  late final BoothSettings _settings;
  late final DevLogger _logger;
  late final CountdownController _countdown;

  List<CameraDescription> _cameras = const [];
  int _selectedCameraIndex = 0;
  CameraController? _cameraController;
  FaceDetector? _faceDetector;

  bool _isInitializing = true;
  bool _isDetecting = false;
  bool _isDisposed = false;
  bool _loggedFirstFrame = false;
  DateTime _lastInferenceAt = DateTime.fromMillisecondsSinceEpoch(0);
  String? _errorMessage;

  List<Rect> _faceBoxes = const [];
  Size _streamImageSize = Size.zero;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _settings = widget.settings ?? BoothSettings.instance;
    _logger = widget.logger ?? DevLogger.instance;
    _settings.addListener(_handleSettingsChanged);
    _countdown = CountdownController(
      durationSeconds: _settings.countdownSeconds,
      missGracePeriod: _settings.missGracePeriod,
      onCountdownComplete: _captureAndNavigate,
      onStatusChanged: (previous, next) {
        _logger.info('Countdown', '${previous.name} -> ${next.name}');
      },
    );
    _logger.info('App', 'BoothScreen initialized');
    unawaited(_settings.loadPersistedLayout());
    _initialize();
  }

  void _handleSettingsChanged() {
    _countdown.updateConfig(
      durationSeconds: _settings.countdownSeconds,
      missGracePeriod: _settings.missGracePeriod,
    );
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) {
      return;
    }

    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      unawaited(_stopStreamSafely());
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_startStreamSafely());
    }
  }

  Future<void> _initialize() async {
    setState(() {
      _isInitializing = true;
      _errorMessage = null;
    });

    try {
      final cameras = await availableCameras();
      _logger.info('Camera', 'Discovered ${cameras.length} camera(s)');
      if (cameras.isEmpty) {
        _logger.warn('Camera', 'No camera detected on device');
        setState(() {
          _isInitializing = false;
          _errorMessage = 'No camera detected on this device.';
        });
        return;
      }

      // Prefer a front-facing camera when available (typical for photo booths).
      final frontIndex = cameras.indexWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
      );
      _cameras = cameras;
      _selectedCameraIndex = frontIndex >= 0 ? frontIndex : 0;

      final selected = _cameras[_selectedCameraIndex];
      _logger.info(
        'Camera',
        'Selected ${selected.name} (${selected.lensDirection.name}, sensor=${selected.sensorOrientation})',
      );

      _faceDetector ??= await FaceDetector.create(
        model: selected.lensDirection == CameraLensDirection.front
            ? FaceDetectionModel.frontCamera
            : FaceDetectionModel.backCamera,
      );
      _logger.info('FaceDetect', 'FaceDetector initialized');

      await _startCamera(selected);
    } catch (error) {
      _logger.error('Camera', 'Camera/face detector setup failed', details: '$error');
      if (!mounted) return;
      setState(() {
        _isInitializing = false;
        _errorMessage = 'Camera/face detector setup failed: $error';
      });
    }
  }

  Future<void> _startCamera(CameraDescription camera) async {
    await _stopStreamSafely();
    await _cameraController?.dispose();

    // Mobile (Android YUV420 / iOS NV12) uses YUV420 because camera_avfoundation
    // does not populate bytesPerPixel on single-plane BGRA frames; desktop uses BGRA8888.
    final ImageFormatGroup? formatGroup =
        !kIsWeb && (Platform.isAndroid || Platform.isIOS)
            ? ImageFormatGroup.yuv420
            : (!kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux))
                ? ImageFormatGroup.bgra8888
                : null;

    final controller = CameraController(
      camera,
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: formatGroup,
    );

    await controller.initialize();
    if (_isDisposed || !mounted) {
      await controller.dispose();
      return;
    }

    _cameraController = controller;
    _loggedFirstFrame = false;
    setState(() {
      _isInitializing = false;
      _faceBoxes = const [];
    });

    await _startStreamSafely();
  }

  Future<void> _startStreamSafely() async {
    final controller = _cameraController;
    if (controller == null ||
        !controller.value.isInitialized ||
        controller.value.isStreamingImages) {
      return;
    }

    try {
      await controller.startImageStream(_processCameraImage);
      _logger.info('Camera', 'Image stream started');
    } catch (error) {
      _logger.error('Camera', 'Could not start camera stream', details: '$error');
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not start camera stream: $error';
      });
    }
  }

  Future<void> _stopStreamSafely() async {
    final controller = _cameraController;
    if (controller == null ||
        !controller.value.isInitialized ||
        !controller.value.isStreamingImages) {
      return;
    }
    try {
      await controller.stopImageStream();
    } catch (_) {
      // Ignore stream-stop errors during teardown/camera switch.
    }
  }

  Future<void> _processCameraImage(CameraImage image) async {
    if (_isDisposed || _isDetecting || _countdown.isPaused) return;
    if (_countdown.status == BoothStatus.capturing) return;

    // Throttle detection to keep UI smooth across desktop & mobile.
    final now = DateTime.now();
    if (now.difference(_lastInferenceAt).inMilliseconds < _settings.inferenceIntervalMs) {
      return;
    }

    final detector = _faceDetector;
    final controller = _cameraController;
    if (detector == null || controller == null) return;

    _isDetecting = true;
    _lastInferenceAt = now;
    final stopwatch = Stopwatch()..start();

    try {
      const int maxDim = 640;
      final isFront =
          controller.description.lensDirection == CameraLensDirection.front;
      final rotation = rotationForFrame(
        width: image.width,
        height: image.height,
        sensorOrientation: controller.description.sensorOrientation,
        isFrontCamera: isFront,
        deviceOrientation: _effectiveDeviceOrientation(context),
      );
      final detectedFrameSize = detectionSize(
        width: image.width,
        height: image.height,
        rotation: rotation,
        maxDim: maxDim,
      );

      final planes = <CameraPlane>[
        for (final p in image.planes)
          (
            bytes: p.bytes,
            rowStride: p.bytesPerRow,
            pixelStride: p.bytesPerPixel ?? (image.planes.length == 1 ? 4 : 1),
          ),
      ];
      final isBgra = image.format.group == ImageFormatGroup.bgra8888 ||
          image.format.raw == 'BGRA' ||
          (!kIsWeb && (Platform.isIOS || Platform.isMacOS || Platform.isWindows));
      final frame = prepareCameraFrame(
        width: image.width,
        height: image.height,
        planes: planes,
        rotation: rotation,
        isBgra: isBgra,
      );

      if (!_loggedFirstFrame) {
        _loggedFirstFrame = true;
        _logger.info(
          'Camera',
          'Stream frame: ${image.width}x${image.height} '
              'format=${image.format.group.name} planes=${image.planes.length} '
              'rot=${rotation?.name ?? "none"} conv=${frame?.conversion.name ?? "null"}',
        );
      }

      if (frame == null) {
        _logger.warn(
          'FaceDetect',
          'Unsupported camera frame layout',
          details: 'format=${image.format.group.name} planes=${image.planes.length}',
        );
        return;
      }

      final faces = await detector.detectFacesFromCameraFrame(
        frame,
        mode: FaceDetectionMode.fast,
        maxDim: maxDim,
      );
      stopwatch.stop();
      final elapsedMs = stopwatch.elapsedMilliseconds;
      _logger.recordFrameProcessed(inferenceMs: elapsedMs);
      if (_settings.verboseDetectionLogs) {
        _logger.debug(
          'FaceDetect',
          'Detected ${faces.length} face(s) in ${elapsedMs}ms',
          details: 'frame=${image.width}x${image.height} rot=$rotation',
        );
      }

      if (_isDisposed || !mounted) return;

      final boxes = faces
          .map(
            (face) => Rect.fromLTRB(
              face.boundingBox.topLeft.x,
              face.boundingBox.topLeft.y,
              face.boundingBox.bottomRight.x,
              face.boundingBox.bottomRight.y,
            ),
          )
          .toList(growable: false);

      setState(() {
        _faceBoxes = boxes;
        _streamImageSize = detectedFrameSize;
      });

      _countdown.onFaceDetectionResult(faces.isNotEmpty);
    } catch (error) {
      _logger.warn('FaceDetect', 'Skipped frame due to inference error', details: '$error');
    } finally {
      _isDetecting = false;
    }
  }

  DeviceOrientation _effectiveDeviceOrientation(BuildContext context) {
    final controller = _cameraController;
    if (controller != null && controller.value.isInitialized) {
      return controller.value.deviceOrientation;
    }
    return MediaQuery.of(context).orientation == Orientation.portrait
        ? DeviceOrientation.portraitUp
        : DeviceOrientation.landscapeLeft;
  }

  Future<void> _captureAndNavigate() async {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized || !mounted) {
      _countdown.reset();
      return;
    }

    try {
      await _stopStreamSafely();
      final xFile = await controller.takePicture();
      final bytes = await xFile.readAsBytes();
      _logger.recordCaptureCompleted();
      _logger.info(
        'Capture',
        'Photo captured (${(bytes.lengthInBytes / 1024).toStringAsFixed(1)} KB)',
      );

      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PreviewScreen(
            imageBytes: bytes,
            initialPaperSize: _settings.defaultPaperSize,
            settings: _settings,
            logger: _logger,
          ),
        ),
      );
    } catch (error) {
      _logger.error('Capture', 'Capture failed', details: '$error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Capture failed: $error')),
        );
      }
    } finally {
      if (mounted && !_isDisposed) {
        _countdown.reset();
        setState(() => _faceBoxes = const []);
        await _startStreamSafely();
      }
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2) return;
    _countdown.reset();
    _selectedCameraIndex = (_selectedCameraIndex + 1) % _cameras.length;
    final nextCamera = _cameras[_selectedCameraIndex];
    _logger.info(
      'Camera',
      'Switching to ${nextCamera.name} (${nextCamera.lensDirection.name})',
    );
    setState(() => _isInitializing = true);
    await _startCamera(nextCamera);
  }

  Future<void> _openLayoutPicker() async {
    if (_countdown.status == BoothStatus.capturing) return;

    await _stopStreamSafely();
    _countdown.reset();

    if (!mounted) return;
    await showLayoutEditorSheet(
      context,
      settings: _settings,
      logger: _logger,
    );

    if (mounted && !_isDisposed) {
      await _startStreamSafely();
    }
  }

  Future<void> _openAdminPanel() async {
    if (_countdown.status == BoothStatus.capturing) return;

    final authorized = await showAdminPinDialog(
      context,
      settings: _settings,
      logger: _logger,
    );
    if (!authorized || !mounted) return;

    await _stopStreamSafely();
    _countdown.reset();

    final controller = _cameraController;
    final cameraSummary = controller != null && controller.value.isInitialized
        ? '${controller.description.name} (${controller.description.lensDirection.name})'
        : 'Not initialized';

    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AdminScreen(
          settings: _settings,
          logger: _logger,
          cameraSummary: cameraSummary,
        ),
      ),
    );

    if (mounted && !_isDisposed) {
      await _startStreamSafely();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _settings.removeListener(_handleSettingsChanged);
    _countdown.dispose();
    final controller = _cameraController;
    _cameraController = null;
    if (controller != null) {
      unawaited(_disposeCamera(controller));
    }
    unawaited(_faceDetector?.dispose());
    super.dispose();
  }

  Future<void> _disposeCamera(CameraController controller) async {
    try {
      if (controller.value.isInitialized && controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
    } catch (_) {}
    await controller.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: GestureDetector(
          onLongPress: _openAdminPanel,
          child: Text(_settings.eventTitle),
        ),
        actions: [
          if (!_settings.kioskMode)
            IconButton(
              icon: Icon(
                _settings.hasActiveLayout
                    ? Icons.dashboard_customize
                    : Icons.dashboard_customize_outlined,
              ),
              tooltip: 'Photo Layout (Gallery)',
              onPressed: _openLayoutPicker,
            ),
          if (_cameras.length > 1)
            IconButton(
              icon: const Icon(Icons.cameraswitch_outlined),
              tooltip: 'Switch Camera',
              onPressed: _isInitializing ? null : _switchCamera,
            ),
          if (!_settings.kioskMode)
            IconButton(
              icon: const Icon(Icons.admin_panel_settings_outlined),
              tooltip: 'Admin & Developer Tools',
              onPressed: _openAdminPanel,
            ),
        ],
      ),
      body: SafeArea(
        child: _buildBody(context),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_isInitializing) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Starting camera & face detector...'),
          ],
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.videocam_off_outlined, size: 56),
              const SizedBox(height: 16),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _initialize,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) {
      return const Center(child: Text('Camera unavailable.'));
    }

    final isFrontCamera =
        controller.description.lensDirection == CameraLensDirection.front;
    final effectiveOrientation = _effectiveDeviceOrientation(context);
    final isPortrait = effectiveOrientation == DeviceOrientation.portraitUp ||
        effectiveOrientation == DeviceOrientation.portraitDown;
    final rawRatio = controller.value.aspectRatio > 0
        ? controller.value.aspectRatio
        : 4 / 3;
    final displayAspectRatio =
        (!kIsWeb && (Platform.isAndroid || Platform.isIOS) && isPortrait)
            ? 1.0 / rawRatio
            : rawRatio;

    return ListenableBuilder(
      listenable: _countdown,
      builder: (context, _) {
        final theme = Theme.of(context);
        final screenSize = MediaQuery.of(context).size;
        final isHorizontal = screenSize.width >= screenSize.height;

        final previewPane = Padding(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: AspectRatio(
                aspectRatio: displayAspectRatio,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CameraPreview(controller),
                    if (_settings.showFaceOverlay)
                      CustomPaint(
                        painter: FaceOverlayPainter(
                          faceBoxes: _faceBoxes,
                          imageSize: _streamImageSize,
                          isFrontCamera:
                              isFrontCamera && _settings.mirrorFrontOverlay,
                          isCountingDown: _countdown.isCountingDown,
                        ),
                      ),
                    Positioned(
                      top: 16,
                      left: 16,
                      right: 16,
                      child: Center(
                        child: _StatusBanner(countdown: _countdown),
                      ),
                    ),
                    if (_countdown.isCountingDown)
                      Center(
                        child: _CountdownBadge(
                          seconds: _countdown.secondsRemaining,
                        ),
                      ),
                    if (_settings.hasActiveLayout)
                      Positioned(
                        left: 12,
                        bottom: 12,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: Colors.tealAccent.withValues(alpha: 0.65),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.dashboard_customize,
                                size: 14,
                                color: Colors.tealAccent,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Layout: ${_settings.activeLayout!.name}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Colors.white,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (_countdown.status == BoothStatus.capturing)
                      Container(
                        color: Colors.black54,
                        child: const Center(
                          child: CircularProgressIndicator(),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );

        final layoutButton = OutlinedButton.icon(
          onPressed: _countdown.status == BoothStatus.capturing
              ? null
              : _openLayoutPicker,
          icon: Icon(
            _settings.hasActiveLayout
                ? Icons.dashboard_customize
                : Icons.photo_library_outlined,
          ),
          label: Text(_settings.hasActiveLayout ? 'Layout Active' : 'Layout'),
          style: isHorizontal
              ? OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 16,
                  ),
                )
              : null,
        );

        final pauseButton = OutlinedButton.icon(
          onPressed: _countdown.status == BoothStatus.capturing
              ? null
              : _countdown.togglePause,
          icon: Icon(
            _countdown.isPaused ? Icons.play_arrow : Icons.pause,
          ),
          label: Text(
            _countdown.isPaused ? 'Resume Auto' : 'Pause Auto',
          ),
          style: isHorizontal
              ? OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 16,
                  ),
                )
              : null,
        );

        final captureButton = FilledButton.icon(
          onPressed: _countdown.status == BoothStatus.capturing
              ? null
              : () {
                  _logger.info('Capture', 'Manual capture triggered');
                  _countdown.beginManualCapture();
                  _captureAndNavigate();
                },
          icon: const Icon(Icons.camera_alt),
          label: const Text('Capture Now'),
          style: isHorizontal
              ? FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 18,
                  ),
                )
              : null,
        );

        if (isHorizontal) {
          return Row(
            children: [
              Expanded(child: previewPane),
              if (!_settings.kioskMode)
                Container(
                  width: 232,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest
                        .withValues(alpha: 0.35),
                    border: Border(
                      left: BorderSide(color: theme.colorScheme.outlineVariant),
                    ),
                  ),
                  child: Center(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          captureButton,
                          const SizedBox(height: 12),
                          pauseButton,
                          const SizedBox(height: 12),
                          layoutButton,
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        }

        return Column(
          children: [
            Expanded(child: previewPane),
            if (!_settings.kioskMode)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    layoutButton,
                    pauseButton,
                    captureButton,
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.countdown});

  final CountdownController countdown;

  @override
  Widget build(BuildContext context) {
    final (String text, Color color) = switch (countdown.status) {
      BoothStatus.waitingForFace => (
          'Look at the camera — waiting for face...',
          Colors.black87,
        ),
      BoothStatus.countingDown => (
          'Face detected! Hold still — taking photo in ${countdown.secondsRemaining}s',
          Colors.green.shade800,
        ),
      BoothStatus.capturing => ('Capturing photo...', Colors.blue.shade800),
      BoothStatus.paused => ('Auto-capture paused', Colors.orange.shade900),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _CountdownBadge extends StatelessWidget {
  const _CountdownBadge({required this.seconds});

  final int seconds;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 120,
      height: 120,
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.6),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.greenAccent, width: 4),
      ),
      alignment: Alignment.center,
      child: Text(
        '$seconds',
        style: const TextStyle(
          fontSize: 56,
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
      ),
    );
  }
}
