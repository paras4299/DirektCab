import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import 'app_state.dart';
import 'backend.dart';
import 'models.dart';

/// Sends the driver's position to the customer during a booking, also when the screen is off.
class Tracking extends ChangeNotifier {
  Tracking(this.app);
  final AppState app;
  String? bookingId;
  StreamSubscription<Position>? _sub;
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);

  static LocationSettings get _settings {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 25,
        intervalDuration: const Duration(seconds: 8),
        // Android shows this message the whole time, so the driver always knows that location is on.
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'DirektCab ride is on',
          notificationText: 'Your customer can see your car.',
          notificationChannelName: 'Live ride',
          notificationIcon: AndroidResource(name: 'ic_stat_car', defType: 'drawable'),
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      return AppleSettings(accuracy: LocationAccuracy.high, distanceFilter: 25, activityType: ActivityType.automotiveNavigation, allowBackgroundLocationUpdates: true, showBackgroundLocationIndicator: true, pauseLocationUpdatesAutomatically: false);
    }
    return const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 25);
  }

  /// Returns null when location may be used, or a message that says what to do.
  static Future<String?> allow() async {
    if (!await Geolocator.isLocationServiceEnabled()) return 'Turn on location in your phone settings.';
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
    if (p == LocationPermission.denied) return 'Allow location to continue.';
    if (p == LocationPermission.deniedForever) return 'Allow location for DirektCab in your phone settings.';
    return null;
  }

  static Future<bool> allowed() async {
    final p = await Geolocator.checkPermission();
    return p == LocationPermission.always || p == LocationPermission.whileInUse;
  }

  /// The last position the phone knows, without asking for permission.
  static Future<Position?> known() async => await allowed() ? await Geolocator.getLastKnownPosition() : null;

  static Future<Position> here() => Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)));

  Future<bool> start(String id) async {
    await stop();
    if (app.backend.preview) {
      bookingId = id;
      app.backend.drive(id);
      notifyListeners();
      return true;
    }
    final problem = await allow();
    if (problem != null) {
      app.say(problem, error: true);
      return false;
    }
    bookingId = id;
    notifyListeners();
    _sub = Geolocator.getPositionStream(locationSettings: _settings).listen(_send, onError: _problem);
    try {
      await _send(await here());
    } catch (_) {
      // The stream gives the first position a moment later.
    }
    return true;
  }

  void _problem(Object e) {
    // Short gaps, for example in a tunnel, repair themselves. These two do not.
    if (e is! LocationServiceDisabledException && e is! PermissionDeniedException) return;
    unawaited(stop());
    app.say('Location stopped. Turn it on and tap Start again.', error: true);
  }

  Future<void> _send(Position p) async {
    final id = bookingId, now = DateTime.now();
    if (id == null || now.difference(_last).inSeconds < 6) return;
    _last = now;
    try {
      final r = obj(await app.backend.call('booking.pos', {'id': id, 'lat': p.latitude, 'lng': p.longitude}));
      if (r['stop'] == true && bookingId == id) await stop();
    } on ApiError catch (e) {
      if (e.loggedOut || e.status == 404) await stop();
      // No internet: the next position is sent when the network is back.
    }
  }

  /// Picks up a running ride again after the app was closed.
  Future<void> resume() async {
    if (bookingId != null || app.me?.driver == null || app.role != Role.driver || app.backend.preview) return;
    try {
      final home = obj(await app.backend.call('driver.home'));
      final live = listOf(home['active'], Booking.of).where((b) => b.status == 'live').firstOrNull;
      if (live == null || bookingId != null) return;
      if (await allowed()) await start(live.id);
    } on ApiError {
      return;
    }
  }

  Future<void> stop() async {
    final on = bookingId != null;
    bookingId = null;
    await _sub?.cancel();
    _sub = null;
    app.backend.drive(null);
    if (on) notifyListeners();
  }
}

/// Shows the driver where the customer is standing. Only after a yes, only in the last hours before pickup, and only while the app is open.
class Spot {
  Spot(this.app);
  final AppState app;
  String? bookingId;
  Timer? _timer;

  void start(String id) {
    if (bookingId == id || app.backend.preview) return;
    stop();
    bookingId = id;
    _timer = Timer.periodic(const Duration(seconds: 25), (_) => _send());
    _send();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    bookingId = null;
  }

  Future<void> _send() async {
    final id = bookingId;
    if (id == null) return;
    try {
      if (!await Tracking.allowed()) return stop();
      final p = await Tracking.here();
      if (bookingId != id) return;
      final r = obj(await app.backend.call('booking.spot', {'id': id, 'lat': p.latitude, 'lng': p.longitude}));
      if (r['stop'] == true && bookingId == id) stop();
    } on ApiError catch (e) {
      if (!e.offline && bookingId == id) stop();
    } catch (_) {
      // No position this time. The next try is in a moment.
    }
  }

  /// Takes the place away from the driver's map again.
  Future<void> off(String id) async {
    stop();
    try {
      await app.backend.call('booking.spot', {'id': id, 'off': true});
    } on ApiError {
      return;
    }
  }
}
