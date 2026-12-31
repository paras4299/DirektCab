import 'dart:async';

import 'package:flutter/widgets.dart';

import 'app_state.dart';
import 'backend.dart';
import 'call_device_io.dart' if (dart.library.js_interop) 'call_device_web.dart';
import 'models.dart';
import 'voice.dart';

enum CallStage { idle, calling, incoming, connecting, active, over }

/// One call at a time, from ringing to the end.
class Calls extends ChangeNotifier {
  Calls(this.app) {
    _device.listen(_opened);
  }
  final AppState app;
  final _device = CallDevice();
  CallStage stage = CallStage.idle;
  String? id, photo;
  String name = '', about = '', note = '';
  bool rang = false, muted = false, speaker = false, weak = false;

  /// The big call screen is open. During a call people can go back to the app and return.
  bool open = false;
  DateTime? since;
  Voice? _voice;
  int _run = 0, _after = 0;
  bool _ready = false, _pulling = false, _pullAgain = false;
  Timer? _poll, _limit, _repair, _lost, _close;

  bool get busy => stage != CallStage.idle && stage != CallStage.over;
  bool get _visible => WidgetsBinding.instance.lifecycleState == null || WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  Backend get _api => app.backend;
  bool _old(int run) => run != _run;

  void _set(CallStage s) {
    stage = s;
    notifyListeners();
  }

  void show(bool on) {
    open = on;
    notifyListeners();
  }

  void _reset() {
    _close?.cancel();
    id = photo = null;
    name = about = note = '';
    rang = muted = speaker = weak = false;
    since = null;
    _after = 0;
  }

  /* ---------- calling somebody ---------- */
  /// [who] is {'driverId': …}, {'customerId': …} or {'callId': …} to call back.
  Future<void> start(Json who, {required String name, String? photo}) async {
    if (busy) return show(true);
    _reset();
    final run = ++_run;
    this.name = name;
    this.photo = photo;
    open = true;
    _set(CallStage.calling);
    if (!_api.preview && !await _device.permit()) {
      if (!_old(run)) _finish('Allow the microphone for DirektCab in the phone settings, then call again.', stay: true);
      return;
    }
    if (_old(run)) return;
    try {
      final r = obj(await _api.call('call.start', who));
      if (_old(run)) {
        unawaited(_quiet('call.end', {'id': r['id']})); // hung up before the server answered
        return;
      }
      _fill(r);
      if (r['status'] == 'busy') {
        unawaited(_device.tone('busy'));
        return _finish('${_first()} is on another call', stay: true, tone: true);
      }
      unawaited(_device.tone('back'));
      _limit = Timer(const Duration(seconds: 42), () => unawaited(_end('No answer', timeout: true)));
      _watch(3);
      await _speak(run, r, caller: true);
    } on ApiError catch (e) {
      if (!_old(run)) _finish(e.message, stay: true);
    }
  }

  String _first() => name.split(' ').first;
  void _fill(Json r) {
    final p = obj(r['peer']);
    id = r['id'] as String;
    name = p['name'] as String;
    photo = p['photo'] as String?;
    about = p['about'] as String? ?? '';
    notifyListeners();
  }

  /* ---------- being called ---------- */
  Future<void> _ring(String callId, {bool answer = false}) async {
    if (busy) {
      if (id == callId && answer && stage == CallStage.incoming) await accept();
      return;
    }
    final run = ++_run;
    try {
      final r = obj(await _api.call('call.get', {'id': callId}));
      if (_old(run)) return;
      if (r['status'] != 'ringing' || r['incoming'] != true) {
        unawaited(_device.clear(callId));
        return;
      }
      _reset();
      _fill(r);
      open = true;
      _set(CallStage.incoming);
      unawaited(_quiet('call.rang', {'id': callId}));
      _watch(3);
      if (answer) return await accept();
      _visible ? unawaited(_device.tone('ring')) : unawaited(_device.away(callId, name));
    } on ApiError {
      // The next look at the server finds it again.
    }
  }

