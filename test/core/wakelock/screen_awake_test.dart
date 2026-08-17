import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ledor/core/wakelock/screen_awake_backend.dart';
import 'package:ledor/core/wakelock/screen_awake_provider.dart';

class _FakeScreenAwakeBackend implements ScreenAwakeBackend {
  final List<bool> calls = [];
  bool shouldThrow = false;

  @override
  Future<void> setEnabled(bool enabled) async {
    calls.add(enabled);
    if (shouldThrow) throw StateError('no screensaver service');
  }
}

/// Distinct identity tokens, standing in for two `State` instances.
class _Token {
  const _Token(this.name);
  final String name;
}

void main() {
  late _FakeScreenAwakeBackend backend;

  ProviderContainer makeContainer() {
    final container = ProviderContainer(
      overrides: [screenAwakeBackendProvider.overrideWithValue(backend)],
    );
    addTearDown(container.dispose);
    return container;
  }

  setUp(() => backend = _FakeScreenAwakeBackend());

  test('starts released', () {
    final controller = makeContainer().read(screenAwakeProvider);

    expect(controller.isEnabled, isFalse);
    expect(backend.calls, isEmpty);
  });

  test('a hold enables, releasing it disables', () async {
    final controller = makeContainer().read(screenAwakeProvider);
    const token = _Token('reader');

    controller.setHold(token, true);
    expect(controller.isEnabled, isTrue);

    controller.setHold(token, false);
    expect(controller.isEnabled, isFalse);

    await pumpEventQueue();
    expect(backend.calls, [true, false]);
  });

  test(
    'stays enabled when a second holder is added before the first releases',
    () async {
      // The master-detail book switch: Flutter mounts the replacement reader
      // (adding its hold) before disposing the outgoing one (dropping its
      // hold). Without ref-counting the screen would go back to sleep.
      final controller = makeContainer().read(screenAwakeProvider);
      const outgoing = _Token('book-a');
      const incoming = _Token('book-b');

      controller.setHold(outgoing, true);
      controller.setHold(incoming, true);
      controller.setHold(outgoing, false);

      expect(controller.isEnabled, isTrue);

      await pumpEventQueue();
      expect(backend.calls, [true], reason: 'no redundant re-toggle');

      controller.setHold(incoming, false);
      expect(controller.isEnabled, isFalse);
    },
  );

  test('redundant toggles do not reach the backend', () async {
    final controller = makeContainer().read(screenAwakeProvider);
    const token = _Token('reader');

    controller.setHold(token, true);
    controller.setHold(token, true);
    controller.setHold(token, true);
    await pumpEventQueue();

    expect(backend.calls, [true]);

    // Releasing a token that never held anything is a no-op too.
    controller.setHold(const _Token('other'), false);
    await pumpEventQueue();

    expect(backend.calls, [true]);
  });

  test('rapid flips settle on the last requested value', () async {
    final controller = makeContainer().read(screenAwakeProvider);
    const token = _Token('reader');

    controller.setHold(token, true);
    controller.setHold(token, false);
    controller.setHold(token, true);
    await pumpEventQueue();

    expect(controller.isEnabled, isTrue);
    expect(backend.calls.last, isTrue);
  });

  test('a throwing backend does not break later toggles', () async {
    final controller = makeContainer().read(screenAwakeProvider);
    backend.shouldThrow = true;
    const token = _Token('reader');

    controller.setHold(token, true);
    await pumpEventQueue();
    backend.shouldThrow = false;

    controller.setHold(token, false);
    await pumpEventQueue();

    expect(backend.calls, [true, false]);
    expect(controller.isEnabled, isFalse);
  });

  test('disposing the container while held releases the wakelock', () async {
    final container = ProviderContainer(
      overrides: [screenAwakeBackendProvider.overrideWithValue(backend)],
    );
    final controller = container.read(screenAwakeProvider);
    controller.setHold(const _Token('reader'), true);
    await pumpEventQueue();

    container.dispose();
    await pumpEventQueue();

    expect(backend.calls, [true, false]);
    expect(controller.isEnabled, isFalse);
  });

  test('holds taken after disposal are ignored', () async {
    final container = ProviderContainer(
      overrides: [screenAwakeBackendProvider.overrideWithValue(backend)],
    );
    final controller = container.read(screenAwakeProvider);
    container.dispose();

    controller.setHold(const _Token('reader'), true);
    await pumpEventQueue();

    expect(backend.calls, isEmpty);
    expect(controller.isEnabled, isFalse);
  });
}
