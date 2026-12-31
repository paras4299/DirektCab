import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as dart_ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as g;
import 'package:latlong2/latlong.dart' hide Path;
import 'package:material_ui/material_ui.dart';

import 'company.dart';
import 'config.dart';
import 'ride_map.dart';
import 'ui.dart';

/// Google's own map is used on phones when the app was built with a key and the admin did not choose another map.
bool get useGoogle => Config.googleMaps && !kIsWeb && defaultTargetPlatform == TargetPlatform.android && (Config.map.isEmpty || Config.map == 'google');

g.LatLng _g(LatLng p) => g.LatLng(p.latitude, p.longitude);

/// The same map as [RideMap] draws itself, but by Google: roads, places and satellite pictures down to single houses.
class GoogleView extends StatefulWidget {
  const GoogleView({super.key, required this.map, required this.line, required this.all, required this.center, required this.zoom, required this.satellite, required this.covered, required this.me, required this.local, required this.onReady, required this.onHand});
  final RideMap map;
  final List<LatLng> line, all;
  final LatLng center;
  final LatLng? me;
  final double zoom, covered;
  final bool satellite, local;
  final VoidCallback onReady, onHand;
  @override
  State<GoogleView> createState() => GoogleViewState();
}

class GoogleViewState extends State<GoogleView> with SingleTickerProviderStateMixin {
  g.GoogleMapController? _c;
  late g.CameraPosition _at = g.CameraPosition(target: _g(widget.center), zoom: widget.zoom);
  late final AnimationController _drive = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  final _icons = <String, g.BitmapDescriptor>{};
  LatLng? _carFrom, _carTo;
  bool _own = true;

  LatLng get center => LatLng(_at.target.latitude, _at.target.longitude);
  double get zoom => _at.zoom;

