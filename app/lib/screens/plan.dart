import 'package:material_ui/material_ui.dart';

import '../ui.dart';
import 'customer.dart';
import 'requests.dart';

/// Is a price fair? People can check any quote, also from a taxi outside the app.
class FarePage extends StatefulWidget {
  const FarePage({super.key});
  @override
  State<FarePage> createState() => _FarePageState();
}

class _FarePageState extends State<FarePage> {
  final _price = TextEditingController();
  String _type = 'sedan';
  Json? _r;
  String _for = '';

  @override
  void initState() {
    super.initState();
    _price.addListener(() => setState(() {}));
  }

  Future<void> _check() async {
    final app = context.read;
    if (app.from == null || app.to == null) return app.say('Choose where you are going ${app.from == null ? 'from' : 'to'}.', error: true);
    FocusScope.of(context).unfocus();
    await context.attempt(() async {
      final r = obj(await app.backend.call('fare.check', {'from': app.from!.toJson(), 'to': app.to!.toJson(), 'carType': _type, 'price': int.tryParse(_price.text)}));
      setState(() {
        _r = r;
        _for = _key(app);
      });
    });
  }

  String _key(AppState a) => '${a.from?.name}>${a.to?.name}>$_type>${_price.text}';

  @override
  Widget build(BuildContext context) {
    final app = context.app, r = _for == _key(app) ? _r : null;
    return Screen(
      title: 'Is it fair?',
      footer: [Btn('Check the fare', _check, look: r == null ? Look.main : Look.line)],
      children: [
        const Text('Got a price from any taxi? See what this trip normally costs.', style: T.muted),
        const FromTo(),
        Choice(options: const {'hatchback': 'Small', 'sedan': 'Sedan', 'suv': 'SUV', 'tempo': 'Tempo'}, value: _type, onChanged: (v) => setState(() => _type = v)),
        Field('Price you were told (optional)', _price, number: true, max: 6, prefix: '₹', hint: 'For the whole car, one way'),
        if (r != null) _Result(r),
      ],
    );
  }
}

class _Result extends StatelessWidget {
  const _Result(this.r);
  final Json r;
  int _n(String k) => (r[k] as num).toInt();

  @override
  Widget build(BuildContext context) {
    final low = _n('low'), high = _n('high'), price = (r['price'] as num?)?.toInt(), verdict = r['verdict'] as String?, best = r['cheapest'] == null ? null : obj(r['cheapest']), per = (r['perKm'] as List).cast<num>();
    final (title, color) = switch (verdict) {
      'high' => ('${rupees(_n('diff'))} more than usual', C.badSoft),
      'low' => ('${rupees(_n('diff'))} less than usual', C.warm),
      'fair' => ('This is a fair price', C.goodSoft),
      _ => ('${rupees(low)} to ${rupees(high)}', C.fill),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(18)),
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(liveRegion: true, child: Text(title, style: T.hero)),
              Text(verdict == null ? 'Usual one-way price for ${_n('km')} km' : 'Usual price for ${_n('km')} km: ${rupees(low)} to ${rupees(high)}', style: T.small),
              const Gap(18),
              ExcludeSemantics(child: SizedBox(height: 46, width: double.infinity, child: CustomPaint(painter: _Gauge(low, high, price)))),
              const Gap(10),
              Text(switch (verdict) {
                'high' => 'Ask what the price covers. Toll and driver allowance can explain a part of it.',
                'low' => 'Ask what is extra before you say yes: toll, parking, waiting and driver allowance.',
                _ => 'Toll, parking and waiting are often extra. Agree on them before you start.',
              }, style: T.small),
            ],
          ),
        ),
        const Gap(10),
        Text(r['source'] == 'drivers' ? 'From the rates of ${r['drivers']} drivers on DirektCab: ₹${per[0]} to ₹${per[1]} per km.' : 'An estimate with usual one-way rates of ₹${per[0]} to ₹${per[1]} per km.', style: T.muted),
        const Gap(14),
        if (best != null)
          Box(
            color: C.yellow,
            onTap: () => context.open<void>(ResultsPage(from: context.read.from!, to: context.read.to!, people: context.read.people, date: best['date'] as String)),
            child: Row(children: [const Icon(PhF.taxi, size: 32), const Gap(14), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Return cab for ${rupees((best['fare'] as num).toInt())}', style: T.title), Text('On DirektCab, ${inside(dayName(best['date'] as String))}', style: T.small)])), const Icon(Ph.next, size: 20)]),
          )
        else
          Btn('Ask drivers for their price', () => context.open<void>(const PostRequestPage()), look: Look.go),
      ],
    );
  }
}

/// The usual range as a road, with the asked price standing on it.
class _Gauge extends CustomPainter {
  const _Gauge(this.low, this.high, this.price);
  final int low, high;
  final int? price;
  @override
  void paint(Canvas canvas, Size size) {
    final p = price, a = [low, ?p].reduce((x, y) => x < y ? x : y) * .82, b = [high, ?p].reduce((x, y) => x > y ? x : y) * 1.12;
    double x(num v) => (v - a) / (b - a) * size.width;
    const y = 28.0;
    canvas.drawRRect(RRect.fromLTRBR(0, y, size.width, y + 14, const Radius.circular(7)), Paint()..color = const Color(0x1F000000));
    canvas.drawRRect(RRect.fromLTRBR(x(low), y, x(high), y + 14, const Radius.circular(7)), Paint()..color = C.good);
    if (p != null) {
      final m = x(p).clamp(12.0, size.width - 12);
      canvas.drawPath(Path()..moveTo(m - 11, 4)..lineTo(m + 11, 4)..lineTo(m, 22)..close(), Paint()..color = C.ink);
      canvas.drawRect(Rect.fromCenter(center: Offset(m, y + 7), width: 4, height: 22), Paint()..color = C.ink);
    }
  }

