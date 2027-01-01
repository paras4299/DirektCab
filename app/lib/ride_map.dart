import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:material_ui/material_ui.dart';

import 'company.dart';
import 'google_view.dart';
import 'tracking.dart';
import 'ui.dart';

/// A place on the map that can be tapped, like a CNG pump.
enum SpotLook { good, bad, unknown, maybe }

class MapSpot {
  const MapSpot(this.id, this.lat, this.lng, this.look, this.name, this.onTap, [this.company = Company.none]);
  final Company company;
  final String id, name;
  final double lat, lng;
  final SpotLook look;
  final VoidCallback onTap;
}

Color spotColor(SpotLook l) => switch (l) { SpotLook.good => C.good, SpotLook.bad => C.bad, SpotLook.unknown => const Color(0xFF4A4A4A), SpotLook.maybe => const Color(0xFFB0B5BA) };

/// A pin with the sign of the company. Its colour says if there is gas, its tip stands on the pump.
class PumpPin extends CustomPainter {
  PumpPin(this.color, this.big, this.company) : _picture = company.picture;
  final Color color;
  final Company company;
  final Object? _picture;
  final bool big;
  static double width(bool big) => big ? 58 : 42;
  static double height(bool big) => width(big) * 1.26;
  @override
  void paint(Canvas canvas, Size size) {
    final w = width(big), r = w / 2, m = Offset(size.width / 2, r + 1), tip = Offset(m.dx, 1 + height(big));
    // A round head that runs into a point.
    final pin = Path()
      ..moveTo(tip.dx, tip.dy)
      ..quadraticBezierTo(m.dx - r * .22, m.dy + r * 1.12, m.dx - r * .72, m.dy + r * .694)
      ..arcToPoint(Offset(m.dx + r * .72, m.dy + r * .694), radius: Radius.circular(r), largeArc: true)
      ..quadraticBezierTo(m.dx + r * .22, m.dy + r * 1.12, tip.dx, tip.dy)
      ..close();
    canvas
      ..drawShadow(pin, const Color(0xFF000000), 3, false)
      ..drawPath(pin, Paint()..color = big && color == spotColor(SpotLook.unknown) ? C.ink : color)
      ..drawCircle(m, r - 3.2, Paint()..color = C.white);
    company.paint(canvas, m, r - 5);
  }

  @override
  bool shouldRepaint(PumpPin old) => old.color != color || old.big != big || old.company != company || old._picture != _picture;
}

/// The one map used everywhere: roads or satellite pictures, the route, both ends and moving cars.
class RideMap extends StatefulWidget {
  const RideMap({super.key, this.route, this.from, this.to, this.car, this.height = 230, this.center, this.zoom = 5, this.controller, this.onMoved, this.onStill, this.round = true, this.pad = const EdgeInsets.fromLTRB(54, 54, 54, 40), this.you, this.person, this.spots = const [], this.chosen, this.follow = false, this.tools = true, this.bottom = 0});
  final RoadRoute? route;
  final Place? from, to, you;
  final CarPosition? car, person;
  final List<MapSpot> spots;

  /// The spot that is shown larger.
  final String? chosen;
  final double? height;
  final LatLng? center;
  final double zoom, bottom;
  final MapController? controller;
  final void Function(LatLng center)? onMoved;

  /// The finger left the map and it stopped moving.
  final void Function(LatLng center)? onStill;
  final bool round, follow, tools;
  final EdgeInsets pad;

  /// Kept while the app runs, so every map looks the way the person chose.
  static final satellite = ValueNotifier<bool>(false);
  @override
  State<RideMap> createState() => RideMapState();
}

class RideMapState extends State<RideMap> with SingleTickerProviderStateMixin {
  late final MapController _map = widget.controller ?? MapController();
  late final AnimationController _fly = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  final _google = GlobalKey<GoogleViewState>();
  bool _ready = false, _moved = false, _finding = false;
  LatLng? _me;
  void Function()? _step;

  bool get _local => widget.route?.local ?? false;
  List<LatLng> get _line => [if (!_local) for (final p in widget.route?.points ?? const <({double lat, double lng})>[]) LatLng(p.lat, p.lng)];
  List<LatLng> get _all => [..._line, if (widget.from != null) LatLng(widget.from!.lat, widget.from!.lng), if (widget.to != null && !_local) LatLng(widget.to!.lat, widget.to!.lng)];