  @override
  void initState() {
    super.initState();
    final c = widget.map.car;
    if (c != null) _carFrom = _carTo = LatLng(c.lat, c.lng);
    // Ten small steps are enough for the eye and light for the phone.
    var last = -1;
    _drive.addListener(() {
      final n = (_drive.value * 10).round();
      if (n != last && mounted) setState(() => last = n);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    unawaited(_draw());
  }

  @override
  void didUpdateWidget(GoogleView old) {
    super.didUpdateWidget(old);
    final c = widget.map.car;
    if (c != null && (_carTo == null || _carTo!.latitude != c.lat || _carTo!.longitude != c.lng)) {
      _carFrom = _carNow ?? LatLng(c.lat, c.lng);
      _carTo = LatLng(c.lat, c.lng);
      _drive.forward(from: 0);
    }
    unawaited(_draw());
  }

  @override
  void dispose() {
    _drive.dispose();
    super.dispose();
  }

  LatLng? get _carNow {
    if (_carTo == null) return null;
    final a = _carFrom!, b = _carTo!, t = _drive.isAnimating ? _drive.value : 1.0;
    return LatLng(a.latitude + (b.latitude - a.latitude) * t, a.longitude + (b.longitude - a.longitude) * t);
  }

  Future<void> glide(LatLng to, double zoom) async {
    _own = true;
    await _c?.animateCamera(g.CameraUpdate.newLatLngZoom(_g(to), zoom));
  }

  /// Shows both ends and the whole road.
  Future<void> fit({bool jump = false}) async {
    final l = widget.all;
    if (_c == null || l.length < 2) return;
    _own = true;
    final la = l.map((p) => p.latitude), ln = l.map((p) => p.longitude);
    final box = g.LatLngBounds(southwest: g.LatLng(la.reduce(math.min), ln.reduce(math.min)), northeast: g.LatLng(la.reduce(math.max), ln.reduce(math.max)));
    try {
      final u = g.CameraUpdate.newLatLngBounds(box, 34);
      jump ? await _c!.moveCamera(u) : await _c!.animateCamera(u);
    } catch (_) {
      // The map has no size yet. It stays where it is.
    }
  }

  /* ---------- pictures for the markers ---------- */
  Future<g.BitmapDescriptor> _paint(Size s, void Function(Canvas) draw) async {
    final ratio = MediaQuery.devicePixelRatioOf(context), rec = dart_ui.PictureRecorder(), canvas = Canvas(rec)..scale(ratio);
    draw(canvas);
    final pic = rec.endRecording(), img = await pic.toImage((s.width * ratio).ceil(), (s.height * ratio).ceil()), data = await img.toByteData(format: dart_ui.ImageByteFormat.png);
    pic.dispose();
    img.dispose();
    return g.BitmapDescriptor.bytes(data!.buffer.asUint8List(), imagePixelRatio: ratio, width: s.width, height: s.height);
  }

  static TextPainter _text(String t, TextStyle s, [double max = 160]) => TextPainter(text: TextSpan(text: t, style: s), textDirection: TextDirection.ltr, maxLines: 1, ellipsis: '…')..layout(maxWidth: max);
  static void _shadow(Canvas c, Path p) => c.drawShadow(p, const Color(0xFF000000), 3, false);

  Future<g.BitmapDescriptor> _sign(String name, {required bool start}) {
    final t = _text(name, TextStyle(fontFamily: 'Overpass', fontSize: 15, height: 1.15, fontWeight: FontWeight.w700, color: start ? C.ink : C.white)), w = t.width + 24;
    return _paint(Size(w + 8, 66), (c) {
      final box = RRect.fromLTRBR(4, 3, w + 4, 34, const Radius.circular(8)), mid = w / 2 + 4;
      _shadow(c, Path()..addRRect(box));
      c.drawRRect(box, Paint()..color = start ? C.white : C.ink);
      t.paint(c, Offset(16, 3 + (31 - t.height) / 2 + 1.5));
      c.drawRect(Rect.fromLTWH(mid - 1.5, 34, 3, 12), Paint()..color = C.ink);
      final r = Rect.fromCenter(center: Offset(mid, 54), width: 15, height: 15);
      start ? c.drawOval(r, Paint()..color = C.ink) : c.drawRect(r, Paint()..color = C.ink);
      start ? c.drawOval(r.deflate(3.5), Paint()..color = C.white) : c.drawRect(r.deflate(3.5), Paint()..color = C.yellow);
    });
  }

  Future<g.BitmapDescriptor> _round(IconData icon, Color back, Color ink, double size, {Color edge = C.white}) => _paint(Size(size + 8, size + 8), (c) {
    final m = Offset(size / 2 + 4, size / 2 + 4), p = Path()..addOval(Rect.fromCircle(center: m, radius: size / 2));
    _shadow(c, p);
    c.drawPath(p, Paint()..color = edge);
    c.drawCircle(m, size / 2 - 3, Paint()..color = back);
    final t = _text(String.fromCharCode(icon.codePoint), TextStyle(fontFamily: icon.fontFamily, fontSize: size * .52, color: ink));
    t.paint(c, m - Offset(t.width / 2, t.height / 2));
  });

  String _key(MapSpot s) => 'spot${s.look.name}${s.id == widget.map.chosen}${s.company.key}${identityHashCode(s.company.picture)}';
  Future<g.BitmapDescriptor> _pump(SpotLook look, bool big, Company company) {
    final size = Size(PumpPin.width(big) + 10, PumpPin.height(big) + 8);
    return _paint(size, (c) => PumpPin(spotColor(look), big, company).paint(c, size));
  }

  Future<g.BitmapDescriptor> _dot() => _paint(const Size(28, 28), (c) {
    _shadow(c, Path()..addOval(const Rect.fromLTWH(3, 3, 22, 22)));
    c.drawCircle(const Offset(14, 14), 11, Paint()..color = C.white);
    c.drawCircle(const Offset(14, 14), 7.5, Paint()..color = const Color(0xFF1557C0));
  });

  bool _drawing = false;
  Future<void> _draw() async {
    if (_drawing) return;
    _drawing = true;
    final m = widget.map;
    final want = <String, Future<g.BitmapDescriptor> Function()>{
      if (m.from != null) 'a${m.from!.short}': () => _sign(m.from!.short, start: true),
      if (m.to != null && !widget.local) 'b${m.to!.short}': () => _sign(m.to!.short, start: false),
      if (m.car != null) 'car': () => _round(PhF.taxi, C.yellow, C.ink, 46, edge: C.ink),
      if (m.person != null) 'person': () => _round(PhF.account, C.ink, C.yellow, 44),
      if (m.you != null || widget.me != null) 'dot': _dot,
      for (final s in m.spots) _key(s): () => _pump(s.look, s.id == m.chosen, s.company),
    };
    var fresh = false;
    for (final e in want.entries) {
      if (_icons.containsKey(e.key) || !mounted) continue;
      _icons[e.key] = await e.value();
      fresh = true;
    }
    _drawing = false;
    if (fresh && mounted) setState(() {});
  }

  Set<g.Marker> get _markers {
    final m = widget.map, out = <g.Marker>{};
    void add(String id, String icon, LatLng at, {Offset anchor = const Offset(.5, .5), double z = 1, VoidCallback? tap}) {
      final i = _icons[icon];
      if (i != null) out.add(g.Marker(markerId: g.MarkerId(id), position: _g(at), icon: i, anchor: anchor, zIndexInt: z.round(), consumeTapEvents: true, onTap: tap));
    }

    for (final s in m.spots) {
      add('s${s.id}', _key(s), LatLng(s.lat, s.lng), anchor: Offset(.5, (PumpPin.height(s.id == m.chosen) + 1) / (PumpPin.height(s.id == m.chosen) + 8)), z: s.id == m.chosen ? 3 : 1, tap: s.onTap);
    }
    if (m.from != null) add('from', 'a${m.from!.short}', LatLng(m.from!.lat, m.from!.lng), anchor: const Offset(.5, 54 / 66), z: 4);
    if (m.to != null && !widget.local) add('to', 'b${m.to!.short}', LatLng(m.to!.lat, m.to!.lng), anchor: const Offset(.5, 54 / 66), z: 4);
    if (m.you != null) add('you', 'dot', LatLng(m.you!.lat, m.you!.lng), z: 2);
    if (widget.me != null) add('me', 'dot', widget.me!, z: 2);
    if (m.person != null) add('person', 'person', LatLng(m.person!.lat, m.person!.lng), z: 5);
    if (_carNow != null) add('car', 'car', _carNow!, z: 6);
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.map, line = [for (final p in widget.line) _g(p)], sat = widget.satellite, pad = m.pad, free = m.onStill != null;
    return g.GoogleMap(
      initialCameraPosition: _at,
      mapType: sat ? g.MapType.hybrid : g.MapType.normal,
      // Keeps the route and the Google name clear of buttons and the sheet. The pin page needs the true middle.
      padding: free ? EdgeInsets.zero : EdgeInsets.fromLTRB(0, math.max(0, pad.top - 40), math.max(0, pad.right - 40), math.max(widget.covered, 0)),
      minMaxZoomPreference: const g.MinMaxZoomPreference(4, 20),
      zoomControlsEnabled: false,
      mapToolbarEnabled: false,
      compassEnabled: false,
      rotateGesturesEnabled: false,
      tiltGesturesEnabled: false,
      myLocationButtonEnabled: false,
      buildingsEnabled: false,
      gestureRecognizers: const {Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new)},
      markers: _markers,
      polylines: line.length < 2
          ? const {}
          : {
              g.Polyline(polylineId: const g.PolylineId('edge'), points: line, width: 10, zIndex: 1, color: sat ? C.ink : C.white, jointType: g.JointType.round, startCap: g.Cap.roundCap, endCap: g.Cap.roundCap),
              g.Polyline(polylineId: const g.PolylineId('road'), points: line, width: 6, zIndex: 2, color: sat ? C.yellow : C.ink, jointType: g.JointType.round, startCap: g.Cap.roundCap, endCap: g.Cap.roundCap, patterns: m.route?.estimate ?? false ? [g.PatternItem.dash(24), g.PatternItem.gap(14)] : const []),
            },
      onMapCreated: (c) async {
        _c = c;
        widget.onReady();
        await Future<void>.delayed(const Duration(milliseconds: 80));
        if (mounted) await fit(jump: true);
      },
      onCameraMoveStarted: () {
        if (!_own) widget.onHand();
      },
      onCameraMove: (p) {
        _at = p;
        m.onMoved?.call(center);
      },
      onCameraIdle: () {
        _own = false;
        m.onStill?.call(center);
      },
    );
  }
}
