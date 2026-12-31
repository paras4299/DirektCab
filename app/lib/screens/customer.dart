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
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(Tag.statusText[b.status]!, style: const TextStyle(color: C.yellow, fontWeight: FontWeight.w700)), Text('${way(b.pickup, b.drop)}', style: T.title), Text('${dayTime(b.leave)}, ${b.isDriver ? b.customerName : b.driver.name}', style: T.small.copyWith(color: const Color(0xFFCFCFCF)))])),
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

    return Stack(
      alignment: Alignment.centerRight,
      children: [
        Column(children: [PlaceBox(fromLabel, app.from, () => pick(true), icon: Ph.pin), const Gap(8), PlaceBox(toLabel, app.to, () => pick(false), icon: PhF.pin)]),
        Padding(padding: const EdgeInsets.only(right: 12), child: DecoratedBox(decoration: const BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x24000000), blurRadius: 6, offset: Offset(0, 2))]), child: RoundBtn(Ph.swap, 'Swap places', app.swap, color: C.white))),
      ],
    );
  }
}

/// A large box with a picture, a small label and the chosen value.
class PlaceBox extends StatelessWidget {
  const PlaceBox(this.label, this.place, this.onTap, {super.key, this.icon = PhF.pin, this.empty = 'Choose a place'});
  final String label, empty;
  final Place? place;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => PickBox(icon, label, place?.name ?? empty, onTap, faint: place == null, end: 58);
}

class PickBox extends StatelessWidget {
  const PickBox(this.icon, this.label, this.value, this.onTap, {super.key, this.faint = false, this.end = 10});
  final IconData icon;
  final String label, value;
  final VoidCallback onTap;
  final bool faint;
  final double end;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: Material(
      color: C.fill,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(14, 11, end, 8),
          child: Row(
            children: [
              Icon(icon, size: 25),
              const Gap(12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, maxLines: 1, style: T.muted.copyWith(fontSize: 14, height: 1.25)), Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, height: 1.3, fontWeight: FontWeight.w700, color: faint ? const Color(0xFF707070) : C.ink))])),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Day and pickup time side by side.
class WhenRow extends StatelessWidget {
  const WhenRow({super.key, this.back = false});

