import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../ride_map.dart';
import '../tracking.dart';
import '../ui.dart';

/// Choosing a place: town list on the phone, address search on the map service, GPS, or a pin on the map.
Future<Place?> pickPlace(BuildContext c, String title) => c.open<Place>(PlacePage(title));

/// Where the phone is now, with a name. Explains itself when that is not possible.
Future<Place?> myPlace(BuildContext c) async {
  final app = c.read;
  if (app.backend.preview) {
    app.say('Location works in the installed app. Pick a town here.');
    return null;
  }
  final problem = await Tracking.allow();
  if (problem != null) {
    app.say(problem, error: true);
    return null;
  }
  try {
    final p = await Tracking.here();
    return await app.nameOf(double.parse(p.latitude.toStringAsFixed(5)), double.parse(p.longitude.toStringAsFixed(5)));
  } catch (_) {
    app.say('Could not find your location. Pick a town or use the map.', error: true);
    return null;
  }
}

class PlacePage extends StatefulWidget {
  const PlacePage(this.title, {super.key});
  final String title;
  @override
  State<PlacePage> createState() => _PlacePageState();
}

class _PlacePageState extends State<PlacePage> {
  final _text = TextEditingController();
  List<Place>? _found;
  bool _searching = false, _locating = false;
  Timer? _timer;
  int _turn = 0;

  String get _q => _text.text.trim();

  @override
  void dispose() {
    _timer?.cancel();
    _text.dispose();
    super.dispose();
  }

  List<Place> _towns(AppState app) {
    final q = _q.toLowerCase();
    if (q.isEmpty) return app.cities.take(12).toList();
    return [...app.cities.where((c) => c.name.toLowerCase().startsWith(q)), ...app.cities.where((c) => c.name.toLowerCase().contains(' $q'))].take(8).toList();
  }

  void _typed(String _) {
    _timer?.cancel();
    setState(() => _found = null);
    // Search while typing only when the map service allows it.
    if (context.read.typeahead && _q.length > 2) _timer = Timer(const Duration(milliseconds: 400), _search);
  }

  Future<void> _search() async {
    final q = _q, turn = ++_turn;
    if (q.length < 3) return context.read.say('Type at least 3 letters.', error: true);
    setState(() => _searching = true);
    List<Place>? r;
    await context.attempt(() async => r = listOf(await context.read.backend.call('places', {'q': q}), Place.of));
    if (!mounted || turn != _turn) return;
    setState(() {
      _searching = false;
      _found = q == _q ? r : null;
    });
  }

  Future<void> _here() async {
    setState(() => _locating = true);
    final p = await myPlace(context);
    if (!mounted) return;
    setState(() => _locating = false);
    if (p != null) context.close(p);
  }

  Future<void> _onMap() async {
    final p = await context.open<Place>(const PinPage());
    if (p != null && mounted) context.close(p);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app, towns = _towns(app), found = _found;
    Widget row(Place p) => Line(Ph.pin, p.name, () => context.close(p), text: p.state == p.name ? null : p.state, end: const SizedBox());
    return Scaffold(
      appBar: bar(widget.title),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            Semantics(label: 'Search a place', child: TextField(controller: _text, autofocus: !app.backend.preview, onChanged: _typed, onSubmitted: (_) => _search(), textInputAction: TextInputAction.search, autocorrect: false, decoration: const InputDecoration(hintText: 'Village, town, city or address', prefixIcon: Icon(Ph.search, color: C.ink)))),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: Btn(_locating ? 'Finding…' : 'My location', _locating ? null : _here, look: Look.line, icon: Ph.here, small: true)),
                const SizedBox(width: 10),
                Expanded(child: Btn('Pick on map', _onMap, look: Look.line, icon: Ph.map, small: true)),
              ],
            ),
            const SizedBox(height: 14),
            if (_searching) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator(color: C.ink))),
            if (!_searching && found != null && found.isEmpty) const Empty('Nothing found', 'Try a nearby town, or pick the place on the map.'),
            if (!_searching && found != null && found.isNotEmpty) Lines([for (final p in found) row(p)]),
            if (!_searching && found == null) Lines([for (final p in towns) row(p), if (_q.length > 2) Line(Ph.map, 'Search the full map for "$_q"', _search), if (towns.isEmpty && _q.length < 3) const Line(Ph.info, 'Type at least 3 letters', null)]),
          ],
        ),
      ),
    );
  }
}

class PinPage extends StatefulWidget {
  const PinPage({super.key});
  @override
  State<PinPage> createState() => _PinPageState();
}

class _PinPageState extends State<PinPage> {
  final _map = MapController();
  late final LatLng _start = () {
    final app = context.read, p = app.from ?? app.to;
    return p == null ? const LatLng(28.61, 77.21) : LatLng(p.lat, p.lng);
  }();
  late LatLng _at = _start;

  Future<void> _use() async {
    final p = await context.read.nameOf(double.parse(_at.latitude.toStringAsFixed(5)), double.parse(_at.longitude.toStringAsFixed(5)));
    if (mounted) context.close(p);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: bar('Move the map to your place'),
    body: Stack(
      children: [
        RideMap(controller: _map, center: _start, zoom: 11, round: false, onMoved: (c) => _at = c),
        const IgnorePointer(
          child: Center(
            child: Padding(
              padding: EdgeInsets.only(bottom: 46), // the tip of the pin is the chosen point
              child: Icon(PhF.pin, size: 52, color: C.ink, semanticLabel: 'Chosen place'),
            ),
          ),
        ),
      ],
    ),
    bottomNavigationBar: Footer([Btn('Use this place', _use)]),
  );
}
