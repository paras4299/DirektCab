import 'dart:async';
import 'dart:math' as math;

import 'package:latlong2/latlong.dart' hide Path;
import 'package:material_ui/material_ui.dart';

import '../company.dart';
import '../ride_map.dart';
import '../tracking.dart';
import '../ui.dart';
import 'places.dart';
import 'pump.dart';


/// A CNG pump with the last word of other drivers.
class Pump {
  /// The same pump with newer words of drivers. Name, place and distance stay as they were.
  factory Pump.fresh(Pump p, Json j) => Pump.of({...j, 'id': p.id, 'name': p.name, 'address': p.address, 'hours': p.hours, 'lat': p.lat, 'lng': p.lng, 'km': p.km, 'along': p.along, 'off': p.off, 'company': p.company.key});
  Pump.of(Json j)
    : maybe = j['maybe'] == true,
      company = Company.of(j['company'] as String? ?? ''),
      stars = (j['stars'] as num?)?.toDouble(),
      reviews = (j['reviews'] as num? ?? 0).toInt(),
      id = j['id'] as String,
      name = j['name'] as String,
      address = j['address'] as String? ?? '',
      hours = j['hours'] as String? ?? '',
      lat = (j['lat'] as num).toDouble(),
      lng = (j['lng'] as num).toDouble(),
      km = (j['km'] as num?)?.toDouble(),
      along = (j['along'] as num?)?.toInt(),
      off = (j['off'] as num?)?.toDouble(),
      gas = (j['report'] as Map?)?['gas'] as bool?,
      wait = ((j['report'] as Map?)?['wait'] as num?)?.toInt(),
      by = (j['report'] as Map?)?['by'] as String?,
      saidAt = _at((j['report'] as Map?)?['at']),
      price = ((j['price'] as Map?)?['rs'] as num?)?.toDouble(),
      priceAt = _at((j['price'] as Map?)?['at']);
  static DateTime? _at(dynamic v) => v == null ? null : DateTime.fromMillisecondsSinceEpoch((v as num).toInt());
  /// A petrol pump that Google shows for CNG, but nobody has said yet that it has CNG.
  final bool maybe;
  final Company company;
  final double? stars;
  final int reviews;
  final String id, name, address, hours;
  final double lat, lng;
  final double? km, off, price;
  final int? along, wait;
  final bool? gas;
  final String? by;
  final DateTime? saidAt, priceAt;

  SpotLook get look => maybe ? SpotLook.maybe : gas == null ? SpotLook.unknown : gas! ? SpotLook.good : SpotLook.bad;
  String get line => wait == 0 ? 'no line' : wait == 60 ? 'line of an hour or more' : 'about $wait min line';
  String get status => gas == null ? 'No news from drivers yet' : gas! ? 'Has gas, $line' : 'No gas';
  /// Many pumps have the same name. The address tells them apart.
  String get place => address.toLowerCase().startsWith('${name.toLowerCase()}, ') ? address.substring(name.length + 2) : address;
  String get where => along != null ? 'After $along km${(off ?? 0) >= .5 ? ', ${off!.toStringAsFixed(1)} km off the road' : ', on the road'}' : km != null ? '${km! < 10 ? km!.toStringAsFixed(1) : km!.round()} km away' : '';
}

/// CNG pumps near the driver, or along a road.
class CngPage extends StatefulWidget {
  const CngPage({super.key, this.bookingId, this.from, this.to});

  /// Pumps on the way of this booking.
  final String? bookingId;
  final Place? from, to;
  @override
  State<CngPage> createState() => _CngPageState();
}