  /// Shows the day to come back instead of the time.
  final bool back;
  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return Row(
      children: [
        Expanded(child: PickBox(Ph.calendar, back ? 'Going' : 'Pickup day', dayName(app.date), () async {
          final d = await pickDay(context, app.date);
          if (d != null) app.setSearch(date: d);
        })),
        const Gap(8),
        Expanded(child: back
            ? PickBox(Ph.calendarCheck, 'Coming back', dayName(app.backDay), () async {
                final d = await pickDay(context, app.backDay);
                if (d == null) return;
                d.compareTo(app.date) < 0 ? app.say('Choose a day after you go.', error: true) : app.setTrip(back: d);
              })
            : PickBox(Ph.clock, 'Pickup time', clock(app.pickupAt), () async {
                final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: app.minute ~/ 60, minute: app.minute % 60));
                if (t != null) app.setTrip(minute: t.hour * 60 + t.minute);
              })),
      ],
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
  String? _type;
  Json get _q => {'pickup': widget.from.toJson(), 'drop': widget.to.toJson(), 'people': widget.people, 'date': _date};

  void _alert() {
    final max = TextEditingController();
    var any = false;
    sheet<void>(context, 'Tell me about new cabs', (ctx) => [
      Text('${way(widget.from, widget.to)}. We send you a message when a driver posts this route.', style: T.muted),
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
    title: '${way(widget.from, widget.to)}',
    get: () async {
      final r = obj(await context.read.backend.call('search', _q));
      return (list: listOf(r['list'], Trip.of), days: listOf(r['days'], (j) => j), alert: r['alert'] == true);
    },
    build: (context, d, again) {
      final types = {for (final t in d.list) t.driver!.carType}, on = types.contains(_type) ? _type : null, list = [for (final t in d.list) if (on == null || t.driver!.carType == on) t];
      list.sort((a, b) => switch (_sort) { _Sort.price => a.fare.compareTo(b.fare), _Sort.time => a.fit!.at.compareTo(b.fit!.at), _Sort.trust => (b.driver!.completed ?? 0).compareTo(a.driver!.completed ?? 0) });
      final low = d.days.map((x) => x['min'] as num?).nonNulls.fold<num?>(null, (a, b) => a == null || b < a ? b : a);
      return Screen(
        title: '${way(widget.from, widget.to)}',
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
          const Gap(16),
          if (types.length > 1) ...[CarChoice(value: on, only: types, onChanged: (v) => setState(() => _type = v)), const Gap(16)],
          if (list.length > 1) Choice(options: const {_Sort.price: 'Lowest fare', _Sort.time: 'Earliest', _Sort.trust: 'Most reliable'}, value: _sort, onChanged: (v) => setState(() => _sort = v)),
          if (list.length > 1) const Gap(14),
          if (list.isEmpty) Empty('No cabs on ${dayName(_date).toLowerCase()}', low == null ? 'Drivers post trips through the day. Ask for offers, or turn on an alert.' : 'Another day above has cabs. You can also ask drivers for offers.', icon: Ph.taxi),
          for (final (i, t) in list.indexed) Padding(padding: const EdgeInsets.only(bottom: 14), child: Settle(step: i, child: CabCard(t, () => context.open<void>(TripPage(id: t.id, pickup: widget.from, drop: widget.to, people: widget.people)), best: list.length > 1 && t.fare == list.map((x) => x.fare).reduce((a, b) => a < b ? a : b)))),
          const Gap(6),
          if (context.app.me?.settings.requests ?? true) Box(
            color: C.warm,
            onTap: () => context.open<void>(const PostRequestPage()),
            child: const Row(children: [Icon(Ph.megaphone, size: 30), Gap(14), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Let drivers send you offers', style: T.strong), Text('Post your trip. You choose the driver.', style: T.small)])), Icon(Ph.next, size: 20)]),
          ),
        ],
      );
    },
  );
}

/// One cab with its picture: what car, who drives, what is in it, what it costs.
class CabCard extends StatelessWidget {
  const CabCard(this.t, this.onTap, {super.key, this.best = false});
  final Trip t;
  final VoidCallback onTap;
  final bool best;
  @override
  Widget build(BuildContext context) {
    final d = t.driver!, off = t.usual == null ? 0 : ((t.usual! - t.fare) * 100 / t.usual!).round(), at = t.fit?.at ?? t.leave, km = t.fit?.km ?? 0;
    return Box(
      color: C.white,
      border: best ? C.ink : C.line,
      width: best ? 2 : 1.5,
      pad: 0,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 14, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 112,
                  child: Column(
                    children: [
                      Container(height: 78, width: 112, alignment: Alignment.center, decoration: BoxDecoration(color: C.fill, borderRadius: BorderRadius.circular(12)), child: CarPic(d.carType, width: 106, photo: d.photos.firstOrNull?.file)),
                      const Gap(7),
                      Text(CarChoice.names[d.carType] ?? 'Cab', style: T.muted.copyWith(fontSize: 14, height: 1.2)),
                    ],
                  ),
                ),
                const Gap(12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: Text(d.car, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.title)), if (off > 0) Tag.good('$off% off')]),
                      const Gap(4),
                      CarFacts(d),
                      const Gap(5),
                      Row(children: [const Icon(Ph.road, size: 19, color: C.muted), const Gap(5), Flexible(child: Padding(padding: const EdgeInsets.only(top: 3), child: Text('$km km included', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w600))))]),
                      const Gap(8),
                      Wrap(crossAxisAlignment: WrapCrossAlignment.end, spacing: 8, children: [Text(rupees(t.fare), style: T.price.copyWith(fontSize: 27)), if (t.usual != null) Padding(padding: const EdgeInsets.only(bottom: 1), child: Text(rupees(t.usual!), semanticsLabel: 'usual fare ${rupees(t.usual!)}', style: T.muted.copyWith(decoration: TextDecoration.lineThrough, height: 1.2)))]),
                      Text(t.terms.toll ? 'Toll included' : 'Toll extra', style: T.muted.copyWith(fontSize: 14, height: 1.3)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(
            color: best ? C.warm : C.fill,
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 8),
            child: Row(
              children: [
                Face(name: d.name, photo: d.photo, size: 34),
                const Gap(9),
                Expanded(child: Row(children: [Flexible(child: Text(d.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w600))), if (d.rating != null) ...[const Gap(6), const Icon(PhF.star, size: 14, color: Color(0xFFE09F00)), const Gap(2), Text('${d.rating}', style: const TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w700))] else ...[const Gap(6), Text('New', style: T.muted.copyWith(height: 1.2))]])),
                const Gap(8),
                const Icon(Ph.clock, size: 18),
                const Gap(5),
                Padding(padding: const EdgeInsets.only(top: 2), child: Text(clock(at), style: const TextStyle(fontSize: 16, height: 1.2, fontWeight: FontWeight.w700))),
                if (best) const Padding(padding: EdgeInsets.only(left: 8), child: Tag('Lowest', color: C.ink, ink: C.white)),
              ],
            ),
          ),
          if (d.overcharge > 0) Container(color: C.badSoft, padding: const EdgeInsets.fromLTRB(14, 8, 14, 6), child: Text(plural(d.overcharge, 'overcharge report'), style: const TextStyle(fontSize: 14, height: 1.3, fontWeight: FontWeight.w700, color: C.bad))),
        ],
      ),
    );
  }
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
                    Text(showDay ? '${dayName(dayKey(at))}, ${way(t.from, t.to)}' : t.fit?.full == false ? 'On the way from ${way(t.from, t.to)}' : 'Straight to ${t.to.short}', style: T.muted.copyWith(height: 1.3)),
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
          await askPlace(ctx, driver: false);
          if (!ctx.mounted) return;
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
        map: RideMap(route: t.route, from: pickup, to: drop, round: false, pad: const EdgeInsets.fromLTRB(60, 130, 96, 60)),
        top: [
          FloatBtn(Ph.back, 'Back', () => context.close()),
          const Spacer(),
          FloatBtn(t.saved ? PhF.heart : Ph.heart, t.saved ? 'Remove from saved drivers' : 'Save this driver', () async {
            await context.act('save', {'driverId': d.id}, t.saved ? 'Removed from saved drivers.' : 'Driver saved.');
            await again();
          }),
          const Gap(10),
          FloatBtn(Ph.map, 'Open in Google Maps', () => openMaps(context, mapsRoute(context.read, drop, from: pickup)), text: 'Google Maps'),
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
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(width: 126, height: 84, alignment: Alignment.center, decoration: BoxDecoration(color: C.fill, borderRadius: BorderRadius.circular(14)), child: CarPic(d.carType, width: 118, photo: d.photos.firstOrNull?.file)),
              const Gap(14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(d.car, style: T.head), Text('${CarChoice.names[d.carType] ?? 'Cab'}, ${d.color}${d.year == null ? '' : ', ${d.year}'}', style: T.muted), const Gap(6), CarFacts(d)])),
            ],
          ),
          const Gap(18),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(dayTime(t.fit?.at ?? t.leave), style: T.title), Text('${t.fit?.km ?? t.route?.km ?? 0} km, pickup time may move a little', style: T.muted)])), const Gap(10), Fare(t.fare, usual: t.usual)]),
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
          const Good('Identity, licence, car papers and police check done by our team'),
          if (d.phone != null) Padding(padding: const EdgeInsets.only(top: 14), child: NumberLine(d)),
          const Gap(22),
          if (t.days.isNotEmpty) ...[Heading('When ${d.firstName} is free'), const Gap(10), DayStrip(t.days, on: dayKey(t.fit?.at ?? t.leave)), const Gap(22)],
          const Heading('Your fare'),
          const Gap(6),
          TermsList(t.terms, km: t.fit?.km),
          const Gap(14),
          PayFacts(t.fit?.at ?? t.leave),
          if (t.reviews.any((r) => r.text.isNotEmpty)) const Padding(padding: EdgeInsets.only(top: 22), child: Heading('What customers say')),
          Reviews(t.reviews),
        ],
      );
    },
  );
}

