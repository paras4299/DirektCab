import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../ride_map.dart';
import '../ui.dart';
import 'account.dart';
import 'booking.dart';
import 'chat.dart';
import 'home.dart';
import 'places.dart';
import 'plan.dart';
import 'requests.dart';
import 'shell.dart';

class CustomerShell extends StatelessWidget {
  const CustomerShell({super.key});
  static final tab = ValueNotifier<int>(0);
  @override
  Widget build(BuildContext context) => TabShell(
    tab: tab,
    items: const [TabItem('Home', Ph.home, PhF.home, HomePage()), TabItem('Trips', Ph.trips, PhF.trips, TripsPage()), TabItem('Account', Ph.account, PhF.account, AccountPage())],
  );
}

class ActiveCard extends StatelessWidget {
  const ActiveCard(this.b, {super.key});
  final Booking b;
  @override
  Widget build(BuildContext context) => Box(
    color: C.ink,
    onTap: () => context.open<void>(BookingPage(b.id)),
    child: Row(
      children: [
        Icon(b.waiting ? Ph.hourglass : PhF.taxi, color: C.yellow, size: 30),
        const Gap(14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(Tag.statusText[b.status]!, style: const TextStyle(color: C.yellow, fontWeight: FontWeight.w700)), Text('${b.pickup.short} to ${b.drop.short}', style: T.title), Text('${dayTime(b.leave)}, ${b.isDriver ? b.customerName : b.driver.name}', style: T.small.copyWith(color: const Color(0xFFCFCFCF)))])),
        const Icon(Ph.next, size: 20),
      ],
    ),
  );
}

/* ---------- search ---------- */
class SearchPage extends StatelessWidget {
  const SearchPage({super.key});
  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return Screen(
      title: 'Plan your trip',
      footer: [
        Btn('See cabs', () {
          if (app.from == null || app.to == null) return app.say('Choose where you are going ${app.from == null ? 'from' : 'to'}.', error: true);
          context.open<void>(ResultsPage(from: app.from!, to: app.to!, people: app.people, date: app.date));
        }),
      ],
      children: [
        const FromTo(),
        const DayChoice(),
        Lines([Stepper2(label: 'Passengers', value: app.people, min: 1, max: 12, onChanged: (v) => app.setSearch(people: v))]),
        const Gap(4),
        const Text('Is your time flexible? The next screen shows the lowest fare for each day.', style: T.muted),
        Lines([Line(Ph.roundTrip, 'Coming back too?', () => context.open<void>(const RoundTripPage()), text: 'See both ways together')]),
      ],
    );
  }
}

class FromTo extends StatelessWidget {
  const FromTo({super.key, this.fromLabel = 'From', this.toLabel = 'To'});
  final String fromLabel, toLabel;
  @override
  Widget build(BuildContext context) {
    final app = context.app;
    Future<void> pick(bool from) async {
      final p = await pickPlace(context, from ? 'Where from?' : 'Where to?');
      if (p != null) from ? app.setSearch(from: p) : app.setSearch(to: p);
    }

    Widget part(String label, Place? p, bool from) => Semantics(
      button: true,
      child: InkWell(
        onTap: () => pick(from),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 13, 76, 10),
          child: SizedBox(width: double.infinity, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: T.muted.copyWith(fontSize: 14)), Text(p?.name ?? 'Choose a place', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 19, height: 1.3, fontWeight: FontWeight.w700, color: p == null ? const Color(0xFF767676) : C.ink))])),
        ),
      ),
    );
    return Box(
      pad: 0,
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          Column(children: [part(fromLabel, app.from, true), const Padding(padding: EdgeInsets.only(left: 18), child: Divider(color: Color(0xFFD9D9D9))), part(toLabel, app.to, false)]),
          Padding(padding: const EdgeInsets.only(right: 14), child: RoundBtn(Ph.swap, 'Swap places', app.swap, color: C.white)),
        ],
      ),
    );
  }
}