class _CngPageState extends State<CngPage> {
  final _map = GlobalKey<RideMapState>();
  late bool _way = widget.bookingId != null;
  late Place? _from = widget.from, _to = widget.to;
  Place? _at;
  RoadRoute? _route;
  List<Pump> _list = const [];
  String? _chosen, _error;
  bool _busy = true, _gasOnly = false, _sureOnly = false;
  double? _within;
  String? _company;
  int _turn = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _way ? _load() : _near() : null);
  }

  /// Starts from where the driver stands. Without location, from his town.
  Future<void> _near() async {
    final app = context.read;
    setState(() {
      _way = false;
      _busy = true;
    });
    if (!app.backend.preview) {
      try {
        if (await Tracking.allowed()) {
          final p = await Tracking.here();
          _at = Place('You', p.latitude, p.longitude);
        }
      } catch (_) {
        // No position. The town will do.
      }
    }
    _at ??= app.me?.driver?.homePlace ?? app.from ?? const Place('Rajkot', 22.2916, 70.7932);
    if (mounted) await _load();
  }

  Future<void> _load() async {
    if (_way && widget.bookingId == null && (_from == null || _to == null)) {
      return setState(() {
        _busy = false;
        _list = const [];
        _route = null;
      });
    }
    final turn = ++_turn, b = context.read.backend;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = obj(await (_way ? b.call('cng.route', widget.bookingId != null ? {'bookingId': widget.bookingId} : {'from': _from!.toJson(), 'to': _to!.toJson()}) : b.call('cng.near', {'lat': _at!.lat, 'lng': _at!.lng})));
      if (!mounted || turn != _turn) return;
      Company.take(context.read, obj(r['companies']), () => mounted ? setState(() {}) : null);
      setState(() {
        _list = listOf(r['list'], Pump.of);
        if (!_list.any((p) => p.company.key == _company)) _company = null;
        _route = _way ? RoadRoute.of(obj(r['route'])) : null;
        _busy = false;
      });
    } on ApiError catch (e) {
      if (!mounted || turn != _turn) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  Future<void> _open(Pump p) async {
    setState(() => _chosen = p.id);
    await context.open<void>(PumpPage(p, to: _way ? _to ?? widget.to : null, onChange: (n) => mounted ? setState(() => _list = [for (final x in _list) x.id == n.id ? n : x]) : null));
    if (mounted) setState(() => _chosen = null);
  }

  Future<void> _add() async {
    final at = await context.open<Place>(PinPage(title: 'Where is the pump?', start: _at));
    if (at == null || !mounted) return;
    final name = TextEditingController();
    await sheet<void>(context, 'New CNG pump', (ctx) => [
      Text(at.name, style: T.muted),
      Field('Name of the pump', name, max: 80, hint: 'Like Gujarat Gas, highway', caps: TextCapitalization.words, autofocus: true),
      const Text('Our team checks it before others see it.', style: T.muted),
      Btn('Send', () async {
        if (await ctx.act('cng.add', {'name': name.text, 'address': at.name, 'lat': at.lat, 'lng': at.lng}, 'Thank you. We will check it soon.') && ctx.mounted) ctx.close();
      }, look: Look.go),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app, sure = _list.where((p) => !p.maybe).toList(), l = _list.where((p) => (!_sureOnly || !p.maybe) && (!_gasOnly || (p.gas ?? false)) && (_way || _within == null || (p.km ?? 0) <= _within!) && (_company == null || p.company.key == _company)).toList(), mine = _at?.name == 'You';
    final google = Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': mine || _at == null ? 'CNG pump near me' : 'CNG pump near ${app.mapsName(_at!).split(',').take(2).join(',')}'});
    return MapSheet(
      start: .52,
      onRefresh: _load,
      map: RideMap(
        key: _map,
        route: _route,
        from: _way ? _from : null,
        to: _way ? _to : null,
        you: _way ? null : _at,
        center: _at == null || _way ? null : LatLng(_at!.lat - .12, _at!.lng),
        zoom: 9.6,
        round: false,
        pad: const EdgeInsets.fromLTRB(60, 130, 96, 60),
        spots: [for (final p in l) MapSpot(p.id, p.lat, p.lng, p.look, p.name, () => _open(p), p.company)],
        chosen: _chosen,
      ),
      top: [FloatBtn(Ph.back, 'Back', () => context.close()), const Spacer(), FloatBtn(Ph.map, 'More pumps in Google Maps', () => openMaps(context, google), text: 'Google Maps')],
      children: [
        Row(children: [const Expanded(child: Text('CNG pumps', style: T.head)), IconButton(tooltip: 'Look again', onPressed: _busy ? null : _load, icon: const Icon(Ph.again))]),
        const Gap(8),
        if (widget.bookingId == null) ...[
          Choice(options: const {false: 'Near me', true: 'On my way'}, value: _way, onChanged: (v) {
            setState(() {
              _way = v;
              _list = const [];
              _from ??= app.from;
              _to ??= app.to;
            });
            v ? _load() : _near();
          }),
          const Gap(12),
          if (_way) ...[
            _Ends(
              from: _from,
              to: _to,
              onFrom: () async {
                final p = await pickPlace(context, 'Where from?');
                if (p != null) _from = p;
                await _load();
              },
              onTo: () async {
                final p = await pickPlace(context, 'Where to?');
                if (p != null) _to = p;
                await _load();
              },
              onSwap: () {
                final a = _from;
                _from = _to;
                _to = a;
                _load();
              },
            ),
            const Gap(12),
          ],
        ],
        if (_error != null) Empty(_error!, 'Try again in a moment.', icon: Ph.offline, button: 'Try again', onTap: _load),
        if (_busy && _list.isEmpty) const Padding(padding: EdgeInsets.all(28), child: Center(child: CircularProgressIndicator(color: C.ink))),
        if (_way && _route != null && _list.isNotEmpty) ...[const Gap(6), _RoadCard(_route!, sure, _open), const Gap(4)],
        if (_list.isNotEmpty) ...[
          _Filters(
            gas: _gasOnly,
            onGas: () => setState(() => _gasOnly = !_gasOnly),
            sure: sure.length == _list.length ? null : _sureOnly,
            onSure: () => setState(() => _sureOnly = !_sureOnly),
            within: _way ? null : _within,
            far: !_way,
            onWithin: (v) => setState(() => _within = _within == v ? null : v),
            company: _company,
            companies: {for (final p in _list) if (p.company.key.isNotEmpty) p.company}.toList(),
            onCompany: (k) => setState(() => _company = _company == k ? null : k),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 2),
            child: Text(l.length == _list.length ? sure.length == l.length ? plural(l.length, 'pump') : '${plural(sure.length, 'CNG pump')}, ${l.length - sure.length} not confirmed' : '${l.length} of ${plural(_list.length, 'pump')}', style: T.title),
          ),
          if (l.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(_gasOnly ? 'No driver has reported gas here in the last 3 hours. Turn off "Gas now" to see all pumps.' : 'No pump fits. Turn a filter off to see more.', style: T.muted)),
          if (_way && _route != null && l.isNotEmpty) _Timeline(_route!, _from ?? widget.from, _to ?? widget.to, l, _open) else Lines([for (final p in l) _PumpRow(p, () => _open(p))]),
        ],
        if (!_busy && _error == null && _list.isEmpty && (!_way || _route != null)) Empty('No pumps on our map here', 'Look in Google Maps. If you know one, add it for other drivers.', icon: Ph.fuel, button: 'Search in Google Maps', onTap: () => openMaps(context, google)),
        const Gap(10),
        Btn('Add a missing pump', _add, look: Look.line, icon: Ph.plus),
        const Gap(10),
        const Text('Gas and line are told by drivers and count for 3 hours. Pump places are from drivers, Ola Maps, Google Maps and OpenStreetMap contributors. Some may be missing or closed.', style: T.muted),
      ],
    );
  }
}

class PumpStatus extends StatelessWidget {
  const PumpStatus(this.p, {super.key, this.large = false});
  final Pump p;
  final bool large;
  @override
  Widget build(BuildContext context) {
    final (bg, ink, icon) = switch (p.look) { SpotLook.good => (C.goodSoft, C.good, Ph.check), SpotLook.bad => (C.badSoft, C.bad, Ph.close), SpotLook.unknown => (C.fill, C.muted, Ph.info), SpotLook.maybe => (const Color(0xFFFFF1CC), C.ink, Ph.warning) };
    if (!large) return Tag(p.maybe ? 'CNG not confirmed' : p.gas == null ? 'No news' : p.gas! ? 'Gas, ${p.line}' : 'No gas', color: bg, ink: p.gas == null ? C.ink : ink);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 11),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Icon(icon, size: 28, color: ink),
          const Gap(12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(p.maybe ? 'CNG is not confirmed here' : p.status, style: const TextStyle(fontWeight: FontWeight.w700)), Text(p.maybe ? 'It may be a petrol pump without CNG. Do not rely on it with an empty tank.' : p.saidAt == null ? 'Be the first to tell others' : '${p.by}, ${ago(p.saidAt!)}', style: T.muted)])),
        ],
      ),
    );
  }
}

