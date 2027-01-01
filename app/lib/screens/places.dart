import 'dart:async';

import 'package:material_ui/material_ui.dart';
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

/// Typing a place: towns from the phone at once, streets and landmarks from the server a moment later.
mixin PlaceSearch<W extends StatefulWidget> on State<W> {
  final text = TextEditingController();
  List<Place> more = const [];
  List<Place>? found;
  bool searching = false;
  Timer? _timer;
  int _turn = 0;

  String get typed => text.text.trim();
  List<Place> towns({int max = 8}) => context.read.townsLike(typed, max: max, near: context.read.from);

  @override
  void dispose() {
    _timer?.cancel();
    text.dispose();
    super.dispose();
  }

  void onTyped(String _) {
    _timer?.cancel();
    _turn++;
    setState(() {
      found = null;
      more = const [];
      searching = false;
    });
    if (typed.length > 2) _timer = Timer(const Duration(milliseconds: 350), _suggest);
  }

  /// Places near the start that is already chosen come first.
  Json? _near() {
    final p = context.read.from;
    return p == null ? null : {'lat': p.lat, 'lng': p.lng};
  }

  /// The point of a suggestion. Google gives it only for the one that was chosen.
  Future<Place?> resolve(Place p) async {
    if (p.pid == null) return p;
    Place? r;
    await context.attempt(() async => r = Place.of(obj(await context.read.backend.call('place.pick', {'pid': p.pid, 'name': p.name}))));
    return r;
  }

  bool get byGoogle => hits.any((p) => p.pid != null);

  Future<void> _suggest() async {
    final q = typed, turn = ++_turn;
    try {
      final l = listOf(await context.read.backend.call('suggest', {'q': q, 'v': 2, ...?_near()}), Place.of);
      if (mounted && turn == _turn) setState(() => more = l);
    } catch (_) {
      // The list of towns is still there.
    }
  }

  Future<void> searchAll() async {
    final q = typed, turn = ++_turn;
    if (q.length < 3) return context.read.say('Type at least 3 letters.', error: true);
    setState(() => searching = true);
    List<Place>? r;
    await context.attempt(() async => r = listOf(await context.read.backend.call('places', {'q': q, 'v': 2}), Place.of));
    if (!mounted || turn != _turn) return;
    setState(() {
      searching = false;
      found = r;
    });
  }

  /// All suggestions, each place once.
  List<Place> get hits {
    if (found != null) return found!;
    final l = towns(), seen = {for (final p in l) p.short.toLowerCase()};
    return [...l, for (final p in more) if (seen.add(p.name.toLowerCase()) && !l.any((t) => t.short.toLowerCase() == p.short.toLowerCase() && (p.pid != null ? p.name.toLowerCase().contains((t.state ?? '-').toLowerCase()) && p.name.split(',').length < 3 : (t.lat - p.lat).abs() < .1 && (t.lng - p.lng).abs() < .1))) p];
  }
}

class _Hit extends StatelessWidget {
  const _Hit(this.p, this.onTap);
  final Place p;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final rest = p.name.split(',').skip(1).join(',').trim();
    return Line(Ph.pin, p.short, onTap, text: rest.isNotEmpty ? rest : p.state == p.name ? null : p.state, end: const SizedBox());
  }
}

/// Google asks for its name next to its suggestions.
class _ByGoogle extends StatelessWidget {
  const _ByGoogle();
  @override
  Widget build(BuildContext context) => const Padding(padding: EdgeInsets.only(top: 12), child: Text('Google Maps', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Color(0xFF5E5E5E))));
}

class PlacePage extends StatefulWidget {
  const PlacePage(this.title, {super.key});
  final String title;
  @override
  State<PlacePage> createState() => _PlacePageState();
}

class _PlacePageState extends State<PlacePage> with PlaceSearch {
  bool _locating = false;

  Future<void> _here() async {
    setState(() => _locating = true);
    final p = await myPlace(context);
    if (!mounted) return;
    setState(() => _locating = false);
    if (p != null) context.close(p);
  }

  Future<void> _take(Place p) async {
    final r = await resolve(p);
    if (r != null && mounted) context.close(r);
  }