  void _opened(String callId, bool answer) => unawaited(_ring(callId, answer: answer));

  /// Looks for a call that began while the app was closed.
  Future<void> look() async {
    if (!_api.signedIn) return;
    final p = await _device.pending();
    if (p != null) return _ring(p['id'] as String, answer: p['answer'] == true);
    if (stage == CallStage.incoming) unawaited(_device.tone('ring'));
    if (busy) return unawaited(_pull());
    try {
      final r = obj(await _api.call('call.current'))['call'];
      if (r != null) await _ring(obj(r)['id'] as String);
    } on ApiError {
      // No internet right now.
    }
  }

  Future<void> accept() async {
    if (stage != CallStage.incoming) return;
    final run = _run, call = id!;
    unawaited(_device.tone(null));
    unawaited(_device.clear(call));
    open = true;
    _set(CallStage.connecting);
    if (!_api.preview && !await _device.permit()) {
      unawaited(_quiet('call.end', {'id': call}));
      if (!_old(run)) _finish('Allow the microphone for DirektCab in the phone settings, then call back.', stay: true);
      return;
    }
    if (_old(run)) return;
    try {
      final r = obj(await _api.call('call.accept', {'id': call}));
      if (_old(run)) return;
      _connectBy();
      await _speak(run, r, caller: false);
    } on ApiError catch (e) {
      if (!_old(run)) _finish(e.message);
    }
  }

  /* ---------- the voice ---------- */
  Future<void> _speak(int run, Json r, {required bool caller}) async {
    final v = _voice = _api.preview ? SilentVoice() : PhoneVoice(), call = id!;
    v.onSend = (l) => unawaited(_deliver(run, call, l));
    v.onState = (s) {
      if (!_old(run)) _voiceState(s);
    };
    try {
      await v.open(caller: caller, ice: listOf(r['ice'], (j) => j));
    } catch (e) {
      debugPrint('Call could not open: $e');
      if (!_old(run)) await _end('The microphone could not start. Close other apps that use it, and try again.', stay: true);
      return;
    }
    if (_old(run)) return;
    _ready = true;
    await v.speaker(speaker);
    await _pull();
  }

  // Lost details would break the call, so they are sent again until the server has them.
  Future<void> _deliver(int run, String call, List<Json> l) async {
    for (var n = 0; n < 6 && !_old(run); n++) {
      try {
        await _api.call('call.signal', {'id': call, 'data': l});
        return;
      } on ApiError catch (e) {
        if (!e.offline && e.status < 500) return;
        await Future<void>.delayed(Duration(milliseconds: 500 * (n + 1)));
      }
    }
  }

  void _voiceState(VoiceState s) {
    if (s == VoiceState.connected) {
      _limit?.cancel();
      _repair?.cancel();
      _lost?.cancel();
      _lost = null;
      weak = false;
      if (stage != CallStage.active) {
        since = DateTime.now();
        unawaited(_device.tone(null));
        unawaited(_device.talking(name));
        unawaited(_device.ear(!speaker));
        _watch(10);
      }
      return _set(CallStage.active);
    }
    if (stage != CallStage.active) {
      if (s == VoiceState.failed) unawaited(_voice?.restart());
      return;
    }
    weak = true;
    _lost ??= Timer(const Duration(seconds: 35), () => unawaited(_end('The connection was lost', stay: true)));
    if (_repair?.isActive != true) {
      unawaited(Future<void>.delayed(const Duration(seconds: 2), () => weak ? _voice?.restart() : null));
      _repair = Timer.periodic(const Duration(seconds: 9), (_) => unawaited(_voice?.restart()));
    }
    notifyListeners();
  }

  void _connectBy() {
    _limit?.cancel();
    _limit = Timer(const Duration(seconds: 30), () => unawaited(_end('The call could not connect. Check the internet, or use a phone call.', stay: true)));
  }

  /* ---------- news from the server ---------- */
  void event(Json e) {
    if (e['incoming'] == true && e['status'] == 'ringing') {
      unawaited(_ring(e['id'] as String));
    } else if (e['id'] == id && busy) {
      unawaited(_pull());
    }
  }

