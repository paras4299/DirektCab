import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'models.dart';

enum VoiceState { connected, weak, failed }

/// The sound of one call. [Calls] decides when to ring and when to stop.
abstract class Voice {
  void Function(VoiceState state)? onState;
  void Function(List<Json> data)? onSend;
  Future<void> open({required bool caller, required List<Json> ice});
  Future<void> receive(Json data);
  Future<void> restart();
  Future<void> mute(bool on);
  Future<void> speaker(bool on);
  Future<void> close();
}

/// Voice from phone to phone with WebRTC, always encrypted.
class PhoneVoice extends Voice {
  RTCPeerConnection? _pc;
  MediaStream? _mic;
  RTCVideoRenderer? _out; // a browser needs an element that plays the sound
  final _early = <RTCIceCandidate>[], _batch = <Json>[];
  Timer? _flush;
  bool _caller = false, _remote = false, _closed = false;

  @override
  Future<void> open({required bool caller, required List<Json> ice}) async {
    _caller = caller;
    final mic = await navigator.mediaDevices.getUserMedia({
      'audio': {'echoCancellation': true, 'noiseSuppression': true, 'autoGainControl': true},
      'video': false,
    });
    if (_closed) return _drop(mic);
    _mic = mic;
    final pc = await createPeerConnection({'iceServers': ice, 'sdpSemantics': 'unified-plan', 'bundlePolicy': 'max-bundle'});
    if (_closed) return pc.close();
    _pc = pc;
    pc.onIceCandidate = (c) {
      if (c.candidate?.isNotEmpty == true) _send({'candidate': c.candidate, 'mid': c.sdpMid, 'line': c.sdpMLineIndex});
    };
    pc.onConnectionState = (s) {
      if (_closed) return;
      switch (s) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          onState?.call(VoiceState.connected);
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          onState?.call(VoiceState.weak);
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          onState?.call(VoiceState.failed);
        default:
      }
    };
    if (kIsWeb) {
      pc.onTrack = (e) async {
        final out = _out ??= RTCVideoRenderer();
        await out.initialize();
        if (!_closed && e.streams.isNotEmpty) out.srcObject = e.streams.first;
      };
    }
    for (final t in mic.getAudioTracks()) {
      await pc.addTrack(t, mic);
    }
    if (caller) await _offer({});
  }

  Future<void> _offer(Map<String, dynamic> options) async {
    final o = await _pc!.createOffer(options);
    await _pc!.setLocalDescription(o);
    _send({'sdp': o.sdp, 'type': 'offer'}, now: true);
  }

  // Many small messages leave together, so a slow network is not kept busy.
  void _send(Json x, {bool now = false}) {
    _batch.add(x);
    _flush?.cancel();
    _flush = Timer(Duration(milliseconds: now ? 0 : 120), () {
      final l = [..._batch];
      _batch.clear();
      if (!_closed && l.isNotEmpty) onSend?.call(l);
    });
  }

  @override
  Future<void> receive(Json x) async {
    final pc = _pc;
    if (pc == null || _closed) return;
    if (x['restart'] == true) return restart();
    if (x['sdp'] != null) {
      await pc.setRemoteDescription(RTCSessionDescription(x['sdp'] as String, x['type'] as String));
      _remote = true;
      for (final c in _early) {
        await pc.addCandidate(c);
      }
      _early.clear();
      if (x['type'] == 'offer') {
        final a = await pc.createAnswer({});
        await pc.setLocalDescription(a);
        _send({'sdp': a.sdp, 'type': 'answer'}, now: true);
      }
    } else if (x['candidate'] != null) {
      final c = RTCIceCandidate(x['candidate'] as String, x['mid'] as String?, (x['line'] as num?)?.toInt());
      _remote ? await pc.addCandidate(c) : _early.add(c);
    }
  }

  /// Finds a new way after the phone changed from Wi-Fi to mobile data or lost the tower.
  @override
  Future<void> restart() async {
    if (_closed || _pc == null) return;
    _caller ? await _offer({'iceRestart': true}) : _send({'restart': true}, now: true);
  }

  @override
  Future<void> mute(bool on) async {
    for (final t in _mic?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
      t.enabled = !on;
    }
  }

  @override
  Future<void> speaker(bool on) async {
    if (!kIsWeb) await Helper.setSpeakerphoneOn(on);
  }

  Future<void> _drop(MediaStream s) async {
    for (final t in s.getTracks()) {
      await t.stop();
    }
    await s.dispose();
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _flush?.cancel();
    final pc = _pc, mic = _mic, out = _out;
    _pc = null;
    _mic = null;
    if (mic != null) await _drop(mic);
    await pc?.close();
    await pc?.dispose();
    if (out != null) {
      out.srcObject = null;
      await out.dispose();
    }
  }
}

/// The preview has nobody at the other end, so it only shows the screens.
class SilentVoice extends Voice {
  @override
  Future<void> open({required bool caller, required List<Json> ice}) async {
    if (!caller) Timer(const Duration(milliseconds: 900), () => onState?.call(VoiceState.connected));
  }

  @override
  Future<void> receive(Json data) async => onState?.call(VoiceState.connected);
  @override
  Future<void> restart() async {}
  @override
  Future<void> mute(bool on) async {}
  @override
  Future<void> speaker(bool on) async {}
  @override
  Future<void> close() async {}
}
