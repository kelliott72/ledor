import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'screen_awake_provider.dart';

/// Gives a screen a self-releasing wakelock hold.
///
/// The whole point of this mixin is the capture in [initState]:
/// `ConsumerStatefulElement.unmount` marks `ref` disposed *before*
/// `State.dispose` runs, so `ref.read(...)` from `dispose()` throws
/// "Cannot use ref after the widget was disposed". A hold released that way
/// never actually gets released — the screen then stays awake for the rest
/// of the app's life. Holding the controller instance instead sidesteps it;
/// `screenAwakeProvider` is a root, non-`autoDispose` provider, so the
/// instance is stable for the lifetime of the app.
mixin ScreenAwakeHold<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  late final ScreenAwakeController _screenAwake;
  bool _screenAwakeReleased = false;

  @override
  void initState() {
    super.initState();
    _screenAwake = ref.read(screenAwakeProvider);
  }

  /// Takes ([active] true) or drops this screen's hold. Safe to call from
  /// build-phase callbacks — the controller is off the provider graph, so
  /// nothing here counts as mutating a provider mid-build.
  void setScreenAwake(bool active) {
    if (_screenAwakeReleased) return;
    _screenAwake.setHold(this, active);
  }

  @override
  void dispose() {
    _screenAwakeReleased = true;
    _screenAwake.setHold(this, false);
    super.dispose();
  }
}