/// How to pay and until when cancelling is free.
class PayFacts extends StatelessWidget {
  const PayFacts(this.leave, {super.key});
  final DateTime leave;
  @override
  Widget build(BuildContext context) {
    final s = context.app.me?.settings, until = leave.subtract(Duration(hours: s?.freeCancelHours ?? 2)), free = until.isAfter(DateTime.now());
    Widget half(IconData i, String a, String b) => Expanded(child: Padding(padding: const EdgeInsets.fromLTRB(12, 14, 12, 11), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(i, size: 26), const Gap(8), Text(a, style: const TextStyle(height: 1.25, fontWeight: FontWeight.w700)), Text(b, style: T.muted.copyWith(height: 1.3))])));
    return DecoratedBox(
      decoration: BoxDecoration(border: Border.all(color: C.line, width: 1.5), borderRadius: BorderRadius.circular(14)),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            half(Ph.cash, 'Pay ₹0 now', 'Pay the driver after the trip, by UPI or cash'),
            const VerticalDivider(width: 1, color: C.line),
            half(Ph.cancelFree, free ? 'Free to cancel' : 'Cancelling has a fee', free ? 'Until ${dayTime(until)}' : (s?.cancelFee ?? 0) == 0 ? 'No fee at the moment' : '${rupees(s!.cancelFee)}, pickup is soon'),
          ],
        ),
      ),
    );
  }
}