Future<String?> pickDay(BuildContext context, String now, {int days = 59}) async {
  final d = await showDatePicker(context: context, initialDate: DateTime.parse(now), firstDate: DateTime.parse(dayKey()), lastDate: DateTime.parse(dayAfter(days)));
  return d?.toIso8601String().substring(0, 10);
}

class DayChoice extends StatelessWidget {
  const DayChoice({super.key});
  @override
  Widget build(BuildContext context) {
    final app = context.app, today = dayKey(), next = dayAfter(1), other = app.date != today && app.date != next;
    return Choice<String>(
      options: {today: 'Today', next: 'Tomorrow', 'other': other ? dayName(app.date) : 'Other day'},
      value: other ? 'other' : app.date,
      onChanged: (v) async {
        final d = v == 'other' ? await pickDay(context, app.date) : v;
        if (d != null) app.setSearch(date: d);
      },
    );
  }
}

enum _Sort { price, time, trust }

class ResultsPage extends StatefulWidget {
  const ResultsPage({super.key, required this.from, required this.to, required this.people, required this.date});
  final Place from, to;
  final int people;
  final String date;
  @override
  State<ResultsPage> createState() => _ResultsPageState();
}

class _ResultsPageState extends State<ResultsPage> {
  final _load = GlobalKey<LoadState<({List<Trip> list, List<Json> days, bool alert})>>();
  late String _date = widget.date;
  var _sort = _Sort.price;
  Json get _q => {'pickup': widget.from.toJson(), 'drop': widget.to.toJson(), 'people': widget.people, 'date': _date};

  void _alert() {
    final max = TextEditingController();
    var any = false;
    sheet<void>(context, 'Tell me about new cabs', (ctx) => [
      Text('${widget.from.short} to ${widget.to.short}. We send you a message when a driver posts this route.', style: T.muted),
      StatefulBuilder(builder: (_, set) => Choice(options: {false: dayName(_date), true: 'Any day'}, value: any, onChanged: (v) => set(() => any = v))),
      Field('Highest price (optional)', max, number: true, max: 6, prefix: '₹', hint: 'Any price'),
      Btn('Turn on', () async {
        if (await ctx.act('alert.save', {..._q, 'date': any ? null : _date, 'maxPrice': int.tryParse(max.text)}, 'Alert is on.') && ctx.mounted) ctx.close();
        await _load.currentState?.again();
      }),
    ]);
  }

  @override
  Widget build(BuildContext context) => Load<({List<Trip> list, List<Json> days, bool alert})>(
    key: _load,
    title: '${widget.from.short} to ${widget.to.short}',
    get: () async {
      final r = obj(await context.read.backend.call('search', _q));
      return (list: listOf(r['list'], Trip.of), days: listOf(r['days'], (j) => j), alert: r['alert'] == true);
    },
    build: (context, d, again) {
      final list = [...d.list];
      list.sort((a, b) => switch (_sort) { _Sort.price => a.fare.compareTo(b.fare), _Sort.time => a.fit!.at.compareTo(b.fit!.at), _Sort.trust => (b.driver!.completed ?? 0).compareTo(a.driver!.completed ?? 0) });
      final low = d.days.map((x) => x['min'] as num?).nonNulls.fold<num?>(null, (a, b) => a == null || b < a ? b : a);
      return Screen(
        title: '${widget.from.short} to ${widget.to.short}',
        sub: plural(widget.people, 'passenger'),
        onRefresh: again,
        gap: 0,
        actions: [IconButton(tooltip: d.alert ? 'Alert is on' : 'Tell me about new cabs', icon: Icon(d.alert ? Ph.calendarCheck : Ph.bell, size: 26), onPressed: _alert)],
        children: [
          SizedBox(
            height: 84,
            child: ListView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              children: [
                for (final x in d.days)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _DayFare(x['date'] as String, (x['min'] as num?)?.toInt(), on: x['date'] == _date, best: low != null && x['min'] == low, onTap: () {
                      setState(() => _date = x['date'] as String);
                      again();
                    }),
                  ),
              ],
            ),
          ),
          const Gap(18),
          if (list.length > 1) Choice(options: const {_Sort.price: 'Lowest fare', _Sort.time: 'Earliest', _Sort.trust: 'Most reliable'}, value: _sort, onChanged: (v) => setState(() => _sort = v)),
          if (list.length > 1) const Gap(6),
          if (list.isEmpty) Empty('No cabs on ${dayName(_date).toLowerCase()}', low == null ? 'Drivers post trips through the day. Ask for offers, or turn on an alert.' : 'Another day above has cabs. You can also ask drivers for offers.', icon: Ph.taxi),
          for (final (i, t) in list.indexed) ...[if (i > 0) const Divider(), TripRow(t, () => context.open<void>(TripPage(id: t.id, pickup: widget.from, drop: widget.to, people: widget.people)))],
          const Gap(20),
          Box(
            color: C.warm,
            onTap: () => context.open<void>(const PostRequestPage()),
            child: const Row(children: [Icon(Ph.megaphone, size: 30), Gap(14), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Let drivers send you offers', style: T.strong), Text('Post your trip. You choose the driver.', style: T.small)])), Icon(Ph.next, size: 20)]),
          ),
        ],
      );
    },
  );
}