class _PumpRow extends StatelessWidget {
  const _PumpRow(this.p, this.onTap, {this.time});
  final Pump p;
  final VoidCallback onTap;

  /// When the driver passes the pump. Only on a route.
  final String? time;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Sign(p, size: time == null ? 56 : 50),
            const Gap(13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, height: 1.25)),
                  if (p.place.isNotEmpty) Text(p.place, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.muted),
                  if (time == null || (p.off ?? 0) >= .5) Text(time == null ? p.where : '${p.off!.toStringAsFixed(1)} km off the road', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.muted.copyWith(color: C.ink)),
                  const Gap(6),
                  Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [PumpStatus(p), if (p.stars != null) Rating(p.stars!, p.reviews), if (p.saidAt != null) Text(ago(p.saidAt!), style: T.muted.copyWith(fontSize: 14))]),
                ],
              ),
            ),
            const Gap(8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (time != null) Text(time!, style: const TextStyle(fontSize: 15, height: 1.35, fontWeight: FontWeight.w600)),
                if (p.price != null) Text('₹${p.price!.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.w800, height: 1.35)),
                if (p.price != null) Text('per kg', style: T.muted.copyWith(fontSize: 13, height: 1.2)),
                if (time == null && p.price == null) const Padding(padding: EdgeInsets.only(top: 3), child: Icon(Ph.next, size: 18, color: C.muted)),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

/// The company, with a small sign for gas or no gas.
class _Sign extends StatelessWidget {
  const _Sign(this.p, {required this.size});
  final Pump p;
  final double size;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          CompanySign(p.company, size: size),
          if (p.gas != null)
            Positioned(
              right: -4,
              bottom: -4,
              child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(color: spotColor(p.look), shape: BoxShape.circle, border: Border.all(color: C.white, width: 2.5)),
                child: Icon(p.gas! ? Ph.check : Ph.close, size: 13, color: C.white),
              ),
            ),
        ],
      ),
    ),
  );
}