  @override
  bool shouldRepaint(_Gauge old) => old.price != price || old.low != low || old.high != high;
}

/// Both directions on one screen. Two cabs that would go back empty cost less than one that waits.
class RoundTripPage extends StatefulWidget {
  const RoundTripPage({super.key});
  @override
  State<RoundTripPage> createState() => _RoundTripPageState();
}

class _RoundTripPageState extends State<RoundTripPage> {
  late String _back = dayFrom(context.read.date, 1);
  Trip? _go, _return;

  @override
  Widget build(BuildContext context) {
    final app = context.app, from = app.from, to = app.to;
    if (_back.compareTo(app.date) < 0) _back = app.date;
    final top = <Widget>[
      const FromTo(),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, (label, date, set)) in [('Going', app.date, (String d) => app.setSearch(date: d)), ('Coming back', _back, (String d) => setState(() => _back = d))].indexed) ...[
            if (i > 0) const Gap(10),
            Expanded(
              child: Box(
                pad: 16,
                onTap: () async {
                  final d = await pickDay(context, date);
                  if (d == null) return;
                  if (i == 1 && d.compareTo(app.date) < 0) return app.say('Choose a day after you go.', error: true);
                  _go = _return = null;
                  set(d);
                },
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: T.muted.copyWith(fontSize: 14)), Text(dayName(date), style: T.title)]),
              ),
            ),
          ],
        ],
      ),
    ];
    if (from == null || to == null) return Screen(title: 'Go and come back', children: [...top, const Text('Choose both places to see cabs for each way.', style: T.muted)]);
    return Load<({List<Trip> go, List<Trip> back})>(
      key: ValueKey('${from.name}>${to.name}>${app.date}>$_back>${app.people}'),
      title: 'Go and come back',
      get: () async {
        final b = context.read.backend;
        Future<List<Trip>> one(Place a, Place z, String d) async => listOf(obj(await b.call('search', {'pickup': a.toJson(), 'drop': z.toJson(), 'people': app.people, 'date': d}))['list'], Trip.of)..sort((x, y) => x.fare.compareTo(y.fare));
        final (g, r) = await (one(from, to, app.date), one(to, from, _back)).wait;
        return (go: g, back: r);
      },
      build: (context, d, again) {
        final g = d.go.where((t) => t.id == _go?.id).firstOrNull ?? d.go.firstOrNull, r = d.back.where((t) => t.id == _return?.id).firstOrNull ?? d.back.firstOrNull;
        final total = g != null && r != null ? g.fare + r.fare : null, usual = g?.usual != null && r?.usual != null ? g!.usual! + r!.usual! : null;
        List<Widget> way(String title, List<Trip> l, Trip? on, void Function(Trip) pick, Place a, Place z) => [
          Heading(title),
          if (l.isEmpty) Box(onTap: () => context.open<void>(const PostRequestPage()), child: const Row(children: [Expanded(child: Text('No cab posted yet. Ask drivers for a price.', style: TextStyle(fontWeight: FontWeight.w600))), Icon(Ph.next, size: 20)])),
          for (final t in l.take(4))
            Semantics(
              button: true,
              selected: t.id == on?.id,
              child: Material(
                color: t.id == on?.id ? C.warm : C.fill,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => setState(() => pick(t)),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                    child: Row(
                      children: [
                        Icon(t.id == on?.id ? Ph.check : Ph.clock, size: 22, color: t.id == on?.id ? C.ink : C.muted),
                        const Gap(12),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(clock(t.fit?.at ?? t.leave), style: T.title), Text('${t.driver!.car}, ${t.driver!.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.muted)])),
                        Fare(t.fare, usual: t.usual),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (on != null) Btn('See this cab', () => context.open<void>(TripPage(id: on.id, pickup: a, drop: z, people: app.people)), look: Look.line),
        ];
        return Screen(
          title: 'Go and come back',
          onRefresh: again,
          gap: 12,
          children: [
            ...top,
            if (total != null)
              Box(
                color: C.ink,
                child: Row(
                  children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('Both ways', style: TextStyle(color: C.yellow, fontWeight: FontWeight.w700)), Text(rupees(total), style: T.hero.copyWith(color: C.white))])),
                    if (usual != null && usual > total) Column(crossAxisAlignment: CrossAxisAlignment.end, children: [Text('Usually ${rupees(usual)}', style: const TextStyle(color: Color(0xFFCFCFCF), fontSize: 15)), Text('You save ${rupees(usual - total)}', style: const TextStyle(color: C.yellow, fontWeight: FontWeight.w700))]),
                  ],
                ),
              ),
            const Gap(4),
            ...way('${from.short} to ${to.short}', d.go, g, (t) => _go = t, from, to),
            const Gap(8),
            ...way('${to.short} to ${from.short}', d.back, r, (t) => _return = t, to, from),
            const Text('You book each cab separately. The two drivers can be different.', style: T.muted),
          ],
        );
      },
    );
  }
}