class _DayFare extends StatelessWidget {
  const _DayFare(this.date, this.min, {required this.on, required this.best, required this.onTap});
  final String date;
  final int? min;
  final bool on, best;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final ink = on ? C.white : C.ink;
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: on ? C.ink : C.fill,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minWidth: 96),
            padding: const EdgeInsets.fromLTRB(14, 13, 14, 9),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [Text(dayName(date), style: TextStyle(fontSize: 15, height: 1.2, color: on ? const Color(0xFFD0D0D0) : C.muted)), const Gap(3), Text(min == null ? 'None' : rupees(min!), style: TextStyle(fontSize: 19, height: 1.2, fontWeight: FontWeight.w800, color: min == null ? (on ? const Color(0xFFB0B0B0) : const Color(0xFF767676)) : ink)), if (best) Text('Lowest', style: TextStyle(fontSize: 13, height: 1.2, fontWeight: FontWeight.w700, color: on ? C.yellow : C.good))]),
          ),
        ),
      ),
    );
  }
}

/// One cab in a list, read like a departure board: time, road, fare.
class TripRow extends StatelessWidget {
  const TripRow(this.t, this.onTap, {super.key, this.when, this.showDay = false});
  final Trip t;
  final VoidCallback onTap;
  final DateTime? when;
  final bool showDay;
  @override
  Widget build(BuildContext context) {
    final d = t.driver!, at = when ?? t.fit?.at ?? t.leave, front = d.photos.isEmpty ? null : d.photos.first.file;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(clock(at), style: T.price),
                    Text(showDay ? '${dayName(dayKey(at))}, ${t.from.short} to ${t.to.short}' : t.fit?.full == false ? 'On the way from ${t.from.short} to ${t.to.short}' : 'Straight to ${t.to.short}', style: T.muted.copyWith(height: 1.3)),
                    const Gap(10),
                    Row(
                      children: [
                        front != null ? ClipRRect(borderRadius: BorderRadius.circular(8), child: ServerImage(front, label: 'The car', width: 52, height: 40)) : Face(name: d.name, photo: d.photo, size: 40),
                        const Gap(10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${d.car}${d.ac ? ', AC' : ''}', style: const TextStyle(fontSize: 16, height: 1.2, fontWeight: FontWeight.w600)),
                              Row(children: [Flexible(child: Text(d.name, overflow: TextOverflow.ellipsis, style: T.muted.copyWith(height: 1.3))), if (d.rating != null) ...[const Gap(8), const Icon(PhF.star, size: 14), const Gap(3), Padding(padding: const EdgeInsets.only(top: 2), child: Text('${d.rating}', style: const TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w700)))]]),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Gap(12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Fare(t.fare, usual: t.usual),
                  const Gap(8),
                  if (d.overcharge > 0) Tag.bad(plural(d.overcharge, 'overcharge report')) else d.completed == null ? const Tag.warm('New driver') : Tag.good('${d.completed}% completed'),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DriverHead extends StatelessWidget {
  const DriverHead(this.d, {super.key, this.onTap});
  final Driver d;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Row(
      children: [
        Face(name: d.name, photo: d.photo, size: 64),
        const Gap(14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(d.name, style: T.title), Text('${d.color} ${d.car}${d.year == null ? '' : ', ${d.year}'}', style: T.muted), const Gap(4), Plate(d.plate)])),
        if (onTap != null) const Icon(Ph.next, size: 20),
      ],
    ),
  );
}

class CarPhotos extends StatelessWidget {
  const CarPhotos(this.d, {super.key});
  final Driver d;
  @override
  Widget build(BuildContext context) => d.photos.isEmpty
      ? const SizedBox()
      : SizedBox(
          height: 170,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final p in d.photos)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: InkWell(onTap: () => context.open<void>(PhotoPage(p.file, '${d.color} ${d.car}')), child: ClipRRect(borderRadius: BorderRadius.circular(12), child: ServerImage(p.file, label: const {'front': 'The car', 'inside': 'Seats', 'boot': 'Boot space'}[p.kind] ?? 'The car', width: 250, height: 170))),
                ),
            ],
          ),
        );
}

