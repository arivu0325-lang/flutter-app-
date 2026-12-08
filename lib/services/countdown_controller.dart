import 'dart:async';
import 'package:flutter/foundation.dart';

/// Current capture workflow state for the face-triggered photo booth.
enum BoothStatus {
  /// Waiting for at least one face to enter the camera frame.
  waitingForFace,

  /// A face is detected and the 5-second countdown is actively running.
  countingDown,

  /// Countdown reached zero and the camera is capturing a high-res photo.
  capturing,

  /// Auto-capture is paused by the user.
  paused,
}

/// Manages the 5-second countdown triggered when a face is detected.
///
/// Includes a short grace period before cancelling if a single camera frame
/// misses the face, preventing jittery resets during normal movement.
class CountdownController extends ChangeNotifier {
  CountdownController({
    this.durationSeconds = 5,
    this.missGracePeriod = const Duration(milliseconds: 600),
    this.onCountdownComplete,
  }) : _secondsRemaining = durationSeconds;

  /// Total countdown duration in seconds (defaults to 5).
  final int durationSeconds;

  /// How long a face can briefly disappear before resetting the countdown.
  final Duration missGracePeriod;

  /// Invoked once when the countdown reaches 0.
  final VoidCallback? onCountdownComplete;

  BoothStatus _status = BoothStatus.waitingForFace;
  int _secondsRemaining;
  Timer? _tickTimer;
  DateTime? _lastFaceSeenAt;

  BoothStatus get status => _status;
  int get secondsRemaining => _secondsRemaining;
  bool get isCountingDown => _status == BoothStatus.countingDown;
  bool get isPaused => _status == BoothStatus.paused;

  /// Updates the controller with the latest frame's face detection outcome.
  void onFaceDetectionResult(bool hasFace, {DateTime? now}) {
    if (_status == BoothStatus.capturing || _status == BoothStatus.paused) {
      return;
    }

    final currentTime = now ?? DateTime.now();

    if (hasFace) {
      _lastFaceSeenAt = currentTime;
      if (_status == BoothStatus.waitingForFace) {
        _startCountdown();
      }
      return;
    }

    // No face in this frame: only reset if we've exceeded the grace period.
    if (_status == BoothStatus.countingDown) {
      final lastSeen = _lastFaceSeenAt;
      if (lastSeen == null || currentTime.difference(lastSeen) >= missGracePeriod) {
        _resetToWaiting();
      }
    }
  }

  void _startCountdown() {
    _tickTimer?.cancel();
    _status = BoothStatus.countingDown;
    _secondsRemaining = durationSeconds;
    notifyListeners();

    _tickTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_status != BoothStatus.countingDown) {
        timer.cancel();
        return;
      }

      if (_secondsRemaining > 1) {
        _secondsRemaining -= 1;
        notifyListeners();
      } else {
        _secondsRemaining = 0;
        _status = BoothStatus.capturing;
        timer.cancel();
        notifyListeners();
        onCountdownComplete?.call();
      }
    });
  }

  void _resetToWaiting() {
    _tickTimer?.cancel();
    _tickTimer = null;
    _status = BoothStatus.waitingForFace;
    _secondsRemaining = durationSeconds;
    notifyListeners();
  }

  /// Marks the controller as actively capturing (used for manual capture too).
  void beginManualCapture() {
    _tickTimer?.cancel();
    _tickTimer = null;
    _status = BoothStatus.capturing;
    notifyListeners();
  }

  /// Toggles auto-capture pause state.
  void togglePause() {
    if (_status == BoothStatus.capturing) return;

    if (_status == BoothStatus.paused) {
      _status = BoothStatus.waitingForFace;
      _secondsRemaining = durationSeconds;
    } else {
      _tickTimer?.cancel();
      _tickTimer = null;
      _status = BoothStatus.paused;
      _secondsRemaining = durationSeconds;
    }
    notifyListeners();
  }

  /// Resets back to waiting-for-face mode (e.g., when returning from preview).
  void reset() {
    _lastFaceSeenAt = null;
    _resetToWaiting();
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    super.dispose();
  }
}
