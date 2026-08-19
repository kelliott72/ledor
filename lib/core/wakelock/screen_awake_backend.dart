import 'package:flutter/foundation.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Thin abstraction over the platform wakelock, in the same spirit as
/// `TtsBackend`: it exists so the ref-counting in `ScreenAwakeNotifier`
/// can be tested without a native plugin behind it.
abstract class ScreenAwakeBackend {
  /// Requests that the screen stay on ([enabled] true) or be released back
  /// to the system idle timeout ([enabled] false).
  Future<void> setEnabled(bool enabled);
}

/// Real implementation on top of `wakelock_plus`.
///
/// Under the hood this is `FLAG_KEEP_SCREEN_ON` (Android),
/// `isIdleTimerDisabled` (iOS/macOS), `SetThreadExecutionState` (Windows)
/// and an `org.freedesktop.ScreenSaver` D-Bus inhibit (Linux).
class WakelockScreenAwakeBackend implements ScreenAwakeBackend {
  const WakelockScreenAwakeBackend();

  @override
  Future<void> setEnabled(bool enabled) async {
    try {
      await WakelockPlus.toggle(enable: enabled);
    } catch (e) {
      // Swallowed on purpose. On Linux WMs that don't expose
      // org.freedesktop.ScreenSaver the inhibit call fails, and a screen
      // that dims is never a reason to take down the reader.
      debugPrint('[wakelock] toggle($enabled) failed: $e');
    }
  }
}

/// No-op used on platforms without wakelock support (web) and in tests.
class NoopScreenAwakeBackend implements ScreenAwakeBackend {
  const NoopScreenAwakeBackend();

  @override
  Future<void> setEnabled(bool enabled) async {}
}