  CameraFit? _fit(MapCover? cover) => _all.length < 2 ? null : CameraFit.coordinates(coordinates: _all, padding: cover == null ? widget.pad : widget.pad.copyWith(bottom: 30 + cover.hidden(cover.start)), maxZoom: 14);

  /// Glides to a place instead of jumping.
  void glide(LatLng to, double zoom) {
    if (!_ready) return;
    if (useGoogle) return unawaited(_google.currentState?.glide(to, zoom));
    if (_step != null) _fly.removeListener(_step!);
    final a = _map.camera.center, z = _map.camera.zoom;
    if (MediaQuery.disableAnimationsOf(context)) {
      _map.move(to, zoom);
      widget.onStill?.call(to);
      return;
    }
    final c = CurvedAnimation(parent: _fly, curve: Curves.easeInOutCubic);
    void step() => _map.move(LatLng(a.latitude + (to.latitude - a.latitude) * c.value, a.longitude + (to.longitude - a.longitude) * c.value), z + (zoom - z) * c.value);
    _fly.addListener(_step = step);
    _fly.forward(from: 0).whenCompleteOrCancel(() {
      _fly.removeListener(step);
      c.dispose();
      if (_step == step) _step = null;
      if (mounted) widget.onStill?.call(_map.camera.center);
    });
  }

  LatLng get _mid => useGoogle ? _google.currentState?.center ?? const LatLng(22.4, 77.5) : _map.camera.center;
  double get _level => useGoogle ? _google.currentState?.zoom ?? 5 : _map.camera.zoom;
  void _zoom(double by) => glide(_mid, (_level + by).clamp(4, 19));

  void _again() {
    final fit = _fit(context.getInheritedWidgetOfExactType<MapCover>());
    if (fit != null && useGoogle) {
      unawaited(_google.currentState?.fit());
    } else if (fit != null) {
      final c = fit.fit(_map.camera);
      glide(c.center, c.zoom);
    } else if (_local) {
      glide(LatLng(widget.from!.lat - .02, widget.from!.lng), 12);
    } else if (widget.center != null) {
      glide(widget.center!, widget.zoom);
    }
    setState(() => _moved = false);
  }

  Future<void> _here() async {
    final app = context.read;
    if (app.backend.preview) return app.say('Location works in the installed app.');
    setState(() => _finding = true);
    try {
      final problem = await Tracking.allow();
      if (problem != null) return app.say(problem, error: true);
      final p = await Tracking.here();
      if (!mounted) return;
      setState(() => _me = LatLng(p.latitude, p.longitude));
      glide(_me!, math.max(_level, 16));
    } catch (_) {
      app.say('Could not find your location. Go near a window and try again.', error: true);
    } finally {
      if (mounted) setState(() => _finding = false);
    }
  }