class PhotoPage extends StatelessWidget {
  const PhotoPage(this.file, this.title, {super.key});
  final String file, title;
  @override
  Widget build(BuildContext context) => Scaffold(backgroundColor: C.ink, appBar: bar(title), body: InteractiveViewer(maxScale: 6, child: Center(child: ServerImage(file, label: title, fit: BoxFit.contain))));
}

class DriverFacts extends StatelessWidget {
  const DriverFacts(this.d, {super.key});
  final Driver d;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Stat(d.completed == null ? 'New' : '${d.completed}%', d.completed == null ? 'fewer than 5 trips' : 'trips completed')),
          Expanded(child: Stat(d.rating?.toString() ?? '–', d.rating == null ? 'no ratings yet' : 'from ${plural(d.ratings, 'rating')}')),
          Expanded(child: Stat('${d.overcharge}', 'overcharge reports')),
        ],
      ),
      const Gap(14),
      Wrap(spacing: 18, runSpacing: 8, children: [for (final (i, t) in [(Ph.seat, plural(d.seats, 'seat')), (Ph.bag, plural(d.luggage, 'bag')), (Ph.thermometer, d.ac ? 'AC' : 'No AC'), if (d.perKm != null) (Ph.road, '${rupees(d.perKm!)} per km')]) Row(mainAxisSize: MainAxisSize.min, children: [Icon(i, size: 21), const Gap(6), Padding(padding: const EdgeInsets.only(top: 3), child: Text(t, style: T.small.copyWith(height: 1.2)))])]),
    ],
  );
}

class Reviews extends StatelessWidget {
  const Reviews(this.l, {super.key});
  final List<Review> l;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final r in l.where((r) => r.text.isNotEmpty))
        Padding(padding: const EdgeInsets.only(top: 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(children: [for (var i = 0; i < 5; i++) Icon(i < r.rating ? PhF.star : Ph.star, size: 15, color: i < r.rating ? C.ink : const Color(0xFFB0B0B0)), const Gap(8), Padding(padding: const EdgeInsets.only(top: 3), child: Text(r.name, style: T.muted))]), Text(r.text)])),
    ],
  );
}

class TripPage extends StatelessWidget {
  const TripPage({super.key, required this.id, required this.pickup, required this.drop, required this.people});
  final String id;
  final Place pickup, drop;
  final int people;

