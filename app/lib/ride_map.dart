import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:material_ui/material_ui.dart';

import 'ui.dart';

/// The one map used everywhere: roads, the route, both ends and moving cars.
class RideMap extends StatefulWidget {
  const RideMap({super.key, this.route, this.from, this.to, this.car, this.height = 230, this.center, this.zoom = 5, this.controller, this.onMoved, this.round = true, this.pad = const EdgeInsets.fromLTRB(54, 54, 54, 40), this.you, this.lines = const [], this.follow = false});
  final RoadRoute? route;
  final Place? from, to, you;
  final CarPosition? car;
  final List<(Place, Place)> lines;
  final double? height;
  final LatLng? center;
  final double zoom;
  final MapController? controller;
  final void Function(LatLng center)? onMoved;
  final bool round, follow;
  final EdgeInsets pad;
  @override
  State<RideMap> createState() => _RideMapState();
}

class _RideMapState extends State<RideMap> {
  late final MapController _map = widget.controller ?? MapController();
  bool _ready = false, _moved = false;

  List<LatLng> get _line => [for (final p in widget.route?.points ?? const <({double lat, double lng})>[]) LatLng(p.lat, p.lng)];
  List<LatLng> get _all => [..._line, if (widget.from != null) LatLng(widget.from!.lat, widget.from!.lng), if (widget.to != null) LatLng(widget.to!.lat, widget.to!.lng)];
  CameraFit? get _fit => _all.length < 2 ? null : CameraFit.coordinates(coordinates: _all, padding: widget.pad, maxZoom: 14);

  void _again() {
    if (_fit != null) {
      _map.fitCamera(_fit!);
    } else if (widget.center != null) {
      _map.move(widget.center!, widget.zoom);
    }
    setState(() => _moved = false);
  }

  @override
  void didUpdateWidget(RideMap old) {
    super.didUpdateWidget(old);
    final changed = old.from?.name != widget.from?.name || old.to?.name != widget.to?.name || (old.route == null) != (widget.route == null) || (old.center != widget.center && widget.onMoved == null);
    if (changed && _ready) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _again();
      });
    }
  }

  @override
  void dispose() {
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
        const SizedBox(height: 0),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final app = context.app, line = _line, base = BaseMap.data;
    final tile = app.server['tile'] as String?, credit = app.server['tileCredit'] as String? ?? '';
    final map = Semantics(
      label: 'Map${widget.from != null && widget.to != null ? ' from ${widget.from!.name} to ${widget.to!.name}' : ''}',
      child: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: widget.center ?? const LatLng(22.4, 77.5),
              initialZoom: widget.center != null ? widget.zoom : 4.6,
              initialCameraFit: _fit,
              minZoom: 4,
              maxZoom: 18,
              backgroundColor: const Color(0xFFCFE0EA),
              interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
              onMapReady: () => _ready = true,
              onPositionChanged: (camera, hand) {
                widget.onMoved?.call(camera.center);
                if (hand && !_moved) setState(() => _moved = true);
              },
            ),
            children: [
              // Drawn from the app itself, so there is always a map, also before tiles load or without internet.
              if (base != null) _BaseLayer(base),
              if (tile == null) _TownNames(app.cities, hide: {widget.from?.short, widget.to?.short, if (widget.you != null) widget.you!.short}) else TileLayer(urlTemplate: tile, userAgentPackageName: 'com.direktcab.app', maxNativeZoom: 19, retinaMode: tile.contains('{r}') && RetinaMode.isHighDensity(context)),
              if (line.length > 1) PolylineLayer(polylines: [Polyline(points: line, strokeWidth: 5.5, color: C.ink, borderStrokeWidth: 3, borderColor: C.white, strokeJoin: StrokeJoin.round, pattern: widget.route!.estimate ? StrokePattern.dashed(segments: const [12, 10]) : const StrokePattern.solid())]),
              MarkerLayer(
                markers: [
                  if (widget.you != null) Marker(point: LatLng(widget.you!.lat, widget.you!.lng), width: 26, height: 26, child: DecoratedBox(decoration: BoxDecoration(color: C.ink, shape: BoxShape.circle, border: Border.all(color: C.white, width: 5), boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 8)]))),
                  if (widget.from != null) _end(widget.from!, start: true),
                  if (widget.to != null) _end(widget.to!, start: false),
                ],
              ),
              if (widget.car != null) _MovingCar(LatLng(widget.car!.lat, widget.car!.lng)),
            ],
          ),
          if (credit.isNotEmpty) Positioned(left: widget.round ? 0 : 8, bottom: widget.round ? 0 : 28, child: Container(color: C.white.withValues(alpha: .8), padding: const EdgeInsets.fromLTRB(6, 3, 6, 1), child: Text(credit, style: const TextStyle(fontSize: 11, height: 1.2)))),
          Positioned(
            right: 12,
            bottom: widget.round ? 12 : 38,
            child: Column(
              children: [
                if (widget.car != null) FloatBtn(Ph.taxi, 'Show the car', () => _map.move(LatLng(widget.car!.lat, widget.car!.lng), math.max(_map.camera.zoom, 11))),
                if (_moved && widget.onMoved == null) const Gap(10),
                if (_moved && widget.onMoved == null) FloatBtn(Ph.here, 'Show the whole route', _again),
              ],
            ),
          ),
        ],
      ),
    );
    if (!widget.round) return map;
    return ClipRRect(borderRadius: BorderRadius.circular(14), child: SizedBox(height: widget.height, child: map));
  }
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
  const _TownNames(this.cities, {this.hide = const {}});
  final List<Place> cities;
  final Set<String?> hide;
  @override
  Widget build(BuildContext context) {
    final cam = MapCamera.of(context), b = cam.visibleBounds, used = <Rect>[], out = <Marker>[];
    for (final (i, c) in cities.indexed) {
      final p = LatLng(c.lat, c.lng);
      if (!b.contains(p) || hide.contains(c.name)) continue;
      final o = cam.latLngToScreenOffset(p), big = i < 60, r = Rect.fromCenter(center: o, width: c.name.length * (big ? 9.0 : 7.5) + 26, height: 34);
      if (used.any(r.overlaps)) continue;
      used.add(r);
      out.add(Marker(point: p, width: 130, height: 34, child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Container(width: 5, height: 5, decoration: const BoxDecoration(color: Color(0xFF7A7A74), shape: BoxShape.circle)), Text(c.name, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.clip, softWrap: false, style: TextStyle(fontSize: big ? 14.5 : 12.5, height: 1.4, fontWeight: big ? FontWeight.w700 : FontWeight.w600, color: big ? const Color(0xFF3C3C39) : const Color(0xFF6E6E68), shadows: const [Shadow(color: Color(0xFFF4F3EF), blurRadius: 3), Shadow(color: Color(0xFFF4F3EF), blurRadius: 3)]))])));
      if (out.length > 26) break;
    }
    return ExcludeSemantics(child: MarkerLayer(markers: out));
  }
}
