import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'backend.dart';
import 'calls.dart';
import 'config.dart';
import 'format.dart';
import 'models.dart';
import 'push.dart';
import 'ride_map.dart' show BaseMap;
import 'tracking.dart';

enum Role { customer, driver }

/// What the customer needs today.
enum Kind { oneWay, round, local, airport }

enum Stage { loading, offline, update, login, home }

/// What the whole app shares: who is logged in, the search, and live updates.
class AppState extends ChangeNotifier {
  AppState(this.backend) {
    tracking = Tracking(this);
    spot = Spot(this);
    push = Push(this);
    calls = Calls(this);
    _events = backend.events.listen(_onEvent);
  }
  final Backend backend;
  late final Tracking tracking;
  late final Spot spot;
  late final Push push;
  late final Calls calls;
  late final StreamSubscription<Json> _events;

  Stage stage = Stage.loading;
  Role role = Role.customer;
  Me? me;
  Json server = const {};
  List<Place> cities = const [];

  Place? from, to;
  String date = dayAfter(1);
  int people = 2;
  Kind kind = Kind.oneWay;

  /// Pickup time in minutes after midnight, and the hours of a local ride.
  int minute = 7 * 60, hours = 8;
  String? back;

  /// The moment of pickup.
  DateTime get pickupAt => istMoment(date, minute ~/ 60, minute % 60);
  String get backDay => back == null || back!.compareTo(date) < 0 ? dayFrom(date, 1) : back!;

  void setTrip({Kind? kind, int? minute, int? hours, String? back}) {
    this.kind = kind ?? this.kind;
    this.minute = minute ?? this.minute;
    this.hours = hours ?? this.hours;
    this.back = back ?? this.back;
    notifyListeners();
  }

  /// The customer agreed that the driver may see where he stands, in the last hours before pickup.
  bool shareSpot = false;

  /// Goes up each time something changed on the server; screens listen and refresh.
  final changes = ValueNotifier<int>(0);
  final positions = StreamController<Json>.broadcast();
  final notice = ValueNotifier<({String text, bool error, Json? link})?>(null);
  void Function(Json link)? openLink;
  Timer? _noticeTimer, _changeTimer;

  bool get dev => server['dev'] == true;
  bool get typeahead => server['typeahead'] == true;

  void say(String text, {bool error = false, Json? link}) {
    notice.value = (text: text, error: error, link: link);
    _noticeTimer?.cancel();
    _noticeTimer = Timer(Duration(seconds: error ? 5 : 4), () => notice.value = null);
  }

  Future<void> start() async {
    stage = Stage.loading;
    notifyListeners();
    if (cities.isEmpty) {
      final raw = jsonDecode(await rootBundle.loadString('assets/towns.json')) as List;
      cities = [for (final c in raw) Place.town((c as List)[0] as String, (c[1] as num).toDouble(), (c[2] as num).toDouble(), c[3] as String)];
      await BaseMap.load();
      await backend.open();
      await _readPrefs();
      if (kIsWeb) _readAddress();
    }
    try {
      server = await backend.config();
      Config.map = server['map'] as String? ?? '';
      if (((server['minBuild'] as num?) ?? 0) > Config.build) {
        stage = Stage.update;
      } else if (!backend.signedIn) {
        stage = Stage.login;
      } else {
        await _enter();
      }
    } on ApiError catch (e) {
      if (e.loggedOut) {
        await leave(tellServer: false);
        return;
      }
      stage = Stage.offline;
    }
    notifyListeners();
  }

  Future<void> _enter() async {
    me = Me.of(obj(await backend.call('me')));
    stage = Stage.home;
    backend.listen();
    unawaited(push.start());
    unawaited(tracking.resume());
    unawaited(calls.look());
  }

  Future<void> entered() async {
    await _enter();
    notifyListeners();
  }

  Future<void> refreshMe() async {
    if (!backend.signedIn) return;
    try {
      me = Me.of(obj(await backend.call('me')));
      notifyListeners();
    } on ApiError catch (e) {
      if (e.loggedOut) await leave(tellServer: false);
    }
  }

  Future<void> leave({bool tellServer = true}) async {
    await calls.hangUp();
    await tracking.stop();
    spot.stop();
    if (tellServer) {
      await backend.signOut(pushToken: push.token);
    } else {
      backend.hush();
      await backend.signOut();
    }
    me = null;
    stage = Stage.login;
    notifyListeners();
  }

  void setRole(Role r) {
    role = r;
    savePrefs();
    notifyListeners();
  }

  void setSearch({Place? from, Place? to, String? date, int? people}) {
    this.from = from ?? this.from;
    this.to = to ?? this.to;
    this.date = date ?? this.date;
    this.people = people ?? this.people;
    savePrefs();
    notifyListeners();
  }