  Future<void> _onMap([Place? at]) async {
    final p = await context.open<Place>(PinPage(title: widget.title, start: at));
    if (p != null && mounted) context.close(p);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app, l = hits, last = typed.isEmpty ? [app.from, app.to].nonNulls.toList() : const <Place>[];
    return Scaffold(
      appBar: bar(widget.title),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            Semantics(label: 'Search a place', child: TextField(controller: text, autofocus: !app.backend.preview, onChanged: onTyped, onSubmitted: (_) => searchAll(), textInputAction: TextInputAction.search, autocorrect: false, decoration: InputDecoration(hintText: 'Village, town, city or address', prefixIcon: const Icon(Ph.search, color: C.ink), suffixIcon: typed.isEmpty ? null : IconButton(tooltip: 'Clear', icon: const Icon(Ph.close, color: C.ink, size: 20), onPressed: () { text.clear(); onTyped(''); })))),
            const SizedBox(height: 6),
            Lines([
              Line(Ph.here, _locating ? 'Finding you…' : 'Use my location', _locating ? null : _here, end: const SizedBox()),
              Line(Ph.map, 'Choose on the map', _onMap, text: 'Search and move the pin to your door'),
            ]),
            const Gap(16),
            if (last.isNotEmpty) ...[const Heading('Used before'), Lines([for (final p in last) _Hit(p, () => context.close(p))]), const Gap(16)],
            if (typed.isEmpty) const Heading('Large cities'),
            if (searching) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator(color: C.ink))),
            if (!searching && l.isEmpty) Empty(typed.length < 3 && found == null ? 'Type at least 3 letters' : 'Nothing found', 'Try a nearby town, or choose the place on the map.', button: 'Choose on the map', onTap: _onMap),
            if (!searching)
              Lines([
                for (final p in l) _Hit(p, () => _take(p)),
                if (typed.length > 2 && found == null) Line(Ph.search, 'Search all of India for "$typed"', searchAll),
              ]),
            if (!searching && byGoogle) const _ByGoogle(),
          ],
        ),
      ),
    );
  }
}

/// The map with a fixed pin in the middle. Search on top, the name of the place below.
class PinPage extends StatefulWidget {
  const PinPage({super.key, this.title = 'Choose the place', this.start});
  final String title;
  final Place? start;
  @override
  State<PinPage> createState() => _PinPageState();
}