  void _ask(BuildContext context, Trip t) {
    final price = TextEditingController(text: '${t.fare}'), note = TextEditingController(), name = TextEditingController(), phone = TextEditingController(), app = context.read;
    var other = false;
    sheet<void>(
      context,
      'Ask ${t.driver!.firstName} for this trip',
      (ctx) => [
        RouteLine(pickup.name, drop.name),
        Field('Your price for the whole car', price, number: true, max: 6, prefix: '₹', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
        Text('${t.driver!.firstName} asks ${rupees(t.fare)}. You can offer less. Nothing is final until the driver accepts.', style: T.muted),
        Field('Note (optional)', note, max: 200, hint: 'Two bags, one child', caps: TextCapitalization.sentences),
        StatefulBuilder(
          builder: (_, set) => Column(
            children: [
              SwitchListTile(contentPadding: EdgeInsets.zero, value: other, onChanged: (v) => set(() => other = v), title: const Text('Someone else is travelling')),
              if (other) Field('Passenger name', name, max: 50, caps: TextCapitalization.words),
              if (other) const Gap(12),
              if (other) Field('Passenger mobile number', phone, phone: true, max: 16),
            ],
          ),
        ),
        Btn('Send request', () async {
          String? made;
          final ok = await ctx.attempt(() async => made = obj(await app.backend.call('booking.request', {'tripId': t.id, 'pickup': pickup.toJson(), 'drop': drop.toJson(), 'people': people, 'offer': int.tryParse(price.text), 'note': note.text, if (other) 'passenger': {'name': name.text, 'phone': phone.text}}))['id'] as String);
          if (!ok || !ctx.mounted) return;
          app.touch();
          final nav = Navigator.of(ctx)..pop();
          await nav.push<void>(MaterialPageRoute(builder: (_) => BookingPage(made!)));
        }),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Load<Trip>(
    title: 'Trip',
    get: () async => Trip.of(obj(await context.read.backend.call('trip', {'id': id, 'pickup': pickup.toJson(), 'drop': drop.toJson()}))),
    build: (context, t, again) {
      final d = t.driver!, open = t.status == 'open' && t.fit != null;
      return MapSheet(
        start: .64,
        map: RideMap(route: t.route, from: pickup, to: drop, round: false, pad: const EdgeInsets.fromLTRB(70, 130, 70, 60)),
        top: [
          FloatBtn(Ph.back, 'Back', () => context.close()),
          const Spacer(),
          FloatBtn(t.saved ? PhF.heart : Ph.heart, t.saved ? 'Remove from saved drivers' : 'Save this driver', () async {
            await context.act('save', {'driverId': d.id}, t.saved ? 'Removed from saved drivers.' : 'Driver saved.');
            await again();
          }),
          const Gap(10),
          FloatBtn(Ph.map, 'Open in Google Maps', () => openMaps(context, mapsRoute(drop, from: pickup)), text: 'Google Maps'),
        ],
        footer: [
          Row(
            children: [
              RoundBtn(Ph.phone, 'Call ${d.name}', () => callDriver(context, d)),
              const Gap(8),
              RoundBtn(Ph.chat, 'Chat with ${d.name}', () => context.open<void>(ChatPage(tripId: t.id))),
              const Gap(12),
              Expanded(child: t.booking != null ? Btn('See your request', () => context.open<void>(BookingPage(t.booking!))) : Btn(open ? 'Book for ${rupees(t.fare)}' : 'Not available', open ? () => _ask(context, t) : null, look: Look.go)),
            ],
          ),
        ],
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(dayTime(t.fit?.at ?? t.leave), style: T.head), Text('${t.fit?.km ?? t.route?.km ?? 0} km, pickup time may move a little', style: T.muted)])), const Gap(10), Fare(t.fare, usual: t.usual)]),
          if (t.usual != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${d.firstName} is returning empty, so this trip costs ${rupees(t.usual! - t.fare)} less than the usual fare.', style: const TextStyle(color: C.good, fontWeight: FontWeight.w600))),
          const Gap(20),
          RouteLine(pickup.name, drop.name, fromSub: t.fit?.full == false ? '${d.firstName} starts in ${t.from.short}' : null, toSub: t.fit?.full == false && t.to.short != drop.short ? 'Then drives on to ${t.to.short}' : null),
          if (t.fit == null) const Padding(padding: EdgeInsets.only(top: 14), child: Text('This driver does not pass near your pickup and drop.', style: TextStyle(color: C.bad, fontWeight: FontWeight.w600))),
          const Gap(22),
          CarPhotos(d),
          if (d.photos.isNotEmpty) const Gap(18),
          DriverHead(d, onTap: () => context.open<void>(DriverPage(d.id))),
          const Gap(18),
          DriverFacts(d),
          const Gap(18),
          const Good('Licence, RC, permit, insurance and police papers checked'),
          const Gap(22),
          const Heading('What the fare covers'),
          const Gap(4),
          TermsList(t.terms),
          if (t.reviews.any((r) => r.text.isNotEmpty)) const Padding(padding: EdgeInsets.only(top: 22), child: Heading('What customers say')),
          Reviews(t.reviews),
        ],
      );
    },
  );
}

