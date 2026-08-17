import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ledor/core/wakelock/screen_awake_backend.dart';
import 'package:ledor/core/wakelock/screen_awake_hold.dart';
import 'package:ledor/core/wakelock/screen_awake_provider.dart';

class _FakeBackend implements ScreenAwakeBackend {
  final List<bool> calls = [];

  @override
  Future<void> setEnabled(bool enabled) async => calls.add(enabled);
}

/// Stand-in for `RsvpReaderScreen`: same mixin, same lifecycle wiring
/// (observer + a foreground flag), minus the engine chain.
class _HoldingScreen extends ConsumerStatefulWidget {
  const _HoldingScreen({super.key});

  @override
  ConsumerState<_HoldingScreen> createState() => _HoldingScreenState();
}

class _HoldingScreenState extends ConsumerState<_HoldingScreen>
    with WidgetsBindingObserver, ScreenAwakeHold {
  bool _appResumed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    setScreenAwake(_appResumed);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
    setScreenAwake(_appResumed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

void main() {
  late _FakeBackend backend;

  Widget wrap(Widget child) => ProviderScope(
        overrides: [screenAwakeBackendProvider.overrideWithValue(backend)],
        child: MaterialApp(home: child),
      );

  setUp(() => backend = _FakeBackend());

  testWidgets('popping the route releases the hold', (tester) async {
    // Regression: reading `ref` from dispose() throws ("Cannot use ref after
    // the widget was disposed") because ConsumerStatefulElement unmounts
    // first. The hold leaked and every screen after the reader stayed awake.
    final navigator = GlobalKey<NavigatorState>();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [screenAwakeBackendProvider.overrideWithValue(backend)],
        child: MaterialApp(
          navigatorKey: navigator,
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  fullscreenDialog: true,
                  builder: (_) => const _HoldingScreen(),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(backend.calls, [true]);

    navigator.currentState!.pop();
    await tester.pumpAndSettle();

    expect(backend.calls, [true, false]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('backgrounding releases, resuming re-takes', (tester) async {
    await tester.pumpWidget(wrap(const _HoldingScreen()));
    expect(backend.calls, [true]);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(backend.calls, [true, false]);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(backend.calls, [true, false, true]);
  });

  testWidgets('replacing the screen keeps the hold across the swap',
      (tester) async {
    // The tablet master-detail book switch: the replacement is mounted
    // before the outgoing one is disposed.
    await tester.pumpWidget(wrap(const _HoldingScreen(key: ValueKey('a'))));
    expect(backend.calls, [true]);

    await tester.pumpWidget(wrap(const _HoldingScreen(key: ValueKey('b'))));
    await tester.pumpAndSettle();

    expect(backend.calls, [true], reason: 'screen never dropped the hold');

    await tester.pumpWidget(wrap(const SizedBox()));
    await tester.pumpAndSettle();
    expect(backend.calls, [true, false]);
  });
}