class _PinPageState extends State<PinPage> with PlaceSearch {
  final _map = GlobalKey<RideMapState>(), _focus = FocusNode();
  late final LatLng _start = () {
    final app = context.read, p = widget.start ?? app.from ?? app.to;
    return p == null ? const LatLng(22.6, 77.4) : LatLng(p.lat, p.lng);
  }();
  late LatLng _at = _start;
  Place? _place;
  bool _naming = false, _lift = false;
  Timer? _name;
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _still(_start) : null);
  }

  @override
  void dispose() {
    _name?.cancel();
    _focus.dispose();
    super.dispose();
  }

  void _moved(LatLng c) {
    _at = c;
    if (!_lift) setState(() => _lift = true);
  }

  /// Shows the nearest town at once, and the exact name when the server knows it.
  void _still(LatLng c) {
    _at = c;
    _name?.cancel();
    final turn = ++_asked, app = context.read, lat = double.parse(c.latitude.toStringAsFixed(5)), lng = double.parse(c.longitude.toStringAsFixed(5));
    if (_place != null && (_place!.lat - lat).abs() < .00002 && (_place!.lng - lng).abs() < .00002) return setState(() => _lift = false);
    setState(() {
      _lift = false;
      _naming = true;
      _place = Place(app.nearest(lat, lng), lat, lng);
    });
    _name = Timer(const Duration(milliseconds: 600), () async {
      final p = await app.nameOf(lat, lng);
      if (mounted && turn == _asked) {
        setState(() {
          _place = p;
          _naming = false;
        });
      }
    });
  }

  Future<void> _choose(Place hit) async {
    _focus.unfocus();
    final p = await resolve(hit);
    if (p == null || !mounted) return;
    text.text = p.short;
    _asked++;
    _name?.cancel();
    setState(() {
      _place = p;
      _naming = false;
      found = null;
      more = const [];
    });
    _map.currentState?.glide(LatLng(p.lat, p.lng), 15);
  }

  Future<void> _use() async {
    final p = _place;
    if (p != null && !_naming) return context.close(p);
    final named = await context.read.nameOf(double.parse(_at.latitude.toStringAsFixed(5)), double.parse(_at.longitude.toStringAsFixed(5)));
    if (mounted) context.close(named);
  }

  @override
  Widget build(BuildContext context) {
    final p = _place, open = _focus.hasFocus && typed.isNotEmpty, l = open ? hits : const <Place>[], rest = p?.name.split(',').skip(1).join(',').trim() ?? '';
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          Positioned.fill(child: RideMap(key: _map, center: _start, zoom: widget.start == null && context.read.from == null ? 5 : 13, round: false, onMoved: _moved, onStill: _still)),
          IgnorePointer(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 52), // the tip of the pin is the chosen point
                child: AnimatedSlide(offset: Offset(0, _lift ? -.22 : 0), duration: const Duration(milliseconds: 140), curve: Curves.easeOut, child: const Icon(PhF.pin, size: 56, color: C.ink, semanticLabel: 'Chosen place', shadows: [Shadow(color: Color(0x66000000), blurRadius: 10, offset: Offset(0, 4)), Shadow(color: C.white, blurRadius: 2)])),
              ),
            ),
          ),
          IgnorePointer(child: Center(child: Container(width: 9, height: 5, decoration: BoxDecoration(color: const Color(0x80000000), borderRadius: BorderRadius.circular(5))))),
          Positioned(
            left: 14,
            right: 14,
            top: MediaQuery.paddingOf(context).top + 10,
            child: Material(
              color: C.white,
              elevation: 4,
              shadowColor: const Color(0x80000000),
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Gap(4),
                      IconButton(tooltip: 'Back', icon: const Icon(Ph.back, size: 25), onPressed: () => context.close()),
                      Expanded(child: Semantics(label: 'Search a place', child: TextField(controller: text, focusNode: _focus, onChanged: onTyped, onSubmitted: (_) => l.isEmpty ? searchAll() : _choose(l.first), textInputAction: TextInputAction.search, autocorrect: false, decoration: const InputDecoration(hintText: 'Search a place', filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, contentPadding: EdgeInsets.fromLTRB(4, 18, 4, 14))))),
                      if (typed.isNotEmpty) IconButton(tooltip: 'Clear', icon: const Icon(Ph.close, size: 20), onPressed: () { text.clear(); onTyped(''); _focus.requestFocus(); }) else const Padding(padding: EdgeInsets.only(right: 16), child: Icon(Ph.search, size: 23)),
                    ],
                  ),
                  if (open)
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: (MediaQuery.sizeOf(context).height - MediaQuery.viewInsetsOf(context).bottom - 170).clamp(120, 420)),
                      child: ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                        children: [
                          const Divider(),
                          if (searching) const Padding(padding: EdgeInsets.all(18), child: Center(child: CircularProgressIndicator(color: C.ink))) else Lines([for (final p in l) _Hit(p, () => _choose(p)), if (typed.length > 2 && found == null) Line(Ph.search, 'Search all of India for "$typed"', searchAll), if (l.isEmpty && (found != null || typed.length < 3)) Line(Ph.info, found != null ? 'Nothing found. Move the map instead.' : 'Type at least 3 letters', null)]),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: Footer([
        Row(
          children: [
            const Icon(PhF.pin, size: 28),
            const Gap(12),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 160),
                layoutBuilder: (now, old) => Stack(alignment: Alignment.centerLeft, children: [...old, ?now]),
                child: Column(key: ValueKey(p?.name), crossAxisAlignment: CrossAxisAlignment.start, children: [Text(_lift ? 'Move the map to your place' : p?.short ?? 'Finding the name…', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.title), Text(_lift ? 'The pin shows the exact point' : rest.isEmpty ? (_naming ? 'Finding the exact address…' : 'Tap below to use this point') : rest, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.muted)]),
              ),
            ),
          ],
        ),
        Btn('Use this place', _use, look: Look.go),
      ]),
    );
  }
}