  @override
  void didUpdateWidget(RideMap old) {
    super.didUpdateWidget(old);
    final changed = old.from?.name != widget.from?.name || old.to?.name != widget.to?.name || (old.route == null) != (widget.route == null) || (old.center != widget.center && widget.onMoved == null && widget.onStill == null);
    if (changed && _ready) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _again();
      });
    }
  }

  @override
  void dispose() {
    _fly.dispose();
    if (widget.controller == null) _map.dispose();
    super.dispose();
  }

  Marker _end(Place p, {required bool start}) => Marker(
    point: LatLng(p.lat, p.lng),
    width: 180,
    height: 74,
    alignment: Alignment.topCenter,
    child: Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Container(
          constraints: const BoxConstraints(maxWidth: 170),
          padding: const EdgeInsets.fromLTRB(11, 8, 11, 5),
          decoration: BoxDecoration(color: start ? C.white : C.ink, borderRadius: BorderRadius.circular(8), boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 7, offset: Offset(0, 2))]),
          child: Text(p.short, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, height: 1.15, fontWeight: FontWeight.w700, color: start ? C.ink : C.white)),
        ),
        Container(width: 3, height: 10, color: C.ink),
        Container(width: 13, height: 13, decoration: BoxDecoration(color: start ? C.white : C.yellow, shape: start ? BoxShape.circle : BoxShape.rectangle, border: Border.all(color: C.ink, width: 3))),
      ],
    ),
  );

  Marker _dot(LatLng at) => Marker(point: at, width: 26, height: 26, child: DecoratedBox(decoration: BoxDecoration(color: const Color(0xFF1557C0), shape: BoxShape.circle, border: Border.all(color: C.white, width: 5), boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 8)])));

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(valueListenable: RideMap.satellite, builder: (context, sat, _) => _build(context, sat));

  Widget _build(BuildContext context, bool wantSat) {
    final cover = MapCover.of(context);
    if (useGoogle) return _googleMap(context, wantSat, cover);
    final app = context.app, line = _line, base = BaseMap.data;
    final tile = app.server['tile'] as String?, pictures = app.server['sat'] as String?, sat = wantSat && pictures != null;
    final credit = (sat ? app.server['satCredit'] : app.server['tileCredit']) as String? ?? '', deep = (app.server['satZoom'] as num? ?? 14).toInt();
    final hide = {widget.from?.short, widget.to?.short, if (widget.you != null) widget.you!.short};
    final map = FlutterMap(
      mapController: _map,
      options: MapOptions(
        initialCenter: widget.center ?? (_local ? LatLng(widget.from!.lat - .02, widget.from!.lng) : null) ?? const LatLng(22.4, 77.5),
        initialZoom: widget.center != null ? widget.zoom : _local ? 12 : 4.6,
        initialCameraFit: _fit(cover),
        minZoom: 4,
        maxZoom: 19,
        backgroundColor: sat ? const Color(0xFF1D2A24) : const Color(0xFFCFE0EA),
        interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
        onMapReady: () => _ready = true,
        onMapEvent: (e) {
          if (e is MapEventMoveEnd || e is MapEventFlingAnimationEnd || e is MapEventDoubleTapZoomEnd || e is MapEventScrollWheelZoom) widget.onStill?.call(e.camera.center);
        },
        onPositionChanged: (camera, hand) {
          widget.onMoved?.call(camera.center);
          if (hand && _fly.isAnimating) _fly.stop();
          if (hand && !_moved) setState(() => _moved = true);
        },
      ),
      children: [
        // Drawn from the app itself, so there is always a map, also before tiles load or without internet.
        if (base != null && !sat) _BaseLayer(base),
        if (sat) TileLayer(key: const ValueKey('sat'), urlTemplate: pictures, userAgentPackageName: 'com.direktcab.app', maxNativeZoom: deep, maxZoom: 19, retinaMode: pictures.contains('{r}') && RetinaMode.isHighDensity(context)) else if (tile != null) TileLayer(key: const ValueKey('road'), urlTemplate: tile, userAgentPackageName: 'com.direktcab.app', maxNativeZoom: 19, retinaMode: tile.contains('{r}') && RetinaMode.isHighDensity(context)),
        if (tile == null || sat) _TownNames(app.cities, hide: hide, light: sat),
        if (line.length > 1) PolylineLayer(polylines: [Polyline(points: line, strokeWidth: 5.5, color: sat ? C.yellow : C.ink, borderStrokeWidth: 3, borderColor: sat ? C.ink : C.white, strokeJoin: StrokeJoin.round, pattern: widget.route!.estimate ? StrokePattern.dashed(segments: const [12, 10]) : const StrokePattern.solid())]),
        if (widget.spots.isNotEmpty)
          MarkerLayer(
            markers: [
              for (final s in [...widget.spots.where((s) => s.id != widget.chosen), ...widget.spots.where((s) => s.id == widget.chosen)])
                Marker(
                  point: LatLng(s.lat, s.lng),
                  width: PumpPin.width(s.id == widget.chosen) + 8,
                  height: PumpPin.height(s.id == widget.chosen) + 4,
                  alignment: Alignment.topCenter,
                  child: Semantics(button: true, label: s.name, child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: s.onTap, child: CustomPaint(painter: PumpPin(spotColor(s.look), s.id == widget.chosen, s.company)))),
                ),
            ],
          ),
        MarkerLayer(
          markers: [
            if (widget.you != null) _dot(LatLng(widget.you!.lat, widget.you!.lng)),
            if (_me != null) _dot(_me!),
            if (widget.from != null) _end(widget.from!, start: true),
            if (widget.to != null && !_local) _end(widget.to!, start: false),
            if (widget.person != null) Marker(point: LatLng(widget.person!.lat, widget.person!.lng), width: 44, height: 44, child: DecoratedBox(decoration: BoxDecoration(color: C.ink, shape: BoxShape.circle, border: Border.all(color: C.white, width: 3), boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 8, offset: Offset(0, 2))]), child: const Icon(PhF.account, size: 24, color: C.yellow, semanticLabel: 'The customer'))),
          ],
        ),
        if (widget.car != null) _MovingCar(LatLng(widget.car!.lat, widget.car!.lng)),
      ],
    );
    return _frame(map, cover, credit: credit, sat: sat, canSat: pictures != null);
  }

  Widget _googleMap(BuildContext context, bool sat, MapCover? cover) {
    GoogleView view(double covered) => GoogleView(key: _google, map: widget, line: _line, all: _all, center: widget.center ?? (_local ? LatLng(widget.from!.lat, widget.from!.lng) : const LatLng(22.4, 77.5)), zoom: widget.center != null ? widget.zoom : _local ? 12 : 4.6, satellite: sat, covered: covered, me: _me, local: _local, onReady: () => _ready = true, onHand: () => _moved || !mounted ? null : setState(() => _moved = true));
    // In steps, so that pulling the sheet does not move the map on every frame.
    final map = cover == null ? view(widget.bottom) : ValueListenableBuilder(valueListenable: cover.part, builder: (_, p, _) => view((cover.hidden(p) / 40).round() * 40.0));
    return _frame(map, cover, credit: '', sat: sat, canSat: true);
  }

  Widget _frame(Widget map, MapCover? cover, {required String credit, required bool sat, required bool canSat}) {
    Widget tools(double under) => Stack(
      children: [
        if (credit.isNotEmpty) Positioned(left: 0, bottom: under, right: 74, child: Align(alignment: Alignment.bottomLeft, heightFactor: 1, child: MapCredit(credit, mark: context.app.server[sat ? 'satMark' : 'tileMark'] as String? ?? '', key: ValueKey(credit)))),
        if (widget.tools)
          Positioned(
            left: 12,
            bottom: under + (useGoogle ? 36 : credit.isEmpty ? 12 : 34),
            child: Row(
              children: [
                if (canSat) FloatBtn(sat ? Ph.map : Ph.satellite, sat ? 'Show the road map' : 'Show satellite pictures', () => RideMap.satellite.value = !sat),
                if (widget.car != null) ...[const Gap(8), FloatBtn(Ph.taxi, 'Show the car', () => glide(LatLng(widget.car!.lat, widget.car!.lng), math.max(_level, 13)))],
                if (widget.person != null) ...[const Gap(8), FloatBtn(Ph.account, 'Show the customer', () => glide(LatLng(widget.person!.lat, widget.person!.lng), 16))],
                if (_moved && widget.onStill == null) ...[const Gap(8), FloatBtn(Ph.route, 'Show the whole route', _again)],
              ],
            ),
          ),
        if (widget.tools)
          Positioned(
            right: 12,
            bottom: under + 12,
            child: Column(
              children: [
                if (!widget.round) ...[FloatBtn(_finding ? Ph.hourglass : Ph.here, 'My location', _finding ? () {} : _here), const Gap(10)],
                _ZoomPill(() => _zoom(1), () => _zoom(-1)),
              ],
            ),
          ),
      ],
    );
    final all = Semantics(
      label: 'Map${widget.from != null && widget.to != null ? ' from ${widget.from!.name} to ${widget.to!.name}' : ''}',
      child: Stack(fit: StackFit.expand, children: [map, cover == null ? tools(widget.bottom) : ValueListenableBuilder(valueListenable: cover.part, builder: (_, p, _) => tools(cover.hidden(p)))]),
    );
    if (!widget.round) return all;
    return ClipRRect(borderRadius: BorderRadius.circular(14), child: SizedBox(height: widget.height, child: all));
  }
}