/* ---------- drivers ---------- */
/// Every working driver: by town or village, by name, car or number plate.
class DriversPage extends StatefulWidget {
  const DriversPage(this.place, {super.key, this.type});
  final Place? place;
  final String? type;
  @override
  State<DriversPage> createState() => _DriversPageState();
}

class _DriversPageState extends State<DriversPage> {
  final _text = TextEditingController(), _scroll = ScrollController();
  late Place? _at = widget.place;
  late String? _type = widget.type;
  String? _error;
  List<Driver> _list = const [];
  List<({Place place, int count})> _towns = const [];
  int _total = 0, _page = 0, _turn = 0;
  bool _busy = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 500 && !_busy && _list.length < _total) _get(more: true);
    });
    _get();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _get({bool more = false}) async {
    final turn = ++_turn, page = more ? _page + 1 : 0;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = obj(await context.read.backend.call('drivers.list', {'place': _at?.toJson(), 'carType': _type, 'q': _text.text.trim(), 'page': page}));
      if (!mounted || turn != _turn) return;
      final l = listOf(r['list'], Driver.of);
      setState(() {
        _list = more ? [..._list, ...l] : l;
        _total = more ? _total : (r['total'] as num).toInt();
        _page = page;
        if (!more && r['towns'] is List && (r['towns'] as List).isNotEmpty) _towns = listOf(r['towns'], (j) => (place: Place.of(j), count: (j['count'] as num).toInt()));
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

  void _set(VoidCallback f) {
    setState(f);
    _get();
  }

  @override
  Widget build(BuildContext context) {
    final asks = context.app.me?.settings.requests ?? true;
    Widget chip(String t, bool on, VoidCallback go, {IconData? icon, VoidCallback? clear}) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Semantics(
        button: true,
        selected: on,
        child: Material(
          color: on ? C.ink : C.fill,
          borderRadius: BorderRadius.circular(22),
          clipBehavior: Clip.antiAlias,
          child: Row(
            children: [
              InkWell(onTap: go, child: Padding(padding: EdgeInsets.fromLTRB(15, 0, clear == null ? 15 : 6, 0), child: SizedBox(height: 44, child: Row(children: [if (icon != null) Padding(padding: const EdgeInsets.only(right: 7), child: Icon(icon, size: 19, color: on ? C.yellow : C.ink)), Padding(padding: const EdgeInsets.only(top: 3), child: Text(t, style: TextStyle(fontSize: 16, height: 1.2, fontWeight: FontWeight.w700, color: on ? C.white : C.ink)))])))),
              if (clear != null) Semantics(button: true, label: 'Show all towns', excludeSemantics: true, child: InkWell(onTap: clear, child: const SizedBox(width: 40, height: 44, child: Icon(Ph.close, size: 17, color: C.white)))),
            ],
          ),
        ),
      ),
    );
    return Scaffold(
      appBar: bar('Drivers', sub: _busy && _list.isEmpty ? null : '${plural(_total, 'driver')}${_at == null ? ' on DirektCab' : ' within 60 km of ${_at!.short}'}'),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
            child: Semantics(
              label: 'Search drivers',
              child: TextField(
                controller: _text,
                autocorrect: false,
                textInputAction: TextInputAction.search,
                onChanged: (_) {
                  _timer?.cancel();
                  _timer = Timer(const Duration(milliseconds: 350), _get);
                  setState(() {});
                },
                decoration: InputDecoration(hintText: 'Name, car or car number', prefixIcon: const Icon(Ph.search, color: C.ink), suffixIcon: _text.text.isEmpty ? null : IconButton(tooltip: 'Clear', icon: const Icon(Ph.close, size: 20, color: C.ink), onPressed: () => _set(_text.clear))),
              ),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(left: 20, right: 12),
              children: [
                chip(_at?.short ?? 'Town or village', _at != null, () async {
                  final p = await pickPlace(context, 'Town, city or village');
                  if (p != null) _set(() => _at = p);
                }, icon: PhF.pin, clear: _at == null ? null : () => _set(() => _at = null)),
                for (final e in carTypes.entries) chip(e.key == 'suv' ? 'SUV' : e.key == 'tempo' ? 'Tempo' : e.key == 'hatchback' ? 'Small car' : e.value, _type == e.key, () => _set(() => _type = _type == e.key ? null : e.key)),
              ],
            ),
          ),
          if (_at == null && _text.text.isEmpty && _towns.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  children: [for (final t in _towns) Padding(padding: const EdgeInsets.only(right: 18), child: Semantics(button: true, child: InkWell(onTap: () => _set(() => _at = t.place), child: Center(child: Text('${t.place.short} (${t.count})', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, decoration: TextDecoration.underline))))))],
                ),
              ),
            ),
          const Gap(8),
          Expanded(
            child: _error != null && _list.isEmpty
                ? Center(child: Empty(_error!, 'Try again in a moment.', icon: Ph.offline, button: 'Try again', onTap: _get))
                : _busy && _list.isEmpty
                ? const Skeleton()
                : _list.isEmpty
                ? ListView(children: [Empty('No drivers found', _at == null ? 'Try another name or car type.' : 'Look in a larger town nearby${asks ? ', or let drivers send you offers' : ''}.', icon: Ph.steering, button: _at != null ? 'Show all towns' : asks ? 'Get offers' : null, onTap: _at != null ? () => _set(() => _at = null) : () => context.open<void>(const PostRequestPage()))])
                : AnimatedOpacity(
                    opacity: _busy && _page == 0 ? .5 : 1,
                    duration: const Duration(milliseconds: 150),
                    child: RefreshIndicator(
                      onRefresh: _get,
                      color: C.ink,
                      child: ListView.separated(
                        controller: _scroll,
                        physics: const AlwaysScrollableScrollPhysics(),
                        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                        itemCount: _list.length + (_list.length < _total ? 1 : 0),
                        separatorBuilder: (_, _) => const Divider(),
                        itemBuilder: (_, i) => i == _list.length ? const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator(color: C.ink))) : DriverRow(_list[i], near: _at),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// One driver in a list: who, which car, which number plate. Never his papers.
class DriverRow extends StatelessWidget {
  const DriverRow(this.d, {super.key, this.near});
  final Driver d;
  final Place? near;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: () => context.open<void>(DriverPage(d.id)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Face(name: d.name, photo: d.photo, size: 56),
            const Gap(14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [Flexible(child: Text(d.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.strong)), if (d.rating != null) ...[const Gap(8), const Icon(PhF.star, size: 15, color: Color(0xFFE09F00)), const Gap(3), Padding(padding: const EdgeInsets.only(top: 2), child: Text('${d.rating}', style: const TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w700)))]]),
                  Row(children: [CarPic(d.carType, width: 46), const Gap(8), Flexible(child: Text('${d.color} ${d.car}, ${plural(d.seats, 'seat')}', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.muted))]),
                  Text(d.km == null ? (d.home ?? '').split(',').first : d.km == 0 ? 'In ${near?.short ?? 'your town'}' : '${(d.home ?? '').split(',').first}, ${d.km} km away', style: T.muted),
                  const Gap(6),
                  Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [Plate(d.plate), if (d.day != null) dayTag(d.day!)]),
                ],
              ),
            ),
            const Gap(8),
            RoundBtn(Ph.phone, 'Call ${d.name}', () => callDriver(context, d)),
          ],
        ),
      ),
    ),
  );
}