  void swap() {
    final f = from;
    from = to;
    to = f;
    savePrefs();
    notifyListeners();
  }

  /// Links on the website open the app with a route already filled in.
  void _readAddress() {
    final q = Uri.base.queryParameters;
    Place? town(String? n) => n == null ? null : cities.where((c) => c.name.toLowerCase() == n.trim().toLowerCase()).firstOrNull;
    from = town(q['from']) ?? from;
    to = town(q['to']) ?? to;
    if (q['driver'] == '1') role = Role.driver;
  }

  Future<void> _readPrefs() async {
    try {
      final p = obj(jsonDecode(await backend.readPrefs() ?? '{}'));
      role = Role.values.asNameMap()[p['role']] ?? Role.customer;
      if (p['from'] != null) from = Place.of(obj(p['from']));
      if (p['to'] != null) to = Place.of(obj(p['to']));
      people = (p['people'] as num? ?? 2).toInt();
      shareSpot = p['spot'] == true;
      final d = p['date'] as String?;
      if (d != null && d.compareTo(dayKey()) >= 0) date = d;
    } catch (_) {
      // First start, or old settings: use the defaults.
    }
  }

  void savePrefs() => unawaited(backend.writePrefs(jsonEncode({'role': role.name, 'from': from?.toJson(), 'to': to?.toJson(), 'people': people, 'date': date, 'spot': shareSpot})).catchError((Object _) {}));

  void _onEvent(Json e) {
    switch (e['t']) {
      case 'pos' || 'spot':
        positions.add(e);
      case 'call':
        calls.event(e);
      case 'out':
        unawaited(leave(tellServer: false));
        say('You have been logged out.', error: true);
      default:
        final text = e['text'] as String?;
        if (text != null) say(text);
        touch();
    }
  }

  void touch() {
    _changeTimer?.cancel();
    _changeTimer = Timer(const Duration(milliseconds: 250), () {
      changes.value++;
      unawaited(refreshMe());
    });
  }

  /// The app came back to the screen.
  void resumed() {
    if (stage != Stage.home) return;
    backend.listen();
    unawaited(calls.look());
    touch();
  }

  /// The nearest known town, used as a name when no address is found.
  String nearest(double lat, double lng) {
    Place? best;
    var d = double.infinity;
    for (final c in cities) {
      final x = (c.lat - lat) * (c.lat - lat) + (c.lng - lng) * (c.lng - lng) * .77;
      if (x < d) {
        d = x;
        best = c;
      }
    }
    return best == null ? 'Selected place' : '${d < .0025 ? '' : 'Near '}${best.name}';
  }

  /// Towns and villages that fit what is typed, without internet. Names that start with it come first, and the ones close to [near] before the rest.
  List<Place> townsLike(String text, {int max = 8, Place? near}) {
    final q = text.trim().toLowerCase();
    if (q.isEmpty) return cities.take(max).toList();
    final starts = <Place>[], inside = <Place>[];
    for (final c in cities) {
      final n = c.name.toLowerCase();
      if (n.startsWith(q)) {
        starts.add(c);
      } else if (n.contains(' $q')) {
        inside.add(c);
      }
    }
    final big = {for (final (i, c) in cities.take(400).indexed) c: i};
    double rank(Place c) => c.name.toLowerCase() == q ? -1 : (big[c] ?? 400) / 400 + (near == null ? 0 : ((c.lat - near.lat).abs() + (c.lng - near.lng).abs()).clamp(0, 6) / 6);
    starts.sort((a, b) => rank(a).compareTo(rank(b)));
    return [...starts, ...inside].take(max).toList();
  }

  /// How Google Maps finds this place for sure: 'Kutiyana, Gujarat, India' for a town, the exact point for all else.
  String mapsName(Place p) {
    final same = cities.where((c) => c.name.toLowerCase() == p.short.toLowerCase()), here = same.where((c) => (c.lat - p.lat).abs() < .012 && (c.lng - p.lng).abs() < .012).firstOrNull;
    // Two towns of one name in one state would be a guess.
    return here == null || same.where((c) => c.state == here.state).length > 1 ? '${p.lat.toStringAsFixed(6)},${p.lng.toStringAsFixed(6)}' : '${here.name}, ${here.state}, India';
  }

  Future<Place> nameOf(double lat, double lng) async {
    String? name;
    try {
      name = obj(await backend.call('reverse', {'lat': lat, 'lng': lng}))['name'] as String?;
    } on ApiError {
      name = null;
    }
    return Place(name ?? nearest(lat, lng), lat, lng);
  }

  @override
  void dispose() {
    spot.stop();
    calls.dispose();
    _events.cancel();
    positions.close();
    super.dispose();
  }
}