class Rating extends StatelessWidget {
  const Rating(this.stars, this.count, {super.key});
  final double stars;
  final int count;
  @override
  Widget build(BuildContext context) => Semantics(
    label: '$stars of 5 stars from ${plural(count, 'driver')}',
    excludeSemantics: true,
    child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(PhF.star, size: 16, color: Color(0xFFD98E00)), const Gap(4), Text('${stars.toStringAsFixed(1)} ($count)', style: const TextStyle(fontSize: 15, height: 1.3, fontWeight: FontWeight.w600))]),
  );
}

class _Filters extends StatelessWidget {
  const _Filters({required this.gas, required this.onGas, required this.sure, required this.onSure, required this.within, required this.far, required this.onWithin, required this.company, required this.companies, required this.onCompany});
  final bool gas, far;
  final VoidCallback onGas, onSure;

  /// Null when every pump is known to have CNG.
  final bool? sure;
  final double? within;
  final void Function(double) onWithin;
  final String? company;
  final List<Company> companies;
  final void Function(String) onCompany;

  Widget _chip(String text, bool on, VoidCallback go, {Widget? sign}) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: Semantics(
      button: true,
      selected: on,
      child: Material(
        color: on ? C.ink : C.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: on ? C.ink : const Color(0xFFCFCFCF))),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: go,
          child: Container(
            constraints: const BoxConstraints(minHeight: 46),
            padding: const EdgeInsets.symmetric(horizontal: 13),
            alignment: Alignment.center,
            child: Row(children: [if (sign != null) ...[sign, const Gap(8)], Padding(padding: const EdgeInsets.only(top: 2), child: Text(text, style: TextStyle(fontSize: 16, height: 1.2, fontWeight: FontWeight.w600, color: on ? C.white : C.ink)))]),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: ListView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      children: [
        _chip('Gas now', gas, onGas, sign: Icon(gas ? Ph.check : PhF.fuel, size: 19, color: gas ? C.white : C.good)),
        if (sure != null) _chip('Sure CNG only', sure!, onSure),
        if (far) for (final v in const [5.0, 10.0, 25.0]) _chip('${v.round()} km', within == v, () => onWithin(v)),
        if (companies.length > 1) for (final c in companies) _chip(c.name.isEmpty ? c.short : c.name, company == c.key, () => onCompany(c.key), sign: CompanySign(c, size: 24)),
      ],
    ),
  );
}

/// Start and end in one box, joined by a line, with a button that turns the way round.
class _Ends extends StatelessWidget {
  const _Ends({required this.from, required this.to, required this.onFrom, required this.onTo, required this.onSwap});
  final Place? from, to;
  final VoidCallback onFrom, onTo, onSwap;

