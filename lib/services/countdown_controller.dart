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
    int durationSeconds = 5,
    Duration missGracePeriod = const Duration(milliseconds: 600),
    this.onCountdownComplete,
    this.onStatusChanged,
  })  : _durationSeconds = durationSeconds,
        _missGracePeriod = missGracePeriod,
        _secondsRemaining = durationSeconds;

  /// Total countdown duration in seconds (defaults to 5).
  int _durationSeconds;
  int get durationSeconds => _durationSeconds;

  /// How long a face can briefly disappear before resetting the countdown.
  Duration _missGracePeriod;
  Duration get missGracePeriod => _missGracePeriod;

  /// Invoked once when the countdown reaches 0.
  final VoidCallback? onCountdownComplete;

  /// Optional observer invoked whenever [status] transitions.
  final void Function(BoothStatus previous, BoothStatus next)? onStatusChanged;

  BoothStatus _status = BoothStatus.waitingForFace;
  int _secondsRemaining;
  Timer? _tickTimer;
  DateTime? _lastFaceSeenAt;

  BoothStatus get status => _status;
  int get secondsRemaining => _secondsRemaining;
  bool get isCountingDown => _status == BoothStatus.countingDown;
  bool get isPaused => _status == BoothStatus.paused;

  /// Updates timing parameters from Admin settings without recreating the controller.
  void updateConfig({
    int? durationSeconds,
    Duration? missGracePeriod,
  }) {
    var changed = false;
    if (durationSeconds != null && durationSeconds != _durationSeconds) {
      _durationSeconds = durationSeconds.clamp(1, 15);
      if (_status == BoothStatus.waitingForFace || _status == BoothStatus.paused) {
        _secondsRemaining = _durationSeconds;
      }
      changed = true;
    }
    if (missGracePeriod != null && missGracePeriod != _missGracePeriod) {
      _missGracePeriod = missGracePeriod;
      changed = true;
    }
    if (changed) {
      notifyListeners();
    }
  }

  void _setStatus(BoothStatus next) {
    final previous = _status;
    if (previous == next) return;
    _status = next;
    onStatusChanged?.call(previous, next);
  }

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
      if (lastSeen == null || currentTime.difference(lastSeen) >= _missGracePeriod) {
        _resetToWaiting();
      }
    }
  }

  void _startCountdown() {
    _tickTimer?.cancel();
    _setStatus(BoothStatus.countingDown);
    _secondsRemaining = _durationSeconds;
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
        _setStatus(BoothStatus.capturing);
        timer.cancel();
        notifyListeners();
        onCountdownComplete?.call();
      }
    });
  }

  void _resetToWaiting() {
    _tickTimer?.cancel();
    _tickTimer = null;
    _setStatus(BoothStatus.waitingForFace);
    _secondsRemaining = _durationSeconds;
    notifyListeners();
  }

  /// Marks the controller as actively capturing (used for manual capture too).
  void beginManualCapture() {
    _tickTimer?.cancel();
    _tickTimer = null;
    _setStatus(BoothStatus.capturing);
    notifyListeners();
  }

  /// Toggles auto-capture pause state.
  void togglePause() {
    if (_status == BoothStatus.capturing) return;

    if (_status == BoothStatus.paused) {
      _setStatus(BoothStatus.waitingForFace);
      _secondsRemaining = _durationSeconds;
    } else {
      _tickTimer?.cancel();
      _tickTimer = null;
      _setStatus(BoothStatus.paused);
      _secondsRemaining = _durationSeconds;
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