/// Who made the map data. The licence asks for it, so it shows for five seconds and then folds into a small sign that opens it again.
class MapCredit extends StatefulWidget {
  const MapCredit(this.text, {super.key, this.mark = ''});

  /// [mark] is the name of the map service. It has to stay on the map.
  final String text, mark;
  @override
  State<MapCredit> createState() => _MapCreditState();
}

class _MapCreditState extends State<MapCredit> {
  bool _open = true;
  Timer? _timer;
  void _later() => _timer = Timer(const Duration(seconds: 5), () => mounted ? setState(() => _open = false) : null);

  @override
  void initState() {
    super.initState();
    _later();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _open
      ? Container(color: C.white.withValues(alpha: .8), padding: const EdgeInsets.fromLTRB(6, 3, 6, 1), child: Text(widget.text, maxLines: 3, style: const TextStyle(fontSize: 10, height: 1.2)))
      : Semantics(
          button: true,
          label: 'About the map data',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              setState(() => _open = true);
              _later();
            },
            child: widget.mark.isEmpty
                ? const SizedBox(width: 40, height: 32, child: Align(alignment: Alignment(-.5, .4), child: Icon(Ph.info, size: 17, color: Color(0xB3000000))))
                : Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 12, 5),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [Text(widget.mark, style: const TextStyle(fontSize: 13, height: 1.3, fontWeight: FontWeight.w700, color: C.ink, shadows: [Shadow(color: C.white, blurRadius: 4), Shadow(color: C.white, blurRadius: 2)])), const Gap(4), const Icon(Ph.info, size: 15, color: Color(0xB3000000))]),
                  ),
          ),
        );
}

