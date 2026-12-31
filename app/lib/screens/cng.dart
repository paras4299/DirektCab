import 'dart:async';

import 'package:latlong2/latlong.dart' hide Path;
import 'package:material_ui/material_ui.dart';

import '../ride_map.dart';
import '../tracking.dart';
import '../ui.dart';
import 'customer.dart';
import 'places.dart';

/// A CNG pump with the last word of other drivers.
class Pump {
  Pump.of(Json j)
    : id = j['id'] as String,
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
  final String id, name, address, hours;
  final double lat, lng;
  final double? km, off, price;
  final int? along, wait;
  final bool? gas;
  final String? by;
  final DateTime? saidAt, priceAt;

  SpotLook get look => gas == null ? SpotLook.unknown : gas! ? SpotLook.good : SpotLook.bad;
  String get line => wait == 0 ? 'no line' : wait == 60 ? 'line of an hour or more' : 'about $wait min line';
  String get status => gas == null ? 'No news from drivers yet' : gas! ? 'Has gas, $line' : 'No gas';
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
  bool _busy = true, _gasOnly = false;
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
      setState(() {
        _list = listOf(r['list'], Pump.of);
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

  void _open(Pump p) {
    setState(() => _chosen = p.id);
    _map.currentState?.glide(LatLng(p.lat, p.lng), 14);
    unawaited(
      sheet<void>(context, p.name, (ctx) => [
        if (p.address.isNotEmpty || p.where.isNotEmpty) Text([if (p.address.isNotEmpty) p.address, if (p.where.isNotEmpty) p.where].join('. '), style: T.muted),
        PumpStatus(p, large: true),
        if (p.hours.isNotEmpty) Text('Open: ${p.hours}'),
        Btn('Navigate', () => openMaps(ctx, Uri.https('www.google.com', '/maps/dir/', {'api': '1', 'destination': '${p.lat.toStringAsFixed(6)},${p.lng.toStringAsFixed(6)}', 'travelmode': 'driving', 'dir_action': 'navigate'})), icon: Ph.navigate),
        Btn('I am here. Tell others', () {
          ctx.close();
          _report(p);
        }, look: Look.go, icon: Ph.megaphone),
        Btn('Something is wrong with this pump', () {
          ctx.close();
          _wrong(p);
        }, look: Look.plain),
      ]).whenComplete(() => mounted ? setState(() => _chosen = null) : null),
    );
  }

  void _wrong(Pump p) => sheet<void>(context, 'What is wrong?', (ctx) => [
    for (final (why, label) in const [('closed', 'It is closed for good'), ('place', 'It is not at this place'), ('nocng', 'It has no CNG')])
      Btn(label, () async {
        if (await ctx.act('cng.problem', {'id': p.id, 'why': why}, 'Thank you. We will check it.') && ctx.mounted) ctx.close();
      }, look: Look.line),
  ]);

  void _report(Pump p) {
    final price = TextEditingController();
    bool? gas;
    var wait = 0;
    sheet<void>(context, p.name, (ctx) => [
      StatefulBuilder(
        builder: (_, set) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Is there gas now?', style: T.strong),
            const Gap(10),
            Row(
              children: [
                for (final (i, (v, icon, text)) in const [(true, Ph.check, 'Yes, gas'), (false, Ph.close, 'No gas')].indexed) ...[
                  if (i > 0) const Gap(10),
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: gas == v,
                      child: Material(
                        color: gas != v ? C.fill : v ? C.good : C.bad,
                        borderRadius: BorderRadius.circular(14),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(onTap: () => set(() => gas = v), child: Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Column(children: [Icon(icon, size: 30, color: gas == v ? C.white : C.ink), const Gap(6), Text(text, style: TextStyle(fontWeight: FontWeight.w700, color: gas == v ? C.white : C.ink))]))),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            if (gas == true) ...[
              const Gap(18),
              const Text('How long is the line?', style: T.strong),
              const Gap(10),
              Choice(options: const {0: 'None', 10: '10 min', 30: '30 min', 60: '1 hour'}, value: wait, onChanged: (v) => set(() => wait = v)),
              const Gap(18),
              Field('Price for 1 kg (optional)', price, decimal: true, max: 6, prefix: '₹', hint: 'Like 82.50'),
            ],
            const Gap(18),
            Btn('Tell other drivers', gas == null ? null : () async {
              final app = ctx.read;
              double? lat, lng;
              if (!app.backend.preview) {
                try {
                  if (await Tracking.allowed()) {
                    final at = await Tracking.here();
                    lat = at.latitude;
                    lng = at.longitude;
                  }
                } catch (_) {
                  // The word of the driver counts without it.
                }
              }
              if (!ctx.mounted) return;
              if (await ctx.act('cng.report', {'id': p.id, 'gas': gas, 'wait': wait, 'price': gas! ? double.tryParse(price.text) : null, 'lat': lat, 'lng': lng}, 'Thank you. Other drivers see it now.') && ctx.mounted) {
                ctx.close();
                await _load();
              }
            }, look: Look.go),
          ],
        ),
      ),
    ]);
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
    final app = context.app, l = _gasOnly ? _list.where((p) => p.gas ?? false).toList() : _list, mine = _at?.name == 'You';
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
        spots: [for (final p in l) MapSpot(p.id, p.lat, p.lng, p.look, p.name, () => _open(p))],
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
            PlaceBox('From', _from, () async {
              final p = await pickPlace(context, 'Where from?');
              if (p != null) _from = p;
              await _load();
            }, icon: Ph.pin),
            const Gap(8),
            PlaceBox('To', _to, () async {
              final p = await pickPlace(context, 'Where to?');
              if (p != null) _to = p;
              await _load();
            }),
            const Gap(12),
          ],
        ],
        if (_error != null) Empty(_error!, 'Try again in a moment.', icon: Ph.offline, button: 'Try again', onTap: _load),
        if (_busy && _list.isEmpty) const Padding(padding: EdgeInsets.all(28), child: Center(child: CircularProgressIndicator(color: C.ink))),
        if (_list.isNotEmpty) ...[
          SwitchListTile(contentPadding: EdgeInsets.zero, value: _gasOnly, onChanged: (v) => setState(() => _gasOnly = v), title: const Text('Only pumps with gas now', style: TextStyle(fontWeight: FontWeight.w600)), subtitle: Text(_way ? '${plural(_list.length, 'pump')} on this road' : '${plural(_list.length, 'pump')} nearby', style: T.muted)),
          if (l.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Text('No driver has reported gas in the last 3 hours. Turn the switch off to see all pumps.', style: T.muted)),
          Lines([for (final p in l.take(40)) _PumpRow(p, () => _open(p))]),
        ],
        if (!_busy && _error == null && _list.isEmpty && (!_way || _route != null)) Empty('No pumps on our map here', 'Look in Google Maps. If you know one, add it for other drivers.', icon: Ph.fuel, button: 'Search in Google Maps', onTap: () => openMaps(context, google)),
        const Gap(10),
        Btn('Add a missing pump', _add, look: Look.line, icon: Ph.plus),
        const Gap(10),
        const Text('Gas and line are told by drivers and count for 3 hours. Pump places are partly from OpenStreetMap.', style: T.muted),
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
    final (bg, ink, icon) = switch (p.look) { SpotLook.good => (C.goodSoft, C.good, Ph.check), SpotLook.bad => (C.badSoft, C.bad, Ph.close), SpotLook.unknown => (C.fill, C.muted, Ph.info) };
    if (!large) return Tag(p.gas == null ? 'No news' : p.gas! ? 'Gas, ${p.line}' : 'No gas', color: bg, ink: p.gas == null ? C.ink : ink);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 11),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Icon(icon, size: 28, color: ink),
          const Gap(12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(p.status, style: const TextStyle(fontWeight: FontWeight.w700)), Text(p.saidAt == null ? 'Be the first to tell others' : '${p.by}, ${ago(p.saidAt!)}', style: T.muted)])),
          if (p.price != null) Column(crossAxisAlignment: CrossAxisAlignment.end, children: [Text('₹${p.price!.toStringAsFixed(2)}', style: T.title), Text('per kg, ${ago(p.priceAt!)}', style: T.muted.copyWith(fontSize: 13))]),
        ],
      ),
    );
  }
}

class _PumpRow extends StatelessWidget {
  const _PumpRow(this.p, this.onTap);
  final Pump p;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Row(
          children: [
            Container(width: 46, height: 46, decoration: BoxDecoration(color: spotColor(p.look), borderRadius: BorderRadius.circular(14)), child: const Icon(PhF.fuel, size: 25, color: C.white)),
            const Gap(13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.strong),
                  Text(p.where, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.muted),
                  const Gap(5),
                  Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [PumpStatus(p), if (p.saidAt != null) Text(ago(p.saidAt!), style: T.muted.copyWith(fontSize: 14))]),
                ],
              ),
            ),
            const Gap(8),
            if (p.price != null) Text('₹${p.price!.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.w700)),
            const Gap(6),
            const Icon(Ph.next, size: 18, color: C.muted),
          ],
        ),
      ),
    ),
  );
}