  void _watch(int seconds) {
    _poll?.cancel();
    _poll = Timer.periodic(Duration(seconds: seconds), (_) => unawaited(_pull()));
  }

  Future<void> _pull() async {
    final call = id, run = _run;
    if (call == null || !busy) return;
    if (_pulling) {
      _pullAgain = true;
      return;
    }
    _pulling = true;
    try {
      final r = obj(await _api.call('call.signals', {'id': call, 'after': _after}));
      if (_old(run)) return;
      final status = r['status'] as String;
      if (r['rang'] == true && !rang) {
        rang = true;
        notifyListeners();
      }
      if (status != 'ringing' && status != 'active') {
        final was = stage;
        return _finish(switch (status) {
          'declined' => '${_first()} cannot talk right now',
          'missed' => was == CallStage.incoming ? 'Missed call' : 'No answer',
          'cancelled' => 'Missed call',
          _ => 'Call ended',
        });
      }
      if (status == 'active' && stage == CallStage.incoming) return _finish('Answered on another phone');
      if (status == 'active' && stage == CallStage.calling) {
        unawaited(_device.tone(null));
        _connectBy();
        _set(CallStage.connecting);
      }
      if (!_ready || stage == CallStage.incoming) return;
      for (final x in listOf(r['list'], (j) => j)) {
        await _voice?.receive(x);
        if (_old(run)) return;
        _after = (x['id'] as num).toInt();
      }
      if (_api.preview && stage == CallStage.connecting) await _voice?.receive(const {});
    } on ApiError catch (e) {
      if (!_old(run) && e.status == 404) _finish('Call ended');
    } catch (e) {
      debugPrint('Call message was not used: $e');
    } finally {
      _pulling = false;
      if (_pullAgain) {
        _pullAgain = false;
        unawaited(_pull());
      }
    }
  }

  /* ---------- buttons ---------- */
  void toggleMute() {
    muted = !muted;
    unawaited(_voice?.mute(muted));
    notifyListeners();
  }

  void toggleSpeaker() {
    speaker = !speaker;
    unawaited(_voice?.speaker(speaker));
    unawaited(_device.ear(!speaker));
    notifyListeners();
  }

  /// The red button.
  Future<void> hangUp() async {
    if (stage == CallStage.over) return dismiss();
    if (busy) await _end(stage == CallStage.active ? 'Call ended' : '');
  }

  Future<void> _end(String why, {bool timeout = false, bool stay = false}) async {
    final call = id;
    _finish(why, stay: stay);
    if (call != null) await _quiet('call.end', {'id': call, if (timeout) 'timeout': true});
  }

  Future<void> _quiet(String action, Json body) async {
    try {
      await _api.call(action, body);
    } on ApiError {
      // The server ends forgotten calls by itself.
    }
  }

  void _finish(String why, {bool stay = false, bool tone = false}) {
    _run++;
    for (final t in [_poll, _limit, _repair, _lost]) {
      t?.cancel();
    }
    _lost = null;
    if (!tone) unawaited(_device.tone(null));
    unawaited(_device.talking(null));
    unawaited(_device.ear(false));
    if (id != null) unawaited(_device.clear(id!));
    unawaited(_voice?.close());
    _voice = null;
    _ready = weak = false;
    note = why;
    _set(CallStage.over);
    app.touch();
    _close?.cancel();
    if (why.isEmpty) return dismiss();
    _close = Timer(Duration(milliseconds: stay ? 6000 : 1600), dismiss);
  }

  void dismiss() {
    _close?.cancel();
    if (stage != CallStage.over) return;
    unawaited(_device.tone(null));
    open = false;
    _reset();
    _set(CallStage.idle);
  }

  @override
  void dispose() {
    _run++;
    for (final t in [_poll, _limit, _repair, _lost, _close]) {
      t?.cancel();
    }
    unawaited(_voice?.close());
    unawaited(_device.tone(null));
    super.dispose();
  }
}
