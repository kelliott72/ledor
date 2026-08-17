import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../utils/platform_capabilities.dart';
import 'screen_awake_backend.dart';

final screenAwakeBackendProvider = Provider<ScreenAwakeBackend>((ref) {
  if (!PlatformCapabilities.supportsWakelock) {
    return const NoopScreenAwakeBackend();
  }
  return const WakelockScreenAwakeBackend();
});

/// App-global holder of the "keep the screen on" request.
///
/// Deliberately NOT `autoDispose`: the reader is an inline widget in the
/// tablet master-detail layout, so switching books tears down one reader and
/// builds another. This has to outlive that.
///
/// Exposes a plain controller rather than a `StateNotifier`. Holds are taken
/// and dropped from `initState` / `dispose` / lifecycle callbacks — all of
/// which run inside the build phase, where Riverpod forbids mutating provider
/// state. Keeping the hold count off the provider graph means callers don't
/// have to defer every call through a microtask.
final screenAwakeProvider = Provider<ScreenAwakeController>((ref) {
  final controller = ScreenAwakeController(ref.watch(screenAwakeBackendProvider));
  ref.onDispose(controller.dispose);
  return controller;
});

/// Reference-counted wakelock.
///
/// Callers register a hold under an identity token and the screen stays on
/// while at least one hold is active. The ref count is what makes the
/// master-detail book switch safe: Flutter mounts the replacement reader
/// (which adds its hold) *before* disposing the outgoing one (which drops
/// its hold), so a plain enable/disable pair would leave the wakelock off.
class ScreenAwakeController {
  ScreenAwakeController(this._backend);

  final ScreenAwakeBackend _backend;
  final Set<Object> _holders = Set<Object>.identity();

  bool _enabled = false;
  bool _disposed = false;

  /// True while [_drain] is awaiting the platform. Keeps concurrent toggles
  /// from racing each other into the plugin out of order.
  bool _applying = false;

  /// Whether the screen is currently being held awake.
  bool get isEnabled => _enabled;

  /// Adds or removes [token]'s hold. Idempotent per token.
  void setHold(Object token, bool active) {
    if (_disposed) return;
    final changed = active ? _holders.add(token) : _holders.remove(token);
    if (!changed) return;

    final desired = _holders.isNotEmpty;
    if (desired == _enabled) return;
    _enabled = desired;
    unawaited(_drain());
  }

  /// Pushes [_enabled] to the platform, re-checking after every await so the
  /// last request wins instead of an older one landing on top.
  Future<void> _drain() async {
    if (_applying) return;
    _applying = true;
    try {
      while (!_disposed) {
        final target = _enabled;
        try {
          await _backend.setEnabled(target);
        } catch (_) {
          // A backend that can't honour the request must not poison the
          // loop — the next toggle still gets a shot at the platform.
        }
        if (_disposed || _enabled == target) break;
      }
    } finally {
      _applying = false;
    }
  }

  void dispose() {
    _disposed = true;
    _holders.clear();
    if (_enabled) {
      _enabled = false;
      unawaited(_backend.setEnabled(false).catchError((Object _) {}));
    }
  }
}
