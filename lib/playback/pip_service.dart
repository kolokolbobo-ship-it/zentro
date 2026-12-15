import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Android system Picture-in-Picture bridge.
///
/// The native side (`MainActivity`) enters PiP on home/backapp-switch when
/// [setEnabled] was called with true for the visible watch page, reports
/// mode changes via [inPip], and forwards PiP remote actions (play/pause,
/// close) through [onToggleAction]/[onCloseAction], which the watch page
/// registers while it is alive.
class PipService {
  PipService._();

  static final PipService instance = PipService._();

  final MethodChannel _channel = const MethodChannel('app.zentro/pip');
  final ValueNotifier<bool> inPip = ValueNotifier<bool>(false);

  bool _enabled = false;
  bool _initialized = false;
  VoidCallback? onToggleAction;
  VoidCallback? onCloseAction;

  void init() {
    if (_initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((MethodCall call) async {
      switch (call.method) {
        case 'pipMode':
          final Object? args = call.arguments;
          inPip.value = args is Map && args['enabled'] == true;
        case 'pipAction':
          final Object? args = call.arguments;
          final String action = args is Map ? '${args['action'] ?? ''}' : '';
          if (action == 'close') {
            onCloseAction?.call();
          } else {
            onToggleAction?.call();
          }
      }
      return null;
    });
  }

  Future<void> setEnabled(bool value) async {
    if (_enabled == value) return;
    _enabled = value;
    try {
      await _channel.invokeMethod<void>('setPipEnabled', value);
    } catch (_) {
      // No native side (desktop): PiP is Android-only.
    }
  }
}
