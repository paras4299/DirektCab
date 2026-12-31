import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'app_state.dart';
import 'config.dart';
import 'models.dart';

// The token API is the one that works without extra setup in the Android and iOS projects.
// ignore_for_file: deprecated_member_use

/// Messages that arrive when the app is closed. Off until the Firebase settings are filled in.
class Push {
  Push(this.app);
  final AppState app;
  String? token;
  bool _ready = false;
  static bool get configured => Config.firebaseKey.isNotEmpty && Config.firebaseAppId.isNotEmpty;

  Future<void> start() async {
    if (!configured || app.backend.preview) return;
    try {
      if (!_ready) {
        await Firebase.initializeApp(
          options: const FirebaseOptions(apiKey: Config.firebaseKey, appId: Config.firebaseAppId, messagingSenderId: Config.firebaseSender, projectId: Config.firebaseProject),
        );
      }
      final m = FirebaseMessaging.instance;
      await m.requestPermission();
      token = await m.getToken();
      if (token != null) await _send(token!);
      if (_ready) return;
      _ready = true;
      m.onTokenRefresh.listen((t) {
        token = t;
        unawaited(_send(t));
      });
      FirebaseMessaging.onMessageOpenedApp.listen(_open);
      final first = await m.getInitialMessage();
      if (first != null) _open(first);
    } catch (e) {
      debugPrint('Push is not available: $e');
    }
  }

  Future<void> _send(String t) async {
    if (app.backend.signedIn) await app.backend.call('push.register', {'token': t, 'platform': defaultTargetPlatform.name});
  }

  void _open(RemoteMessage m) {
    final link = m.data['link'];
    if (link is! String) return;
    final j = obj(jsonDecode(link));
    if (j.isNotEmpty) app.openLink?.call(j);
  }
}
