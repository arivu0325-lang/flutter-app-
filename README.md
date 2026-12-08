# Face Print Booth

Cross-platform Flutter photo booth application supporting **Android, iOS/iPadOS, macOS, and Windows**.

## What It Does

1. Opens a live camera preview and runs offline on-device face detection (`face_detection_tflite`).
2. When a face is detected, starts a **5-second countdown** (resets if the person leaves the frame for more than 600 ms).
3. Automatically captures a high-resolution photo when the countdown reaches `0`.
4. Opens a **Photo Preview** screen with **Paper size** selection (`4 x 6 in`, `5 x 7 in`, `A4`, `US Letter`), **Print Photo**, and **Retake** buttons (`printing` + `pdf`).

## Project Structure

- `lib/main.dart` — App entry point and Material 3 theme
- `lib/screens/booth_screen.dart` — Live camera stream, face detection, and 5s countdown UI
- `lib/screens/preview_screen.dart` — Captured photo preview, paper size selector, Print & Retake actions
- `lib/services/countdown_controller.dart` — 5-second countdown state machine with brief-miss grace period
- `lib/services/photo_printer.dart` — PDF generation and cross-platform print dialog integration
- `lib/widgets/face_overlay_painter.dart` — Corner-bracket face overlay painter
- `test/` — Unit tests for `CountdownController` and `PhotoPrinter`

## Platform Prerequisites

- **Windows builds (on this PC):**
  1. Enable **Windows Developer Mode** (`start ms-settings:developers` in PowerShell/Run) for Flutter plugin symlink support.
  2. Install **Visual Studio 2022** (or Visual Studio Build Tools) with the **Desktop development with C++** workload (includes CMake and MSVC needed by Flutter Windows plugins and `dartcv4`).
- **Android builds:** Android Studio + Android SDK (run `flutter doctor --android-licenses`).
- **iOS / iPadOS & macOS builds:** macOS with Xcode (iOS deployment target `15.0+`, configured via `hooks.user_defines.dartcv4.ios.deployment_target` in `pubspec.yaml`; camera and print entitlements are configured in `macos/Runner/*.entitlements`).

## Running the App

```bash
flutter pub get
flutter run -d windows   # or android / ios / macos
```