class _ZoomPill extends StatelessWidget {
  const _ZoomPill(this.more, this.less);
  final VoidCallback more, less;
  @override
  Widget build(BuildContext context) => Material(
    color: C.white,
    elevation: 3,
    shadowColor: const Color(0x80000000),
    borderRadius: BorderRadius.circular(24),
    clipBehavior: Clip.antiAlias,
    child: SizedBox(
      width: 48,
      child: Column(
        children: [
          for (final (i, (icon, label, go)) in [(Ph.plus, 'Zoom in', more), (Ph.minus, 'Zoom out', less)].indexed) ...[
            if (i > 0) const Divider(indent: 10, endIndent: 10),
            Semantics(button: true, label: label, excludeSemantics: true, onTap: go, child: InkWell(onTap: go, child: SizedBox(height: 46, width: 48, child: Icon(icon, size: 22)))),
          ],
        ],
      ),
    ),
  );
}

/// Slides the car to its new place and turns the arrow to where it drives.
class _MovingCar extends StatefulWidget {
  const _MovingCar(this.to);
  final LatLng to;
  @override
  State<_MovingCar> createState() => _MovingCarState();
}

class _MovingCarState extends State<_MovingCar> {
  late LatLng _from = widget.to;
  double? _turn;
  @override
  void didUpdateWidget(_MovingCar old) {
    super.didUpdateWidget(old);
    if (old.to == widget.to) return;
    _from = old.to;
    _turn = math.atan2((widget.to.longitude - _from.longitude) * math.cos(widget.to.latitude * math.pi / 180), widget.to.latitude - _from.latitude);
  }

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    key: ValueKey(widget.to),
    tween: Tween(begin: 0, end: 1),
    duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 1300),
    curve: Curves.easeInOut,
    builder: (_, t, _) => MarkerLayer(
      markers: [
        Marker(
          point: LatLng(_from.latitude + (widget.to.latitude - _from.latitude) * t, _from.longitude + (widget.to.longitude - _from.longitude) * t),
          width: 72,
          height: 72,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(width: 40 + 32 * t, height: 40 + 32 * t, decoration: BoxDecoration(shape: BoxShape.circle, color: C.yellow.withValues(alpha: .45 * (1 - t)))),
              if (_turn != null) Transform.rotate(angle: _turn!, child: const Padding(padding: EdgeInsets.only(bottom: 54), child: SizedBox(width: 16, height: 12, child: CustomPaint(painter: _Arrow())))),
              Container(width: 44, height: 44, decoration: BoxDecoration(color: C.yellow, shape: BoxShape.circle, border: Border.all(color: C.ink, width: 3), boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 8, offset: Offset(0, 2))]), child: const Icon(PhF.taxi, size: 23, color: C.ink, semanticLabel: 'Cab')),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Arrow extends CustomPainter {
  const _Arrow();
  @override
  void paint(Canvas canvas, Size s) => canvas.drawPath(Path()..addPolygon([Offset(s.width / 2, 0), Offset(s.width, s.height), Offset(0, s.height)], true), Paint()..color = C.ink);
  @override
  bool shouldRepaint(_Arrow old) => false;
}

/// Land, water, cities and main roads of India, made from Natural Earth (public domain). No borders are drawn.
class BaseMap {
  BaseMap._(this.land, this.lakes, this.urban, this.rivers, this.major, this.minor);
  static BaseMap? data;
  final Path land, lakes, urban, rivers, major, minor;

  static Future<void> load() async {
    if (data != null) return;
    final j = jsonDecode(await rootBundle.loadString('assets/base.json')) as Map<String, dynamic>;
    Path path(String key, bool close) {
      final p = Path();
      for (final part in j[key] as List) {
        var x = 0, y = 0;
        final e = part as List;
        for (var i = 0; i < e.length; i += 2) {
          x += e[i] as int;
          y += e[i + 1] as int;
          final lat = y / 1000 * math.pi / 180, px = (x / 1000 + 180) / 360 * 256, py = (1 - math.log(math.tan(lat) + 1 / math.cos(lat)) / math.pi) / 2 * 256;
          i == 0 ? p.moveTo(px, py) : p.lineTo(px, py);
        }
        if (close) p.close();
      }
      return p;
    }

    data = BaseMap._(path('land', true), path('lakes', true), path('urban', true), path('rivers', false), path('major', false), path('minor', false));
  }
}

class _BaseLayer extends StatelessWidget {
  const _BaseLayer(this.base);
  final BaseMap base;
  @override
  Widget build(BuildContext context) => SizedBox.expand(child: CustomPaint(painter: _BasePaint(base, MapCamera.of(context))));
}

class _BasePaint extends CustomPainter {
  _BasePaint(this.b, this.cam);
  final BaseMap b;
  final MapCamera cam;
  @override
  void paint(Canvas canvas, Size size) {
    final k = math.pow(2, cam.zoom).toDouble(), o = cam.pixelOrigin;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..translate(-o.dx, -o.dy)
      ..scale(k);
    final fill = Paint(), line = Paint()..style = PaintingStyle.stroke..strokeJoin = StrokeJoin.round..strokeCap = StrokeCap.round;
    void stroke(Path p, Color c, double w) => canvas.drawPath(p, line..color = c..strokeWidth = w / k);
    final near = ((cam.zoom - 5) / 6).clamp(0.0, 1.0);
    canvas
      ..drawPath(b.land, fill..color = const Color(0xFFF4F3EF))
      ..drawPath(b.urban, fill..color = const Color(0xFFE5E3DC));
    stroke(b.rivers, const Color(0xFFC3D9E5), 1 + near);
    canvas.drawPath(b.lakes, fill..color = const Color(0xFFCFE0EA));
    stroke(b.minor, const Color(0xFFDAD8D0), .9 + near * 1.6);
    stroke(b.major, const Color(0xFFE3B95A), 1.5 + near * 3);
    stroke(b.major, const Color(0xFFFBDD93), .8 + near * 1.9);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BasePaint old) => old.cam != cam;
}

class _TownNames extends StatelessWidget {
  const _TownNames(this.cities, {this.hide = const {}, this.light = false});
  final List<Place> cities;

  /// White letters for satellite pictures.
  final bool light;
  final Set<String?> hide;
  @override
  Widget build(BuildContext context) {
    final cam = MapCamera.of(context), b = cam.visibleBounds, used = <Rect>[], out = <Marker>[];
    for (final (i, c) in cities.indexed) {
      final p = LatLng(c.lat, c.lng);
      if (!b.contains(p) || hide.contains(c.name)) continue;
      final o = cam.latLngToScreenOffset(p), big = i < 60 || cam.zoom > 10, r = Rect.fromCenter(center: o, width: c.name.length * (big ? 9.0 : 7.5) + 26, height: 34);
      if (used.any(r.overlaps)) continue;
      used.add(r);
      out.add(Marker(point: p, width: 130, height: 34, child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Container(width: 5, height: 5, decoration: BoxDecoration(color: light ? C.white : const Color(0xFF7A7A74), shape: BoxShape.circle)), Text(c.name, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.clip, softWrap: false, style: TextStyle(fontSize: big ? 14.5 : 12.5, height: 1.4, fontWeight: big ? FontWeight.w700 : FontWeight.w600, color: light ? C.white : big ? const Color(0xFF3C3C39) : const Color(0xFF6E6E68), shadows: light ? const [Shadow(color: Color(0xFF000000), blurRadius: 4), Shadow(color: Color(0xFF000000), blurRadius: 2)] : const [Shadow(color: Color(0xFFF4F3EF), blurRadius: 3), Shadow(color: Color(0xFFF4F3EF), blurRadius: 3)]))])));
      if (out.length > 26) break;
    }
    return ExcludeSemantics(child: MarkerLayer(markers: out));
  }
}
