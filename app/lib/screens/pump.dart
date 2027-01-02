import 'package:material_ui/material_ui.dart';

import '../company.dart';
import '../ride_map.dart';
import '../tracking.dart';
import '../ui.dart';
import 'cng.dart';

/// One pump: gas, price, what drivers think of it, and the way there.
class PumpPage extends StatefulWidget {
  const PumpPage(this.pump, {super.key, this.to, this.onChange});
  final Pump pump;
  final void Function(Pump)? onChange;

  /// Where the driver goes, when the pump is on his way.
  final Place? to;
  @override
  State<PumpPage> createState() => _PumpPageState();
}

class _PumpPageState extends State<PumpPage> {
  late Pump p = widget.pump;
  Json? _info;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _load() : null);
  }

  Future<void> _load() async {
    try {
      final r = obj(await context.read.backend.call('cng.info', {'id': p.id}));
      if (!mounted) return;
      setState(() {
        _info = r;
        _error = null;
        if (r['pump'] != null) p = Pump.fresh(p, obj(r['pump']));
      });
      widget.onChange?.call(p);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  /// Where the driver stands, if he lets us know. His word counts without it.
  Future<Json> _here() async {
    if (context.read.backend.preview) return const {};
    try {
      if (await Tracking.allowed()) {
        final at = await Tracking.here();
        return {'lat': at.latitude, 'lng': at.longitude};
      }
    } catch (_) {
      // No position.
    }
    return const {};
  }

  Future<bool> _send(BuildContext c, String name, Json body) async {
    final at = await _here();
    if (!c.mounted) return false;
    final ok = await c.act(name, {'id': p.id, ...body, ...at}, 'Thank you. Other drivers see it now.');
    if (ok && c.mounted) c.close();
    if (ok && mounted) await _load();
    return ok;
  }

  void _report() {
    final price = TextEditingController(text: p.price?.toStringAsFixed(2));
    bool? gas;
    var wait = 0;
    sheet<void>(context, 'What is it like now?', (ctx) => [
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
                        child: InkWell(
                          onTap: () => set(() => gas = v),
                          child: Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Column(children: [Icon(icon, size: 30, color: gas == v ? C.white : C.ink), const Gap(6), Text(text, style: TextStyle(fontWeight: FontWeight.w700, color: gas == v ? C.white : C.ink))])),
                        ),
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
            Btn('Tell other drivers', gas == null ? null : () => _send(ctx, 'cng.report', {'gas': gas, 'wait': wait, 'price': gas! ? double.tryParse(price.text) : null}), look: Look.go),
          ],
        ),
      ),
    ]);
  }

  void _price() {
    final price = TextEditingController();
    sheet<void>(context, 'Price for 1 kg', (ctx) => [
      Field('New price', price, decimal: true, max: 6, prefix: '₹', hint: 'Like 82.50', autofocus: true),
      Btn('Save price', () => _send(ctx, 'cng.price', {'price': double.tryParse(price.text) ?? 0})),
    ]);
  }

  void _review() {
    final mine = _info?['mine'] as Map?, text = TextEditingController(text: mine?['text'] as String? ?? '');
    var stars = (mine?['stars'] as num? ?? 0).toInt();
    sheet<void>(context, mine == null ? 'Rate this pump' : 'Change your review', (ctx) => [
      StatefulBuilder(
        builder: (_, set) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [for (var i = 1; i <= 5; i++) IconButton(onPressed: () => set(() => stars = i), tooltip: plural(i, 'star'), isSelected: i <= stars, iconSize: 42, icon: Icon(i <= stars ? PhF.star : Ph.star, color: i <= stars ? const Color(0xFFE69A00) : C.muted))],
            ),
            const Gap(14),
            Field('What should other drivers know? (optional)', text, lines: 3, max: 300, hint: 'Pressure, waiting time, staff', caps: TextCapitalization.sentences),
            const Gap(16),
            Btn('Save review', stars == 0 ? null : () => _send(ctx, 'cng.review', {'stars': stars, 'text': text.text})),
          ],
        ),
      ),
    ]);
  }

  void _wrong() => sheet<void>(context, 'What is wrong?', (ctx) => [
    for (final (why, label) in const [('closed', 'It is closed for good'), ('place', 'It is not at this place'), ('nocng', 'It has no CNG')])
      Btn(label, () async {
        if (await ctx.act('cng.problem', {'id': p.id, 'why': why}, 'Thank you. We will check it.') && ctx.mounted) ctx.close();
      }, look: Look.line),
  ]);

  Uri get _way => Uri.https('www.google.com', '/maps/dir/', {'api': '1', 'destination': '${p.lat.toStringAsFixed(6)},${p.lng.toStringAsFixed(6)}', 'travelmode': 'driving', 'dir_action': 'navigate'});
  Uri _via(AppState app) => Uri.https('www.google.com', '/maps/dir/', {'api': '1', 'destination': app.mapsName(widget.to!), 'waypoints': '${p.lat.toStringAsFixed(6)},${p.lng.toStringAsFixed(6)}', 'travelmode': 'driving'});

  Widget _action(IconData icon, String text, VoidCallback go) => Expanded(
    child: Semantics(
      button: true,
      child: InkWell(
        onTap: go,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(children: [Container(width: 52, height: 52, decoration: const BoxDecoration(color: C.fill, shape: BoxShape.circle), child: Icon(icon, size: 24)), const Gap(7), Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w600))]),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final app = context.app, reviews = [for (final r in _info?['reviews'] as List? ?? const []) obj(r)], count = (_info?['count'] as num? ?? p.reviews).toInt(), stars = (_info?['stars'] as num?)?.toDouble() ?? p.stars, prices = [for (final r in _info?['prices'] as List? ?? const []) obj(r)];
    final soft = switch (p.look) { SpotLook.good => C.goodSoft, SpotLook.bad => C.badSoft, SpotLook.unknown => const Color(0xFFE9EDF0), SpotLook.maybe => const Color(0xFFFFF1CC) };
    return Screen(
      onRefresh: _load,
      gap: 20,
      head: Container(
        color: soft,
        child: SafeArea(
          bottom: false,
          child: SizedBox(
            height: 208,
            child: Stack(
              children: [
                Positioned(left: 0, right: 0, bottom: 8, child: ExcludeSemantics(child: Image.asset('assets/images/cng_pump.png', height: 184, fit: BoxFit.contain, filterQuality: FilterQuality.medium))),
                Positioned(left: 14, top: 12, child: FloatBtn(Ph.back, 'Back', () => context.close())),
                Positioned(right: 14, top: 12, child: FloatBtn(Ph.share, 'Share this pump', _share)),
              ],
            ),
          ),
        ),
      ),
      footer: [
        Row(
          children: [
            if (widget.to != null) ...[Expanded(child: Btn('Add as stop', () => openMaps(context, _via(app)), look: Look.line, icon: Ph.plus)), const Gap(10)],
            Expanded(child: Btn('Navigate', () => openMaps(context, _way), icon: Ph.navigate)),
          ],
        ),
      ],
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CompanySign(p.company, size: 60),
            const Gap(14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.name, style: T.head.copyWith(fontSize: 23)),
                  if (p.company.name.isNotEmpty) Text(p.company.name, style: T.muted.copyWith(fontWeight: FontWeight.w600)),
                  const Gap(5),
                  Wrap(spacing: 12, runSpacing: 3, crossAxisAlignment: WrapCrossAlignment.center, children: [if (stars != null) Rating(stars, count) else const Text('No rating yet', style: T.muted), if (p.where.isNotEmpty) Text(p.where, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))]),
                ],
              ),
            ),
          ],
        ),
        if (p.place.isNotEmpty || p.hours.isNotEmpty) Text([if (p.place.isNotEmpty) p.place, if (p.hours.isNotEmpty) 'Open: ${p.hours}'].join('\n')),
        if (_error != null) Text(_error!, style: const TextStyle(color: C.bad)),
        PumpStatus(p, large: true),
        Btn('I am here. Tell others', _report, look: Look.go, icon: Ph.megaphone),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [_action(Ph.star, _info?['mine'] == null ? 'Rate' : 'Your review', _review), _action(Ph.money, 'Price', _price), _action(Ph.share, 'Share', _share), _action(Ph.flag, 'Report', _wrong)]),
        const Divider(),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                const Expanded(child: Text('CNG price', style: T.title)),
                if (p.price != null) Text('₹${p.price!.toStringAsFixed(2)}', style: T.price),
                if (p.price != null) const Text(' per kg', style: T.muted),
              ],
            ),
            Text(p.price == null ? 'No driver has told the price in the last 14 days.' : '${prices.isEmpty ? 'A driver' : prices.first['by']}, ${ago(p.priceAt!)}', style: T.muted),
            const Gap(12),
            if (p.price == null)
              Btn('Add the price', _price, look: Look.line, small: true)
            else
              Row(
                children: [
                  const Expanded(child: Text('Is it still right?', style: T.strong)),
                  Btn('Yes', () async {
                    final at = await _here();
                    if (context.mounted && await context.act('cng.price', {'id': p.id, 'price': p.price, ...at}, 'Thank you. Other drivers see it now.')) await _load();
                  }, look: Look.line, small: true),
                  const Gap(8),
                  Btn('No', _price, look: Look.line, small: true),
                ],
              ),
          ],
        ),
        const Divider(),
        Row(children: [Expanded(child: Text(count == 0 ? 'Reviews' : 'Reviews ($count)', style: T.title)), if (stars != null) ...[const Icon(PhF.star, size: 22, color: Color(0xFFD98E00)), const Gap(5), Text(stars.toStringAsFixed(1), style: T.title)]]),
        if (_info != null && reviews.isEmpty) const Text('No driver has written about this pump yet. Rate it after you filled up.', style: T.muted),
        for (final r in reviews)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Face(name: r['by'] as String? ?? '', size: 38),
                  const Gap(11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(r['me'] == true ? 'You' : r['by'] as String? ?? '', style: const TextStyle(fontWeight: FontWeight.w700, height: 1.25)),
                        Row(children: [for (var i = 0; i < 5; i++) Icon(i < (r['stars'] as num) ? PhF.star : Ph.star, size: 15, color: const Color(0xFFD98E00)), const Gap(8), Text(ago(DateTime.fromMillisecondsSinceEpoch((r['at'] as num).toInt())), style: T.muted.copyWith(fontSize: 14))]),
                      ],
                    ),
                  ),
                ],
              ),
              if ((r['text'] as String? ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 7), child: Text(r['text'] as String)),
            ],
          ),
        if (p.id.startsWith('ola-') || p.id.startsWith('g-')) Text('Place by ${p.id.startsWith('g-') ? 'Google Maps' : 'Ola Maps'}. Gas, price and reviews are by DirektCab drivers.', style: T.muted.copyWith(fontSize: 14)),
      ],
    );
  }

  void _share() => shareText(context, 'CNG pump: ${p.name}${p.place.isEmpty ? '' : ', ${p.place}'}\n${mapsPoint(p.lat, p.lng)}');
}