/* ---------- drivers ---------- */
class NearPage extends StatefulWidget {
  const NearPage(this.place, {super.key});
  final Place? place;
  @override
  State<NearPage> createState() => _NearPageState();
}

class _NearPageState extends State<NearPage> {
  late Place? _at = widget.place;
  @override
  Widget build(BuildContext context) {
    final change = Btn(_at == null ? 'Choose your town' : 'Change', () async {
      final p = await pickPlace(context, 'Your town');
      if (p != null) setState(() => _at = p);
    }, small: true, look: Look.line);
    if (_at == null) return Screen(title: 'Local drivers', children: [const Empty('Where do you need a driver?', 'Search by village, town or city.', icon: Ph.steering), Center(child: change)]);
    return Load<List<Driver>>(
      key: ValueKey(_at!.name),
      title: 'Local drivers',
      get: () async => listOf(await context.read.backend.call('drivers.near', {'place': _at!.toJson()}), Driver.of),
      build: (context, l, again) => Screen(
        title: 'Local drivers',
        onRefresh: again,
        gap: 0,
        children: [
          Row(children: [Expanded(child: Text('Near ${_at!.short}', style: T.head)), change]),
          const Gap(6),
          if (l.isEmpty) Empty('No drivers here yet', 'Post your trip. Drivers from nearby towns can send you offers.', icon: Ph.steering, button: 'Get offers', onTap: () => context.open<void>(const PostRequestPage())),
          for (final (i, d) in l.indexed) ...[
            if (i > 0) const Divider(),
            Semantics(button: true, child: InkWell(
              onTap: () => context.open<void>(DriverPage(d.id)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Row(
                  children: [
                    Face(name: d.name, photo: d.photo, size: 54),
                    const Gap(14),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(d.name, style: T.strong), Text('${d.car}, ${d.km == 0 ? 'in ${_at!.short}' : '${d.km} km away'}${d.rating == null ? '' : ', rated ${d.rating}'}', style: T.muted), const Gap(4), dayTag(d.day!)])),
                    RoundBtn(Ph.phone, 'Call ${d.name}', () => callDriver(context, d)),
                  ],
                ),
              ),
            )),
          ],
        ],
      ),
    );
  }
}

Widget dayTag(DayStatus d) => switch (d.status) {
  'booked' || 'busy' => const Tag.bad('Busy today'),
  'returning' => const Tag.warm('Returning today'),
  'after' => Tag.warm('Free after ${hour(d.after ?? 0)}'),
  _ => const Tag.good('Free today'),
};
String hour(int h) => '${h % 12 == 0 ? 12 : h % 12} ${h < 12 ? 'AM' : 'PM'}';

