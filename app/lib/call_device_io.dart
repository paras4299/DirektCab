import 'dart:async';

import 'package:flutter/services.dart';

import 'models.dart';

/// Ringing, permissions and the call notification. The Android part is in CallKit.kt.
class CallDevice {
  static const _ch = MethodChannel('direktcab/call');
  Timer? _shake;

  Future<T?> _do<T>(String m, [Object? a]) async {
    try {
      return await _ch.invokeMethod<T>(m, a);
    } on MissingPluginException {
      return null; // iPhone: the system asks for the microphone by itself
    } on PlatformException {
      return null;
    }
  }

  /// [open] gets the call that was answered or tapped in a notification.
  void listen(void Function(String id, bool answer) open) => _ch.setMethodCallHandler((c) async {
    if (c.method == 'open') {
      final a = c.arguments as Map;
      open(a['id'] as String, a['answer'] == true);
    }
  });

  Future<Json?> pending() async {
    final a = await _do<Map<Object?, Object?>>('pending');
    return a?.cast<String, dynamic>();
  }

  Future<bool> permit() async => await _do<bool>('permit') ?? true;

  /// 'ring' for an incoming call, 'back' while the other phone rings, 'busy', or null for silence.
  Future<void> tone(String? kind) async {
    _shake?.cancel();
    if (await _do<bool>('tone', kind) == null && kind == 'ring') {
      _shake = Timer.periodic(const Duration(milliseconds: 1400), (_) => HapticFeedback.vibrate());
    }
  }

  /// Rings with a notification, because the app is not on the screen.
  Future<void> away(String id, String name) => _do<bool>('away', {'id': id, 'name': name});
  Future<void> clear(String id) => _do<bool>('clear', id);

  /// Keeps the microphone working when the driver opens the map or the screen turns off.
  Future<void> talking(String? name) => _do<bool>('talking', name);
  Future<void> ear(bool on) => _do<bool>('ear', on);
}