Widget dayTag(DayStatus d) => switch (d.status) {
  'booked' || 'busy' => const Tag.bad('Busy today'),
  'returning' => const Tag.warm('Has a trip today'),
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
        if (d.id != context.app.me?.driver?.card.id) Row(children: [Expanded(child: Btn('Call free', () => callDriver(context, d), icon: Ph.phone)), if (context.app.me?.settings.requests ?? true) ...[const Gap(10), Expanded(child: Btn('Get offers', () => context.open<void>(const PostRequestPage()), look: Look.line))]]),
      ],
      children: [
        DriverHead(d),
        if (d.photos.isNotEmpty) CarPhotos(d),
        DriverFacts(d),
        if (d.phone != null) NumberLine(d),
        Good('Identity and car papers checked by our team${d.verifiedAt == null ? '' : ' on ${dayName(dayKey(d.verifiedAt))}'}'),
        if (d.about.isNotEmpty) Text(d.about),
        if (d.days.isNotEmpty) const Heading('Next two weeks'),
        if (d.days.isNotEmpty) CalendarGrid(d.days),
        const Heading('Upcoming return trips'),
        if (d.tripsOpen.isEmpty) const Text('No open trips right now.', style: T.muted),
        for (final t in d.tripsOpen)
          Box(onTap: () => context.open<void>(TripPage(id: t.id, pickup: t.from, drop: t.to, people: 1)), child: Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${way(t.from, t.to)}', style: T.strong), Text(dayTime(t.leave), style: T.muted)])), Fare(t.price, usual: t.usual)])),
        if (d.reviews.any((r) => r.text.isNotEmpty)) const Heading('What customers say'),
        Reviews(d.reviews),
      ],
    ),
  );
}