class DriverPage extends StatelessWidget {
  const DriverPage(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext context) => Load<Driver>(
    title: 'Driver',
    get: () async => Driver.of(obj(await context.read.backend.call('driver.view', {'id': id}))),
    build: (context, d, again) => Screen(
      title: 'Driver',
      onRefresh: again,
      actions: [
        IconButton(tooltip: 'Share this driver', icon: const Icon(Ph.share, size: 25), onPressed: () => shareText(context, '${d.name}, ${d.car} on DirektCab: ${driverLink(context, d.slug ?? '')}')),
        IconButton(tooltip: d.saved ? 'Remove from saved drivers' : 'Save this driver', icon: Icon(d.saved ? PhF.heart : Ph.heart, size: 25), onPressed: () async {
          await context.act('save', {'driverId': d.id}, d.saved ? 'Removed from saved drivers.' : 'Driver saved.');
          await again();
        }),
      ],
      footer: [
        if (d.id != context.app.me?.driver?.card.id) Row(children: [Expanded(child: Btn('Call free', () => callDriver(context, d), icon: Ph.phone)), const Gap(10), Expanded(child: Btn('Get offers', () => context.open<void>(const PostRequestPage()), look: Look.line))]),
      ],
      children: [
        DriverHead(d),
        if (d.photos.isNotEmpty) CarPhotos(d),
        DriverFacts(d),
        Good('Papers checked by our team${d.verifiedAt == null ? '' : ' on ${dayName(dayKey(d.verifiedAt))}'}'),
        if (d.about.isNotEmpty) Text(d.about),
        const Heading('Next two weeks'),
        CalendarGrid(d.days),
        const Heading('Upcoming return trips'),
        if (d.tripsOpen.isEmpty) const Text('No open trips right now.', style: T.muted),
        for (final t in d.tripsOpen)
          Box(onTap: () => context.open<void>(TripPage(id: t.id, pickup: t.from, drop: t.to, people: 1)), child: Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${t.from.short} to ${t.to.short}', style: T.strong), Text(dayTime(t.leave), style: T.muted)])), Fare(t.price, usual: t.usual)])),
        if (d.reviews.any((r) => r.text.isNotEmpty)) const Heading('What customers say'),
        Reviews(d.reviews),
      ],
    ),
  );
}

String driverLink(BuildContext c, String slug) => '${(c.read.server['shareUrl'] as String? ?? '').replaceFirst(RegExp(r'/t/$'), '')}/driver/$slug';

class CalendarGrid extends StatelessWidget {
  const CalendarGrid(this.days, {super.key, this.onTap});
  final List<DayStatus> days;
  final void Function(DayStatus d)? onTap;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      final w = (box.maxWidth - 24) / 5;
      return Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final d in days)
            Builder(
              builder: (_) {
                final (label, bg, ink) = switch (d.status) { 'booked' => ('Booked', C.ink, C.white), 'busy' => ('Busy', C.press, C.muted), 'returning' => ('Return', C.yellow, C.ink), 'after' => ('${hour(d.after ?? 0)}+', C.warm, C.ink), _ => ('Free', C.goodSoft, C.good) };
                return Semantics(
                  button: onTap != null,
                  child: Material(
                    color: bg,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: onTap == null ? null : () => onTap!(d),
                      child: Container(width: w, height: 62, padding: const EdgeInsets.fromLTRB(4, 11, 4, 4), child: Column(children: [Text(dayName(d.date).replaceFirst(RegExp(r'^\w+, '), '').replaceFirst('Tomorrow', 'Tmrw'), maxLines: 1, style: TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w700, color: ink)), const Gap(3), Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, height: 1.2, color: ink))])),
                    ),
                  ),
                );
              },
            ),
        ],
      );
    },
  );
}