  Widget _side(String label, Place? p, VoidCallback go) => Semantics(
    button: true,
    child: InkWell(
      onTap: go,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(46, 10, 62, 8),
        child: SizedBox(
          width: double.infinity,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: T.muted.copyWith(fontSize: 14, height: 1.2)),
              Text(p?.name ?? 'Choose a place', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, height: 1.3, fontWeight: FontWeight.w700, color: p == null ? const Color(0xFF707070) : C.ink)),
            ],
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Material(
    color: C.fill,
    borderRadius: BorderRadius.circular(16),
    clipBehavior: Clip.antiAlias,
    child: Stack(
      children: [
        Column(children: [_side('From', from, onFrom), const Divider(indent: 46, endIndent: 62), _side('To', to, onTo)]),
        const Positioned(left: 21, top: 38, bottom: 38, width: 3, child: ColoredBox(color: C.ink)),
        const Positioned(left: 15, top: 24, child: _Stop(start: true)),
        const Positioned(left: 15, bottom: 24, child: _Stop(start: false)),
        Positioned(right: 8, top: 0, bottom: 0, child: Center(child: IconButton(onPressed: from == null || to == null ? null : onSwap, tooltip: 'Turn the way round', icon: const Icon(Ph.swap, size: 22), style: IconButton.styleFrom(backgroundColor: C.white, minimumSize: const Size(44, 44))))),
      ],
    ),
  );
}

/// The same signs for start and end as on the map.
class _Stop extends StatelessWidget {
  const _Stop({required this.start});
  final bool start;
  @override
  Widget build(BuildContext context) => Container(width: 15, height: 15, decoration: BoxDecoration(color: start ? C.white : C.yellow, shape: start ? BoxShape.circle : BoxShape.rectangle, border: Border.all(color: C.ink, width: 3.5)));
}

/// The whole road at a glance: length, time, where the pumps are and the longest part without one.
class _RoadCard extends StatelessWidget {
  const _RoadCard(this.route, this.list, this.onOpen);
  final RoadRoute route;
  final List<Pump> list;
  final void Function(Pump) onOpen;

  @override
  Widget build(BuildContext context) {
    var gap = 0, after = 0;
    final stops = [0, for (final p in list) p.along ?? 0, route.km];
    for (var i = 1; i < stops.length; i++) {
      if (stops[i] - stops[i - 1] > gap) {
        gap = stops[i] - stops[i - 1];
        after = i - 1;
      }
    }
    final gas = list.where((p) => p.gas ?? false).length;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 13),
      decoration: BoxDecoration(color: C.sign, borderRadius: BorderRadius.circular(18)),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: C.white),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(child: Text('${route.km} km', style: const TextStyle(fontSize: 28, height: 1.1, fontWeight: FontWeight.w800, letterSpacing: -.6))),
                Text(duration(route.minutes), style: const TextStyle(fontSize: 18, height: 1.3, fontWeight: FontWeight.w700)),
              ],
            ),
            const Gap(12),
            Semantics(
              label: '${plural(list.length, 'pump')} along ${route.km} km',
              child: LayoutBuilder(
                builder: (_, box) => GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: list.isEmpty ? null : (d) {
                    final km = (d.localPosition.dx - 12) / (box.maxWidth - 24) * route.km;
                    onOpen(list.reduce((a, b) => ((a.along ?? 0) - km).abs() <= ((b.along ?? 0) - km).abs() ? a : b));
                  },
                  child: CustomPaint(size: Size(box.maxWidth, 40), painter: _Strip(route.km, [for (final p in list) (p.along ?? 0, p.look)])),
                ),
              ),
            ),
            const Gap(8),
            Text(gas == 0 ? '${plural(list.length, 'pump')} on this road' : '${plural(list.length, 'pump')} on this road, $gas with gas now', style: const TextStyle(fontWeight: FontWeight.w700, height: 1.3)),
            if (gap >= 40) Text(after == 0 ? 'No pump on our list for the first $gap km.' : after == list.length ? 'No pump on our list for the last $gap km.' : 'Longest part without a pump: $gap km, after ${list[after - 1].name}.', style: const TextStyle(fontSize: 15, height: 1.4)),
          ],
        ),
      ),
    );
  }
}

