import 'package:face_print_booth/services/countdown_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CountdownController', () {
    test('starts at waitingForFace with 5 seconds remaining', () {
      final controller = CountdownController();
      addTearDown(controller.dispose);

      expect(controller.status, BoothStatus.waitingForFace);
      expect(controller.secondsRemaining, 5);
    });

    test('counts down 5 seconds and triggers completion callback', () async {
      var completed = 0;
      final controller = CountdownController(
        durationSeconds: 2,
        onCountdownComplete: () => completed += 1,
      );
      addTearDown(controller.dispose);

      controller.onFaceDetectionResult(true);
      expect(controller.status, BoothStatus.countingDown);
      expect(controller.secondsRemaining, 2);

      await Future<void>.delayed(const Duration(milliseconds: 2300));
      expect(completed, 1);
      expect(controller.status, BoothStatus.capturing);
      expect(controller.secondsRemaining, 0);
    });

    test('ignores brief missed frame inside grace period, resets after grace period', () {
      final controller = CountdownController(
        durationSeconds: 5,
        missGracePeriod: const Duration(milliseconds: 500),
      );
      addTearDown(controller.dispose);

      final t0 = DateTime(2026, 1, 1, 12, 0, 0);
      controller.onFaceDetectionResult(true, now: t0);
      expect(controller.status, BoothStatus.countingDown);

      // Missing frame 200ms later stays in countingDown
      controller.onFaceDetectionResult(
        false,
        now: t0.add(const Duration(milliseconds: 200)),
      );
      expect(controller.status, BoothStatus.countingDown);

      // Missing frame 600ms later resets to waitingForFace
      controller.onFaceDetectionResult(
        false,
        now: t0.add(const Duration(milliseconds: 600)),
      );
      expect(controller.status, BoothStatus.waitingForFace);
      expect(controller.secondsRemaining, 5);
    });

    test('togglePause pauses and resumes cleanly', () {
      final controller = CountdownController();
      addTearDown(controller.dispose);

      controller.togglePause();
      expect(controller.isPaused, isTrue);
      expect(controller.status, BoothStatus.paused);

      // Face results are ignored while paused
      controller.onFaceDetectionResult(true);
      expect(controller.status, BoothStatus.paused);

      controller.togglePause();
      expect(controller.isPaused, isFalse);
      expect(controller.status, BoothStatus.waitingForFace);
    });

    test('updateConfig updates countdown duration and grace period live', () {
      final controller = CountdownController();
      addTearDown(controller.dispose);

      controller.updateConfig(
        durationSeconds: 3,
        missGracePeriod: const Duration(milliseconds: 900),
      );

      expect(controller.durationSeconds, 3);
      expect(controller.secondsRemaining, 3);
      expect(controller.missGracePeriod, const Duration(milliseconds: 900));
    });
  });
}