/* ---------- lists ---------- */
class TripsPage extends StatelessWidget {
  const TripsPage({super.key});
  @override
  Widget build(BuildContext context) => Load<({List<Json> trips, List<CabRequest> requests})>(
    title: 'Trips',
    get: () async {
      final b = context.read.backend, t = await b.call('booking.list'), r = await b.call('request.mine');
      return (trips: listOf(t, (j) => j), requests: listOf(r, CabRequest.of));
    },
    build: (context, d, again) {
      final open = d.requests.where((r) => r.status == 'open').toList();
      return Screen(
        title: 'Trips',
        onRefresh: again,
        gap: 0,
        children: [
          if (open.isNotEmpty) const Heading('Waiting for offers'),
          for (final r in open) Padding(padding: const EdgeInsets.only(top: 10), child: RequestCard(r)),
          if (open.isNotEmpty && d.trips.isNotEmpty) const Padding(padding: EdgeInsets.only(top: 26), child: Heading('Bookings')),
          if (d.trips.isEmpty && open.isEmpty) Empty('No trips yet', 'Your bookings and requests show here.', icon: Ph.trips, button: 'Find a cab', onTap: () => context.open<void>(const SearchPage())),
          for (final (i, b) in d.trips.indexed) ...[if (i > 0) const Divider(), BookingRow(b)],
        ],
      );
    },
  );
}

class BookingRow extends StatelessWidget {
  const BookingRow(this.b, {super.key});
  final Json b;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: () => context.open<void>(BookingPage(b['id'] as String)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 15),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${(b['from'] as String).split(',').first} to ${(b['to'] as String).split(',').first}', style: T.strong), Text('${dayTime(DateTime.fromMillisecondsSinceEpoch((b['leave'] as num).toInt()))}, ${b['driver']}', style: T.muted), const Gap(7), Row(children: [Tag.status(b['status'] as String), if (b['status'] == 'done' && b['rated'] == false) const Padding(padding: EdgeInsets.only(left: 10, top: 3), child: Text('Rate this trip', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, decoration: TextDecoration.underline)))])])),
            const Gap(10),
            Text(rupees((b['price'] as num).toInt()), style: T.price.copyWith(fontSize: 20)),
          ],
        ),
      ),
    ),
  );
}

class SavedPage extends StatelessWidget {
  const SavedPage({super.key});
  @override
  Widget build(BuildContext context) => Load<List<Driver>>(
    title: 'Saved drivers',
    get: () async => listOf(await context.read.backend.call('saved.list'), Driver.of),
    build: (context, l, again) => Screen(
      title: 'Saved drivers',
      onRefresh: again,
      children: [
        if (l.isEmpty) const Empty('No saved drivers', 'Save the drivers your family trusts. You see their next trips here.', icon: Ph.heart),
        for (final d in l) ...[
          DriverHead(d, onTap: () => context.open<void>(DriverPage(d.id))),
          for (final t in d.tripsOpen.take(3)) Box(onTap: () => context.open<void>(TripPage(id: t.id, pickup: t.from, drop: t.to, people: 1)), child: Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${t.from.short} to ${t.to.short}', style: T.strong), Text(dayTime(t.leave), style: T.muted)])), Text(rupees(t.price), style: T.strong)])),
          const Divider(),
        ],
      ],
    ),
  );
}

class AlertsPage extends StatelessWidget {
  const AlertsPage({super.key});
  @override
  Widget build(BuildContext context) => Load<List<Json>>(
    title: 'Route alerts',
    get: () async => listOf(await context.read.backend.call('alert.list'), (j) => j),
    build: (context, l, again) => Screen(
      title: 'Route alerts',
      onRefresh: again,
      children: [
        if (l.isEmpty) const Empty('No alerts', 'Search a route and tap the bell. We tell you when a cab is posted.', icon: Ph.bell),
        Lines([
          for (final a in l)
            Line(Ph.bell, '${Place.of(obj(a['pickup'])).short} to ${Place.of(obj(a['drop'])).short}', null, text: '${a['date'] == null ? 'Any day' : dayName(a['date'] as String)}${a['maxPrice'] == null ? '' : ', up to ${rupees((a['maxPrice'] as num).toInt())}'}', end: IconButton(tooltip: 'Delete alert', icon: const Icon(Ph.trash, size: 23), onPressed: () async {
              await context.act('alert.delete', {'id': a['id']}, 'Alert deleted.');
              await again();
            })),
        ]),
      ],
    ),
  );
}