class _Strip extends CustomPainter {
  const _Strip(this.km, this.pumps);
  final int km;
  final List<(int, SpotLook)> pumps;
  @override
  void paint(Canvas canvas, Size s) {
    final y = s.height / 2, l = s.width - 24;
    canvas.drawLine(Offset(12, y), Offset(12 + l, y), Paint()..color = C.white..strokeWidth = 5..strokeCap = StrokeCap.round);
    // Far too many pumps for the width show as smaller dots, not as a heap of icons.
    final small = pumps.length > l / 26;
    for (final (at, look) in pumps) {
      final m = Offset(12 + l * (km == 0 ? 0 : (at / km).clamp(0.0, 1.0)), y), r = small ? 7.0 : 13.0;
      canvas
        ..drawCircle(m, r, Paint()..color = C.white)
        ..drawCircle(m, r - 2.5, Paint()..color = look == SpotLook.good ? const Color(0xFF12A05F) : spotColor(look));
      if (!small) {
        final t = TextPainter(text: TextSpan(text: String.fromCharCode(PhF.fuel.codePoint), style: TextStyle(fontFamily: PhF.fuel.fontFamily, fontSize: 13, color: C.white)), textDirection: TextDirection.ltr)..layout();
        t.paint(canvas, m - Offset(t.width / 2, t.height / 2));
      }
    }
    void end(double x, bool start) {
      final o = Rect.fromCenter(center: Offset(x, y), width: 15, height: 15);
      start ? canvas.drawOval(o, Paint()..color = C.ink) : canvas.drawRect(o, Paint()..color = C.ink);
      start ? canvas.drawOval(o.deflate(3.5), Paint()..color = C.white) : canvas.drawRect(o.deflate(3.5), Paint()..color = C.yellow);
    }

    end(8, true);
    end(16 + l, false);
  }

  @override
  bool shouldRepaint(_Strip old) => old.km != km || old.pumps.length != pumps.length || old.pumps.indexed.any((e) => e.$2 != pumps[e.$1]);
}

/// Start, pumps and end in the order of the drive, with the way between them and the time of day.
class _Timeline extends StatelessWidget {
  const _Timeline(this.route, this.from, this.to, this.list, this.onOpen);
  final RoadRoute route;
  final Place? from, to;
  final List<Pump> list;
  final void Function(Pump) onOpen;

  int _min(int km) => route.km == 0 ? 0 : (route.minutes * km / route.km).round();
  Widget _rail(Widget child, {double top = 0, double bottom = 0, Widget? sign}) => Stack(
    children: [
      Positioned(left: 9, top: top, bottom: bottom, width: 3, child: const ColoredBox(color: C.ink)),
      Padding(padding: const EdgeInsets.only(left: 32), child: child),
      ?sign,
    ],
  );

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    String at(int km) => clock(now.add(Duration(minutes: _min(km))));
    Widget leg(int a, int b) => _rail(
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            const Icon(PhF.taxi, size: 18, color: C.muted),
            const Gap(8),
            Text(b - a < 1 ? 'Less than 1 km' : '${b - a} km, ${duration(math.max(1, _min(b) - _min(a)))}', style: T.muted.copyWith(fontWeight: FontWeight.w600)),
            const Gap(12),
            const Expanded(child: Divider()),
          ],
        ),
      ),
    );
    Widget end(Place? p, String time, {required bool start}) => _rail(
      SizedBox(
        height: 44,
        child: Row(children: [Expanded(child: Text(p?.short ?? (start ? 'Start' : 'End'), maxLines: 1, overflow: TextOverflow.ellipsis, style: T.title)), const Gap(8), Text(time, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))]),
      ),
      top: start ? 22 : 0,
      bottom: start ? 0 : 22,
      sign: Positioned(left: 3, top: 14, child: _Stop(start: start)),
    );
    var last = 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Times if you leave now, without stops', style: T.muted),
        const Gap(6),
        end(from, at(0), start: true),
        for (final p in list) ...[
          leg(last, last = math.max(last, p.along ?? 0)),
          _rail(
            _PumpRow(p, () => onOpen(p), time: at(p.along ?? 0)),
            sign: Positioned(left: 0, top: 30, child: Container(width: 21, height: 21, decoration: BoxDecoration(color: spotColor(p.look), shape: BoxShape.circle, border: Border.all(color: C.white, width: 3)))),
          ),
        ],
        leg(last, route.km),
        end(to, at(route.km), start: false),
      ],
    );
  }
}
