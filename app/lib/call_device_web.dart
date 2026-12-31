import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'models.dart';

/// Tones for the browser. India's ringing tone is 400 Hz: two short tones, then a pause.
class CallDevice {
  web.AudioContext? _ctx;
  Timer? _again;

  void listen(void Function(String id, bool answer) open) {}
  Future<Json?> pending() async => null;

  Future<bool> permit() async {
    try {
      final s = await web.window.navigator.mediaDevices.getUserMedia(web.MediaStreamConstraints(audio: true.toJS)).toDart;
      for (final t in s.getTracks().toDart) {
        t.stop();
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  void _beep(double hz, double at, double length, double loud) {
    final c = _ctx!, o = c.createOscillator(), g = c.createGain(), t = c.currentTime + at;
    o.frequency.value = hz;
    g.gain.setValueAtTime(0, t);
    g.gain.linearRampToValueAtTime(loud, t + .02);
    g.gain.setValueAtTime(loud, t + length - .03);
    g.gain.linearRampToValueAtTime(0, t + length);
    o.connect(g);
    g.connect(c.destination);
    o.start(t);
    o.stop(t + length);
  }

  Future<void> tone(String? kind) async {
    _again?.cancel();
    final old = _ctx;
    _ctx = null;
    if (old != null) unawaited(old.close().toDart.then((_) {}, onError: (Object _) {}));
    if (kind == null) return;
    try {
      _ctx = web.AudioContext();
      unawaited(_ctx!.resume().toDart.then((_) {}, onError: (Object _) {}));
      void once() {
        if (kind == 'ring') {
          for (final (i, hz) in [784.0, 988.0, 1175.0, 988.0].indexed) {
            _beep(hz, i * .18, .16, .12);
          }
        } else if (kind == 'back') {
          _beep(400, 0, .4, .07);
          _beep(400, .6, .4, .07);
        } else {
          for (var i = 0; i < 3; i++) {
            _beep(400, i * .75, .37, .07);
          }
        }
      }

      once();
      if (kind != 'busy') _again = Timer.periodic(Duration(milliseconds: kind == 'ring' ? 1600 : 3000), (_) => once());
    } catch (_) {
      // Without sound the call screen still shows.
    }
  }

  Future<void> away(String id, String name) async {}
  Future<void> clear(String id) async {}
  Future<void> talking(String? name) async {}
  Future<void> ear(bool on) async {}
}