String driverLink(BuildContext c, String slug) => '${(c.read.server['shareUrl'] as String? ?? '').replaceFirst(RegExp(r'/t/$'), '')}/driver/$slug';

/// The next days in one line, with the day of this trip marked.
class DayStrip extends StatelessWidget {
  const DayStrip(this.days, {super.key, this.on});
  final List<DayStatus> days;
  final String? on;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 66,
    child: ListView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      children: [
        for (final d in days)
          Builder(
            builder: (_) {
              final (label, bg, ink) = dayLook(d);
              final here = d.date == on;
              return Container(
                width: 74,
                margin: const EdgeInsets.only(right: 7),
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
                decoration: BoxDecoration(color: here ? C.yellow : bg, borderRadius: BorderRadius.circular(10)),
                child: Column(children: [Text(dayName(d.date).replaceFirst(RegExp(r'^\w+, '), '').replaceFirst('Tomorrow', 'Tmrw'), maxLines: 1, style: TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w700, color: here ? C.ink : ink)), const Gap(3), Text(here ? 'Your trip' : label, maxLines: 1, style: TextStyle(fontSize: 13, height: 1.2, color: here ? C.ink : ink))]),
              );
            },
          ),
      ],
    ),
  );
}

(String, Color, Color) dayLook(DayStatus d) => switch (d.status) { 'booked' => ('Booked', C.ink, C.white), 'busy' => ('Busy', C.press, C.muted), 'returning' => ('Has trip', C.warm, C.ink), 'after' => ('${hour(d.after ?? 0)}+', C.warm, C.ink), _ => ('Free', C.goodSoft, C.good) };

/// The number the admin allows customers to see: the driver's own, or our team's.
class NumberLine extends StatelessWidget {
  const NumberLine(this.d, {super.key});
  final Driver d;
  @override
  Widget build(BuildContext context) => Box(
    pad: 14,
    onTap: () => callPhone(context, d.phone!),
    child: Row(children: [Icon(d.team ? Ph.support : Ph.phone, size: 25), const Gap(14), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(d.team ? 'Call the DirektCab team' : 'Call ${d.firstName}', style: T.strong), Text(d.team ? '${d.phone}. We connect you with ${d.firstName}.' : '+91 ${d.phone}', style: T.muted)])), const Icon(Ph.next, size: 18, color: C.muted)]),
  );
}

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
                final (label, bg, ink) = dayLook(d);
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
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${wayText(b['from'] as String, b['to'] as String)}', style: T.strong), Text('${dayTime(DateTime.fromMillisecondsSinceEpoch((b['leave'] as num).toInt()))}, ${b['driver']}', style: T.muted), const Gap(7), Row(children: [Tag.status(b['status'] as String), if (b['status'] == 'done' && b['rated'] == false) const Padding(padding: EdgeInsets.only(left: 10, top: 3), child: Text('Rate this trip', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, decoration: TextDecoration.underline)))])])),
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
          for (final t in d.tripsOpen.take(3)) Box(onTap: () => context.open<void>(TripPage(id: t.id, pickup: t.from, drop: t.to, people: 1)), child: Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${way(t.from, t.to)}', style: T.strong), Text(dayTime(t.leave), style: T.muted)])), Text(rupees(t.price), style: T.strong)])),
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
