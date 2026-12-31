import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import 'config.dart';
import 'models.dart';

class ApiError implements Exception {
  const ApiError(this.message, {this.status = 0});
  final String message;
  final int status;
  bool get offline => status == 0;
  bool get loggedOut => status == 401;
  @override
  String toString() => message;
}

/// Everything the app needs from the outside world. The preview uses its own version of this.
abstract class Backend {
  bool get preview => false;
  bool get signedIn;
  Stream<Json> get events;
  Future<void> open();
  Future<Json> config();
  Future<dynamic> call(String name, [Json body = const {}]);
  Future<String> upload(Uint8List bytes);
  Future<Uint8List> file(String id);
  Future<String?> readPrefs();
  Future<void> writePrefs(String text);
  Future<void> signOut({String? pushToken});
  void listen();
  void hush();
  void drive(String? bookingId) {}
}

class ServerBackend extends Backend {
  ServerBackend({String? url}) : base = url ?? Config.apiUrl;
  final String base;
  final _http = http.Client();
  final _store = const FlutterSecureStorage();
  final _events = StreamController<Json>.broadcast();
  final _files = <String, Future<Uint8List>>{};
  String? _token;
  WebSocketChannel? _socket;
  Timer? _again;
  int _tries = 0;
  bool _wanted = false;

  @override
  bool get signedIn => _token != null;
  @override
  Stream<Json> get events => _events.stream;

  @override
  Future<void> open() async {
    try {
      _token = await _store.read(key: 'token');
    } catch (_) {
      await _store.deleteAll(); // the phone's key was reset, for example after a restore
    }
  }

  Map<String, String> get _head => {if (_token != null) 'Authorization': 'Bearer $_token'};

  Future<http.Response> _send(Future<http.Response> Function() f, {int seconds = 25}) async {
    try {
      return await f().timeout(Duration(seconds: seconds));
    } catch (_) {
      throw const ApiError('No internet. Check your connection and try again.');
    }
  }

  dynamic _read(http.Response r) {
    dynamic j;
    try {
      j = jsonDecode(utf8.decode(r.bodyBytes));
    } catch (_) {
      j = null;
    }
    if (r.statusCode == 200 && j != null) return j;
    throw ApiError((j is Map ? j['error'] as String? : null) ?? 'Something went wrong. Please try again.', status: r.statusCode == 200 ? 500 : r.statusCode);
  }

  @override
  Future<Json> config() async => obj(_read(await _send(() => _http.get(Uri.parse('$base/config')), seconds: 12)));

  @override
  Future<dynamic> call(String name, [Json body = const {}]) async {
    final r = _read(await _send(() => _http.post(Uri.parse('$base/api/$name'), headers: {'Content-Type': 'application/json', ..._head}, body: jsonEncode(body))));
    if (r is Map && r['token'] is String) {
      _token = r['token'] as String;
      await _store.write(key: 'token', value: _token);
    }
    return r;
  }

  @override
  Future<String> upload(Uint8List bytes) async => _read(await _send(() => _http.post(Uri.parse('$base/upload'), headers: {'Content-Type': 'application/octet-stream', ..._head}, body: bytes), seconds: 90))['file'] as String;

  @override
  Future<Uint8List> file(String id) => _files[id] ??= () async {
    try {
      final r = await _send(() => _http.get(Uri.parse('$base/file/$id'), headers: _head), seconds: 60);
      if (r.statusCode != 200) throw ApiError('This file could not be opened.', status: r.statusCode);
      return r.bodyBytes;
    } catch (_) {
      unawaited(_files.remove(id));
      rethrow;
    }
  }();

  @override
  Future<String?> readPrefs() async => await _store.read(key: 'prefs');
  @override
  Future<void> writePrefs(String text) => _store.write(key: 'prefs', value: text);

  @override
  Future<void> signOut({String? pushToken}) async {
    if (_token != null) {
      try {
        await call('auth.logout', {'pushToken': ?pushToken});
      } catch (_) {
        // The phone still forgets the login when there is no internet.
      }
    }
    hush();
    _token = null;
    _files.clear();
    await _store.delete(key: 'token');
  }

  /* live updates */
  @override
  void listen() {
    _wanted = true;
    if (_socket == null) unawaited(_connect());
  }

  @override
  void hush() {
    _wanted = false;
    _again?.cancel();
    unawaited(_socket?.sink.close());
    _socket = null;
  }

  Future<void> _connect() async {
    _again?.cancel();
    if (!_wanted || _token == null) return;
    final c = WebSocketChannel.connect(Uri.parse('${base.replaceFirst('http', 'ws')}/ws'));
    _socket = c;
    try {
      await c.ready.timeout(const Duration(seconds: 15));
      c.sink.add(jsonEncode({'token': _token}));
      c.stream.listen(
        (m) {
          final e = obj(jsonDecode(m as String));
          if (e['t'] == 'ready') {
            // Anything missed while the phone was offline is fetched again.
            if (_tries > 0) _events.add({'t': 'change'});
            _tries = 0;
          } else {
            _events.add(e);
          }
        },
        onDone: () => _lost(c),
        onError: (Object _) => _lost(c),
        cancelOnError: true,
      );
    } catch (_) {
      _lost(c);
    }
  }

  void _lost(WebSocketChannel c) {
    if (_socket != c) return;
    _socket = null;
    if (!_wanted) return;
    _tries++;
    _again = Timer(Duration(seconds: _tries > 5 ? 30 : _tries * 2), _connect);
  }
}
