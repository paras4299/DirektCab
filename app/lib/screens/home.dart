import 'package:material_ui/material_ui.dart';

import '../ui.dart';
import 'customer.dart';
import 'places.dart';
import 'plan.dart';
import 'requests.dart';

/// Where cabs go from here, and the lowest fare.
class _Way {
  _Way.of(Json j) : to = Place.of(obj(j['to'])), km = (j['km'] as num).toInt(), min = (j['min'] as num?)?.toInt(), count = (j['count'] as num).toInt(), at = j['at'] == null ? null : DateTime.fromMillisecondsSinceEpoch((j['at'] as num).toInt());
  final Place to;
  final int km, count;
  final int? min;
  final DateTime? at;
}

typedef _Home = ({List<Trip> deals, List<Booking> active, List<CabRequest> requests, List<_Way> board, List<Json> week, List<({Place from, Place to})> recent, List<Driver> near});

/// The first page for customers: say where you go, tap one button.
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app, at = app.from;
    Place? town(String n) => app.cities.where((c) => c.name == n).firstOrNull;
    return Load<_Home>(
      key: ValueKey('${at?.name}>${app.to?.name}'),
      title: 'DirektCab',
      get: () async {
        final b = context.read.backend, near = at == null ? Future<dynamic>.value(const []) : b.call('drivers.near', {'place': at.toJson()}).catchError((Object _) => const []);
        final r = obj(await b.call('home', {'place': ?at?.toJson(), 'to': ?app.to?.toJson()}));
        return (
          deals: listOf(r['deals'], Trip.of),
          active: listOf(r['active'], Booking.of),
          requests: listOf(r['requests'], CabRequest.of),
          board: listOf(r['board'], _Way.of),
          week: listOf(r['week'], (j) => j),
          near: listOf(await near, Driver.of),
          recent: [
            for (final x in listOf(r['recent'], (j) => j))
              if ((town(x['from'] as String), town(x['to'] as String)) case (final Place a, final Place b)) (from: a, to: b),
          ],
        );
      },
      build: (context, d, again) {
        final me = app.me, news = me?.settings.announcement ?? '';
        final parts = <Widget>[
          if (news.isNotEmpty) News(news),
          for (final b in d.active) ActiveCard(b),
          for (final r in d.requests) RequestCard(r),
          const _Cars(),
          const IconSteps([(PhF.cash, 'Pay ₹0 now, pay the driver'), (PhF.checked, 'Drivers checked by us'), (PhF.phone, 'Talk to the driver')]),
          _Tiles(requests: me?.settings.requests ?? true),
          if (d.near.isNotEmpty) _Near(d.near, at!),
          if (d.week.any((x) => x['min'] != null)) _Week(from: at!, to: app.to!, week: d.week),
          if (d.board.isNotEmpty) _Board(at!, d.board),
          if (d.deals.isNotEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Heading(at == null ? 'Leaving soon' : 'Next cabs through ${at.short}'),
                for (final (i, t) in d.deals.take(5).indexed) ...[if (i > 0) const Divider(), TripRow(t, () => context.open<void>(TripPage(id: t.id, pickup: at ?? t.from, drop: t.to, people: 1)), when: t.when, showDay: true)],
              ],
            ),
        ];
        return Scaffold(
          body: RefreshIndicator(
            onRefresh: again,
            color: C.ink,
            edgeOffset: MediaQuery.paddingOf(context).top,
            child: ListView(
              padding: const EdgeInsets.only(bottom: 36),
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                HomeTop(title: 'Hello, ${(me?.name ?? '').split(' ').first}', sub: 'Where do you want to go?', child: _Search(d.recent)),
                for (final (i, w) in parts.indexed) Padding(padding: EdgeInsets.fromLTRB(20, i == 0 ? 22 : w is ActiveCard || w is RequestCard || w is _Tiles ? 14 : w is IconSteps ? 22 : 30, 20, 0), child: Settle(step: i, child: w)),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A message that the DirektCab team puts on everybody's home screen.
class News extends StatelessWidget {
  const News(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Box(color: C.warm, pad: 14, child: Row(children: [const Icon(PhF.megaphone, size: 25), const Gap(12), Expanded(child: Text(text, style: const TextStyle(fontSize: 16, height: 1.35, fontWeight: FontWeight.w600)))]));
}

/// What kind of trip, where, when, and one large button.
class _Search extends StatefulWidget {
  const _Search(this.recent);
  final List<({Place from, Place to})> recent;
  @override
  State<_Search> createState() => _SearchState();
}

class _SearchState extends State<_Search> {
  bool _same = true, _toAirport = true;

  @override
  Widget build(BuildContext context) {
    final app = context.app, recent = widget.recent, asks = app.me?.settings.requests ?? true;
    final kind = !asks && app.kind == Kind.local ? Kind.oneWay : app.kind, same = _same && asks;
    void go() {
      if (kind == Kind.local) {
        if (app.from == null) return app.say('Choose your pickup place.', error: true);
        context.open<void>(const PostRequestPage(kind: Kind.local));
        return;
      }
      if (app.from == null || app.to == null) return app.say('Choose where you are going ${app.from == null ? 'from' : 'to'}.', error: true);
      context.open<void>(kind == Kind.round ? (same ? const PostRequestPage(kind: Kind.round) : const RoundTripPage()) : ResultsPage(from: app.from!, to: app.to!, people: app.people, date: app.date));
    }

    Future<void> airport() async {
      final p = await sheet<Place>(context, 'Which airport?', (ctx) => [Lines([for (final a in airports(app.from ?? app.to)) Line(Ph.plane, a.short, () => ctx.close(a), text: a.name.split(', ').skip(1).join(', '), end: const SizedBox()), Line(Ph.search, 'Another airport', () async {
        final p = await pickPlace(ctx, 'Airport');
        if (p != null && ctx.mounted) ctx.close(p);
      })])]);
      if (p != null) _toAirport ? app.setSearch(to: p) : app.setSearch(from: p);
    }

    Future<void> door() async {
      final p = await pickPlace(context, _toAirport ? 'Where from?' : 'Where to?');
      if (p != null) _toAirport ? app.setSearch(from: p) : app.setSearch(to: p);
    }

    bool port(Place? p) => p != null && p.name.toLowerCase().contains('airport');
    return TopCard(
      children: [
        Row(
          children: [
            for (final (k, icon, label) in [(Kind.oneWay, PhF.route, 'One way'), (Kind.round, PhF.roundTrip, 'Round trip'), if (asks) (Kind.local, PhF.timer, 'Local'), (Kind.airport, PhF.plane, 'Airport')])
              Expanded(
                child: Semantics(
                  button: true,
                  selected: k == kind,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => app.setTrip(kind: k),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Column(
                        children: [
                          AnimatedContainer(duration: const Duration(milliseconds: 180), width: 54, height: 54, decoration: BoxDecoration(color: k == kind ? C.ink : C.fill, borderRadius: BorderRadius.circular(17)), child: Icon(icon, size: 29, color: k == kind ? C.yellow : C.ink)),
                          const Gap(6),
                          Text(label, maxLines: 1, style: TextStyle(fontSize: 15, height: 1.2, fontWeight: k == kind ? FontWeight.w800 : FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const Gap(14),
        AnimatedSize(
          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (kind == Kind.round && asks) ...[Choice(options: const {true: 'Same cab', false: 'Two cabs, less fare'}, value: _same, onChanged: (v) => setState(() => _same = v)), const Gap(10)],
              if (kind == Kind.airport) ...[
                Choice(options: const {true: 'To airport', false: 'From airport'}, value: _toAirport, onChanged: (v) {
                  if (v != _toAirport) app.swap();
                  setState(() => _toAirport = v);
                }),
                const Gap(10),
                for (final (n, air) in [!_toAirport, _toAirport].indexed) ...[
                  if (n > 0) const Gap(8),
                  air ? PlaceBox('Airport', port(n == 0 ? app.from : app.to) ? (n == 0 ? app.from : app.to) : null, airport, icon: PhF.plane, empty: 'Choose the airport') : PlaceBox(n == 0 ? 'Pickup' : 'Drop', n == 0 ? app.from : app.to, door),
                ],
              ] else if (kind == Kind.local) ...[
                PlaceBox('Pickup', app.from, () async {
                  final p = await pickPlace(context, 'Where should the cab come?');
                  if (p != null) app.setSearch(from: p);
                }),
                const Gap(10),
                const PackChoice(),
              ] else
                const FromTo(),
              const Gap(8),
              WhenRow(back: kind == Kind.round),
            ],
          ),
        ),
        const Gap(2),
        Stepper2(label: 'Passengers', value: app.people, min: 1, max: 12, onChanged: (v) => app.setSearch(people: v)),
        const Gap(4),
        Btn(kind == Kind.local || (kind == Kind.round && same) ? 'Get prices from drivers' : 'Find cabs', kind == Kind.airport && !port(_toAirport ? app.to : app.from) ? airport : go, icon: Ph.search),
        if (recent.isNotEmpty && kind == Kind.oneWay) ...[
          const Gap(10),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final r in recent)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Material(
                      color: C.fill,
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () {
                          app.setSearch(from: r.from, to: r.to);
                          context.open<void>(ResultsPage(from: r.from, to: r.to, people: app.people, date: app.date));
                        },
                        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Row(children: [const Icon(Ph.history, size: 18), const Gap(7), Padding(padding: const EdgeInsets.only(top: 3), child: Text('${way(r.from, r.to)}', style: const TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w600)))])),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Airports of India, the nearest first.
List<Place> airports(Place? near) {
  const l = [
    Place('Rajkot Airport, Hirasar, Gujarat', 22.380, 71.036), Place('Ahmedabad Airport, Gujarat', 23.073, 72.626), Place('Porbandar Airport, Gujarat', 21.649, 69.657), Place('Keshod Airport, Gujarat', 21.317, 70.270), Place('Jamnagar Airport, Gujarat', 22.465, 70.012), Place('Bhavnagar Airport, Gujarat', 21.752, 72.185), Place('Bhuj Airport, Gujarat', 23.288, 69.670), Place('Surat Airport, Gujarat', 21.114, 72.742), Place('Vadodara Airport, Gujarat', 22.336, 73.226), Place('Diu Airport, Diu', 20.713, 70.921), //
    Place('Mumbai Airport, Maharashtra', 19.090, 72.866), Place('Pune Airport, Maharashtra', 18.582, 73.920), Place('Nagpur Airport, Maharashtra', 21.092, 79.047), Place('Delhi Airport, Delhi', 28.556, 77.100), Place('Jaipur Airport, Rajasthan', 26.824, 75.812), Place('Udaipur Airport, Rajasthan', 24.618, 73.896), Place('Jodhpur Airport, Rajasthan', 26.251, 73.049), Place('Indore Airport, Madhya Pradesh', 22.722, 75.801), Place('Bhopal Airport, Madhya Pradesh', 23.287, 77.337),
    Place('Goa Dabolim Airport, Goa', 15.381, 73.831), Place('Goa Mopa Airport, Goa', 15.744, 73.861), Place('Bengaluru Airport, Karnataka', 13.199, 77.706), Place('Hyderabad Airport, Telangana', 17.240, 78.429), Place('Chennai Airport, Tamil Nadu', 12.994, 80.171), Place('Kochi Airport, Kerala', 10.152, 76.402), Place('Thiruvananthapuram Airport, Kerala', 8.482, 76.920), Place('Kolkata Airport, West Bengal', 22.655, 88.447), Place('Lucknow Airport, Uttar Pradesh', 26.761, 80.889), Place('Varanasi Airport, Uttar Pradesh', 25.452, 82.859), Place('Patna Airport, Bihar', 25.591, 85.088), Place('Ranchi Airport, Jharkhand', 23.314, 85.321), Place('Bhubaneswar Airport, Odisha', 20.244, 85.818), Place('Raipur Airport, Chhattisgarh', 21.180, 81.739), Place('Chandigarh Airport, Punjab', 30.673, 76.789), Place('Amritsar Airport, Punjab', 31.710, 74.797), Place('Dehradun Airport, Uttarakhand', 30.190, 78.180), Place('Srinagar Airport, Jammu and Kashmir', 33.987, 74.774), Place('Guwahati Airport, Assam', 26.106, 91.586),
  ];
  if (near == null) return l.take(8).toList();
  double far(Place p) => (p.lat - near.lat) * (p.lat - near.lat) + (p.lng - near.lng) * (p.lng - near.lng);
  return ([...l]..sort((a, b) => far(a).compareTo(far(b)))).take(8).toList();
}

/// Car types with pictures. A tap shows the drivers who have one.
class _Cars extends StatelessWidget {
  const _Cars();
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [const Heading('Choose your car'), const Gap(12), CarChoice(value: '', onChanged: (k) => context.open<void>(DriversPage(context.read.from, type: k)))]);
}

/// Faces of drivers close by. People book people.
class _Near extends StatelessWidget {
  const _Near(this.l, this.at);
  final List<Driver> l;
  final Place at;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Heading('Drivers near ${at.short}', action: 'See all', onTap: () => context.open<void>(DriversPage(at))),
      const Gap(12),
      SizedBox(
        height: 164,
        child: ListView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          children: [
            for (final d in l.take(10))
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: SizedBox(
                  width: 128,
                  child: Box(
                    pad: 12,
                    onTap: () => context.open<void>(DriverPage(d.id)),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Face(name: d.name, photo: d.photo, size: 58),
                        const Gap(8),
                        Text(d.firstName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(height: 1.2, fontWeight: FontWeight.w700)),
                        Text(d.car, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.muted.copyWith(height: 1.3)),
                        const Gap(3),
                        d.rating == null ? Text(d.km == 0 ? 'In ${at.short}' : '${d.km} km away', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, height: 1.3, fontWeight: FontWeight.w600)) : Row(mainAxisSize: MainAxisSize.min, children: [const Icon(PhF.star, size: 15, color: Color(0xFFE09F00)), const Gap(4), Padding(padding: const EdgeInsets.only(top: 2), child: Text('${d.rating}', style: const TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w700)))]),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ],
  );
}

/// A highway sign: the towns ahead, how far they are, and what a cab costs right now.
class _Board extends StatelessWidget {
  const _Board(this.at, this.ways);
  final Place at;
  final List<_Way> ways;

  void _go(BuildContext context, _Way w) {
    final app = context.read;
    app.setSearch(to: w.to);
    if (w.min == null) {
      context.open<void>(const PostRequestPage());
    } else {
      context.open<void>(ResultsPage(from: at, to: w.to, people: app.people, date: dayKey(w.at)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = (context.app.me?.settings.requests ?? true) ? ways : ways.where((w) => w.min != null).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Heading('Lowest fares from ${at.short}'),
        const Gap(12),
        DecoratedBox(decoration: BoxDecoration(color: C.sign, borderRadius: BorderRadius.circular(20)), child: Padding(padding: const EdgeInsets.all(8), child: SignFrame([for (final w in l) _WayRow(w, () => _go(context, w))]))),
      ],
    );
  }
}

class _WayRow extends StatelessWidget {
  const _WayRow(this.w, this.onTap);
  final _Way w;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '${w.to.short}, ${w.km} kilometres, ${w.min == null ? 'ask drivers for a price' : 'from ${rupees(w.min!)}, ${plural(w.count, 'cab')}, lowest ${inside(dayTime(w.at!))}'}',
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 12, 9),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(w.to.short, maxLines: 1, style: const TextStyle(color: C.white, fontSize: 25, height: 1.15, fontWeight: FontWeight.w700, letterSpacing: -.3))),
                  Text(w.min == null ? 'Drivers send you a price' : '${plural(w.count, 'cab')}, ${w.count > 1 ? 'best ' : ''}${inside(_near(dayKey(w.at)))}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFDCEFE4), fontSize: 14.5, height: 1.35)),
                ],
              ),
            ),
            const Gap(10),
            Text('${w.km}', style: const TextStyle(color: C.white, fontSize: 21, height: 1.1, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
            const Text(' km', style: TextStyle(color: C.white, fontSize: 14, height: 1.5)),
            const Gap(12),
            SizedBox(
              width: 86,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 350),
                child: Container(
                  key: ValueKey(w.min),
                  height: 42,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.only(top: 3),
                  decoration: BoxDecoration(color: w.min == null ? Colors.transparent : C.yellow, borderRadius: BorderRadius.circular(8), border: w.min == null ? Border.all(color: C.white, width: 1.5) : null),
                  child: Text(w.min == null ? 'Ask' : rupees(w.min!), style: TextStyle(color: w.min == null ? C.white : C.ink, fontSize: 19, height: 1.1, fontWeight: FontWeight.w800, letterSpacing: -.3)),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

String _near(String key) => key == dayKey() || key == dayAfter(1) ? dayName(key) : dayName(key).split(',').first;
String _onDay(String key) => key == dayKey() || key == dayAfter(1) ? inside(dayName(key)) : 'on ${dayName(key)}';

/// The lowest fare on each of the next seven days.
class _Week extends StatelessWidget {
  const _Week({required this.from, required this.to, required this.week});
  final Place from, to;
  final List<Json> week;
  @override
  Widget build(BuildContext context) {
    final fares = [for (final x in week) (x['min'] as num?)?.toInt()], known = fares.nonNulls.toList(), low = known.reduce((a, b) => a < b ? a : b), high = known.reduce((a, b) => a > b ? a : b);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Semantics(header: true, child: Text('${way(from, to)}', style: T.title))),
            RoundBtn(Ph.swap, 'Swap places', context.read.swap),
          ],
        ),
        Text('Lowest is ${rupees(low)} ${_onDay(week[fares.indexOf(low)]['date'] as String)}', style: T.muted),
        const Gap(12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final (i, x) in week.indexed) ...[
              if (i > 0) const Gap(5),
              Expanded(
                child: Semantics(
                  button: true,
                  label: '${dayName(x['date'] as String)}, ${fares[i] == null ? 'no cabs yet' : rupees(fares[i]!)}',
                  excludeSemantics: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => context.open<void>(ResultsPage(from: from, to: to, people: context.read.people, date: x['date'] as String)),
                    child: Column(
                      children: [
                        FittedBox(fit: BoxFit.scaleDown, child: Text(fares[i] == null ? 'None' : rupees(fares[i]!), style: TextStyle(fontSize: 14, height: 1.3, color: fares[i] == null ? C.muted : C.ink, fontWeight: fares[i] == low ? FontWeight.w800 : FontWeight.w600))),
                        const Gap(4),
                        Container(
                          height: fares[i] == null ? 4 : 34 + (high == low ? 26 : 52 * (fares[i]! - low) / (high - low)),
                          decoration: BoxDecoration(color: fares[i] == null ? C.press : fares[i] == low ? C.yellow : C.ink, borderRadius: const BorderRadius.vertical(top: Radius.circular(6))),
                        ),
                        const Gap(6),
                        Text(shortDay(x['date'] as String), style: T.muted.copyWith(fontSize: 14, height: 1.2)),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Four plain ways to get a cab, each with one picture and few words.
class _Tiles extends StatelessWidget {
  const _Tiles({required this.requests});

  /// The admin can turn customer requests off.
  final bool requests;
  @override
  Widget build(BuildContext context) {
    final l = [
      if (requests) _Tile('Get prices', 'Drivers send you offers', PhF.megaphone, C.yellow, () => context.open<void>(const PostRequestPage())),
      _Tile('All drivers', 'Search by town or name', PhF.steering, C.fill, () => context.open<void>(DriversPage(context.read.from))),
      if (requests) _Tile('Cab now', 'In 45 minutes', PhF.bolt, C.fill, () => context.open<void>(const PostRequestPage(now: true))),
      _Tile('Is it fair?', 'Check any fare', PhF.scales, C.fill, () => context.open<void>(const FarePage())),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < l.length; i += 2) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 10), child: IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: l[i]), const Gap(10), Expanded(child: l[i + 1])]))),
        const Gap(8),
        if (requests) Lines([
          Line(Ph.group, 'Cars for a wedding or group', () => context.open<void>(const PostRequestPage(group: true)), text: 'Up to 20 cars in one request'),
        ]),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.title, this.sub, this.icon, this.color, this.onTap);
  final String title, sub;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Box(
    color: color,
    pad: 16,
    onTap: onTap,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [Icon(icon, size: 34), const Gap(14), Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: T.title), Text(sub, style: const TextStyle(fontSize: 15, height: 1.3))])],
    ),
  );
}
