import 'package:material_ui/material_ui.dart';

import '../ride_map.dart';
import '../ui.dart';
import 'booking.dart';
import 'customer.dart';
import 'places.dart';

/// The customer says what is needed; drivers answer with their price.
class PostRequestPage extends StatefulWidget {
  const PostRequestPage({super.key, this.group = false, this.now = false, this.kind = Kind.oneWay});
  final bool group, now;
  final Kind kind;
  @override
  State<PostRequestPage> createState() => _PostRequestPageState();
}

class _PostRequestPageState extends State<PostRequestPage> {
  final _note = TextEditingController(), _budget = TextEditingController();
  late int _cars = widget.group ? 3 : 1, _people = widget.group ? 12 : context.read.people;
  int _days = 1;
  String? _type;
  bool _flexible = false;
  int _wait = 45;
  bool get _local => widget.kind == Kind.local;

  Future<void> _post() async {
    final app = context.read;
    if (app.from == null || (!_local && app.to == null)) return app.say(_local ? 'Choose your pickup place.' : 'Choose where you are going ${app.from == null ? 'from' : 'to'}.', error: true);
    String? id;
    var drivers = 0;
    final ok = await context.attempt(() async {
      final r = obj(await app.backend.call('request.post', {
        'from': app.from!.toJson(),
        if (_local) 'hours': app.hours else 'to': app.to!.toJson(),
        if (widget.kind == Kind.round) 'back': app.backDay,
        'leave': widget.now ? DateTime.now().millisecondsSinceEpoch + _wait * 60000 : app.pickupAt.millisecondsSinceEpoch,
        'flexible': _flexible, 'people': _people, 'carType': _type, 'cars': _cars, 'days': _days, 'budget': int.tryParse(_budget.text), 'note': _note.text,
      }));
      id = r['id'] as String;
      drivers = (r['drivers'] as num).toInt();
    });
    if (!ok || !mounted) return;
    app
      ..touch()
      ..say(drivers == 0 ? 'Your request is live.' : 'Sent to ${plural(drivers, 'driver')}.');
    await Navigator.of(context).pushReplacement<void, void>(MaterialPageRoute(builder: (_) => RequestPage(id!)));
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return Screen(
      title: widget.group ? 'Many cars' : widget.now ? 'Cab now' : _local ? 'Local cab by the hour' : widget.kind == Kind.round ? 'Round trip, same cab' : 'Get prices',
      footer: [Btn('Send to drivers', _post, look: Look.go)],
      children: [
        const PriceSteps(),
        if (_local) ...[
          PlaceBox('Pickup', app.from, () async {
            final p = await pickPlace(context, 'Where should the cab come?');
            if (p != null) app.setSearch(from: p);
          }),
          const PackChoice(),
        ] else
          const FromTo(),
        if (widget.now) ...[const Text('How soon?', style: T.strong), Choice(options: const {45: '45 minutes', 90: '90 minutes', 150: '2½ hours'}, value: _wait, onChanged: (v) => setState(() => _wait = v))] else ...[if (widget.kind == Kind.round) const WhenRow(back: true), const WhenRow()],
        const Text('Which car?', style: T.title),
        CarChoice(value: _type, any: 'Any car', onChanged: (v) => setState(() => _type = v)),
        Lines([
          Stepper2(label: 'People', value: _people, min: 1, max: widget.group ? 200 : 12, onChanged: (v) => setState(() => _people = v)),
          if (widget.group) Stepper2(label: 'Cars', value: _cars, min: 1, max: 20, onChanged: (v) => setState(() => _cars = v)),
          if (widget.group) Stepper2(label: 'Days', value: _days, min: 1, max: 15, onChanged: (v) => setState(() => _days = v)),
          if (!widget.now) SwitchListTile(contentPadding: EdgeInsets.zero, value: _flexible, onChanged: (v) => setState(() => _flexible = v), title: const Text('My time is flexible', style: TextStyle(fontWeight: FontWeight.w600)), subtitle: const Text('More drivers can offer, often for less', style: T.muted)),
        ]),
        Field('Your budget (optional)', _budget, number: true, max: 7, prefix: '₹', hint: widget.group ? 'For each car' : 'Drivers see it'),
        Field('Note (optional)', _note, max: 300, lines: 3, hint: 'Bags, stops on the way, or anything else', caps: TextCapitalization.sentences),
      ],
    );
  }
}

/// How asking for prices works, in three pictures.
class PriceSteps extends StatelessWidget {
  const PriceSteps({super.key});
  @override
  Widget build(BuildContext context) => const IconSteps([(PhF.megaphone, 'You send your trip'), (PhF.cash, 'Drivers send prices'), (PhF.checked, 'You choose one')], arrows: true);
}

/// How long the cab stays, with the kilometres that go with it.
class PackChoice extends StatelessWidget {
  const PackChoice({super.key});
  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final l = packs.entries.toList();
    return Column(
      children: [
        for (var row = 0; row < l.length; row += 3)
          Padding(
            padding: EdgeInsets.only(top: row == 0 ? 0 : 8),
            child: Row(
              children: [
                for (final (i, e) in l.skip(row).take(3).indexed) ...[
                  if (i > 0) const Gap(8),
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: app.hours == e.key,
                      child: Material(
                        color: app.hours == e.key ? C.ink : C.fill,
                        borderRadius: BorderRadius.circular(12),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => app.setTrip(hours: e.key),
                          child: SizedBox(height: 56, child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Text('${e.key} hours', style: TextStyle(fontSize: 16, height: 1.25, fontWeight: FontWeight.w700, color: app.hours == e.key ? C.yellow : C.ink)), Text('${e.value} km', style: TextStyle(fontSize: 14, height: 1.25, color: app.hours == e.key ? C.white : C.muted))])),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class RequestCard extends StatelessWidget {
  const RequestCard(this.r, {super.key});
  final CabRequest r;
  @override
  Widget build(BuildContext context) => Box(
    onTap: () => context.open<void>(RequestPage(r.id)),
    child: Row(
      children: [
        r.carType == null ? const Icon(PhF.megaphone, size: 32) : CarPic(r.carType, width: 62),
        const Gap(14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${way(r.from, r.to)}', style: T.strong), Text('${dayTime(r.leave)}${r.cars > 1 ? ', ${r.cars} cars' : ''}', style: T.muted), const Gap(5), r.offerCount == 0 ? const Tag('Waiting for offers') : Tag.good('${plural(r.offerCount, 'offer')}, from ${rupees(r.best ?? 0)}')])),
        const Icon(Ph.next, size: 20),
      ],
    ),
  );
}

/// The facts of a request, the same for customer and driver.
class _Facts extends StatelessWidget {
  const _Facts(this.r);
  final CabRequest r;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(dayTime(r.leave), style: T.head),
      Text('${r.km} km${r.flexible ? ', time is flexible' : ''}', style: T.muted),
      const Gap(18),
      RouteLine(r.from.name, r.hours != null ? 'Back at the pickup place' : r.to.name, toSub: r.hours == null ? null : 'Cab stays ${r.hours} hours, ${r.km} km'),
      if (r.carType != null) Align(alignment: Alignment.centerLeft, child: Padding(padding: const EdgeInsets.only(top: 14), child: CarPic(r.carType, width: 130))),
      const Gap(18),
      Wrap(spacing: 18, runSpacing: 8, children: [for (final (i, t) in [(Ph.people, '${r.people} people'), (Ph.car, r.carType == null ? 'Any car' : carTypes[r.carType]!), if (r.cars > 1) (Ph.group, '${r.cars} cars'), if (r.days > 1) (Ph.calendar, '${r.days} days'), if (r.budget != null) (Ph.wallet, 'Budget ${rupees(r.budget!)}')]) Row(mainAxisSize: MainAxisSize.min, children: [Icon(i, size: 22), const Gap(6), Padding(padding: const EdgeInsets.only(top: 3), child: Text(t))])]),
      if (r.note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 14), child: Text(r.note)),
    ],
  );
}

class RequestPage extends StatelessWidget {
  const RequestPage(this.id, {super.key});
  final String id;

  void _offer(BuildContext context, CabRequest r, Offer? now, Future<void> Function() again) {
    final price = TextEditingController(text: now == null ? '' : '${now.price}'), note = TextEditingController(text: now?.note);
    var terms = now?.terms ?? const Terms();
    sheet<void>(context, now == null ? 'Send your price' : 'Change your price', (ctx) => [
      Field(r.cars > 1 ? 'Price for one car, for the whole job' : 'Full price for the trip', price, number: true, max: 7, prefix: '₹', autofocus: true, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
      if (r.budget != null) Text('The customer\'s budget is ${rupees(r.budget!)}.', style: T.muted),
      StatefulBuilder(builder: (_, set) => TermsEditor(terms, (t) => set(() => terms = t))),
      Field('Note (optional)', note, max: 200, hint: 'I can pick you up from home', caps: TextCapitalization.sentences),
      Btn('Send offer', () async {
        await askPlace(ctx, driver: true);
        if (!ctx.mounted) return;
        if (await ctx.act('offer.send', {'id': r.id, 'price': int.tryParse(price.text), 'terms': terms.toJson(), 'note': note.text}, 'Offer sent.') && ctx.mounted) ctx.close();
        await again();
      }),
    ]);
  }

  @override
  Widget build(BuildContext context) => Load<CabRequest>(
    title: 'Request',
    get: () async => CabRequest.of(obj(await context.read.backend.call('request.get', {'id': id}))),
    build: (context, r, again) {
      final open = r.status == 'open', own = r.mine ? null : r.offers.firstOrNull, got = r.offers.where((o) => o.status == 'accepted').length;
      return MapSheet(
        start: .66,
        map: RideMap(route: r.route, from: r.from, to: r.to, round: false, pad: const EdgeInsets.fromLTRB(60, 130, 96, 50)),
        top: [FloatBtn(Ph.back, 'Back', () => context.close()), const Spacer(), FloatBtn(Ph.map, 'Open in Google Maps', () => openMaps(context, mapsRoute(context.read, r.to, from: r.from)), text: 'Google Maps')],
        footer: [
          if (!r.mine && open && own?.status != 'accepted') Btn(own == null || own.status == 'declined' ? 'Send your price' : 'Change your price', () => _offer(context, r, own, again), look: Look.go),
          if (own?.status == 'open')
            Btn('Withdraw offer', () async {
              await context.act('offer.withdraw', {'id': r.id}, 'Offer withdrawn.');
              await again();
            }, look: Look.plain),
          if (own?.bookingId != null) Btn('Open the booking', () => context.open<void>(BookingPage(own!.bookingId!))),
          if (r.mine && open)
            Btn('Close this request', () => sheet<void>(context, 'Close this request?', (ctx) => [
              const Text('Drivers can no longer send offers. Cars you already booked stay booked.'),
              Btn('Close request', () async {
                if (await ctx.act('request.cancel', {'id': r.id}, 'Request closed.') && ctx.mounted) ctx.close();
                await again();
              }),
              Btn('Keep it open', () => ctx.close(), look: Look.line),
            ]), look: Look.line),
        ],
        children: [
          _Facts(r),
          const Gap(26),
          if (!open) Padding(padding: const EdgeInsets.only(bottom: 14), child: Text(const {'done': 'This request is booked.', 'cancelled': 'This request is closed.', 'expired': 'The time of this request has passed.'}[r.status] ?? '', style: T.strong)),
          if (r.mine) ...[
            Heading(r.offers.isEmpty ? 'No offers yet' : plural(r.offers.length, 'offer')),
            if (r.cars > 1) Text('$got of ${r.cars} cars booked', style: T.muted),
            if (r.offers.isEmpty) const Text('Drivers have been told. New offers show here at once.', style: T.muted),
            for (final (i, o) in r.offers.indexed) ...[if (i > 0) const Divider(), _OfferRow(o, r, open, again)],
          ] else if (own != null) ...[
            const Heading('Your offer'),
            const Gap(6),
            Pair(const {'open': 'Waiting for the customer', 'accepted': 'Accepted', 'declined': 'Not chosen'}[own.status] ?? '', rupees(own.price), big: true),
            const Gap(6),
            TermsList(own.terms),
          ] else
            Text('${r.customer} chooses the driver. Numbers are shared after booking.', style: T.muted),
        ],
      );
    },
  );
}

class _OfferRow extends StatelessWidget {
  const _OfferRow(this.o, this.r, this.open, this.again);
  final Offer o;
  final CabRequest r;
  final bool open;
  final Future<void> Function() again;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [Container(width: 112, height: 74, alignment: Alignment.center, decoration: BoxDecoration(color: C.fill, borderRadius: BorderRadius.circular(12)), child: CarPic(o.driver.carType, width: 104, photo: o.driver.photos.firstOrNull?.file)), const Gap(12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(o.driver.car, style: T.title), const Gap(4), CarFacts(o.driver)]))]),
        const Gap(12),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: DriverHead(o.driver, onTap: () => context.open<void>(DriverPage(o.driver.id)))), const Gap(10), Fare(o.price)]),
        const Gap(8),
        Text('${o.terms.extras}. ${o.driver.completed == null ? 'New driver' : '${o.driver.completed}% of trips completed'}${o.driver.rating == null ? '' : ', rated ${o.driver.rating}'}.', style: T.small),
        if (o.note.isNotEmpty) Text('“${o.note}”', style: T.muted),
        const Gap(12),
        if (o.status == 'open' && open) Padding(padding: const EdgeInsets.only(bottom: 8), child: Btn('Call ${o.driver.firstName} free', () => callDriver(context, o.driver), look: Look.line, icon: Ph.phone)),
        if (o.bookingId != null)
          Btn('Open the booking', () => context.open<void>(BookingPage(o.bookingId!)), look: Look.line)
        else if (o.status == 'open' && open)
          Btn('Choose ${o.driver.firstName}', () => sheet<void>(context, 'Book ${o.driver.firstName} for ${rupees(o.price)}?', (ctx) => [
            TermsList(o.terms, km: r.km, hours: r.hours),
            const Text('Your number is shared with this driver. You pay the driver directly.', style: T.muted),
            Btn('Agree and book', () async {
              await askPlace(ctx, driver: false);
              if (!ctx.mounted) return;
              String? made;
              final app = ctx.read, ok = await ctx.attempt(() async => made = obj(await app.backend.call('offer.accept', {'id': o.id}))['id'] as String);
              if (!ok || !ctx.mounted) return again();
              app
                ..touch()
                ..say('The ride is booked.');
              final nav = Navigator.of(ctx)..pop();
              await nav.push<void>(MaterialPageRoute(builder: (_) => BookingPage(made!)));
            }, look: Look.go),
          ]))
        else
          const Align(alignment: Alignment.centerLeft, child: Tag('Not chosen')),
      ],
    ),
  );
}

class TermsEditor extends StatelessWidget {
  const TermsEditor(this.t, this.onChanged, {super.key});
  final Terms t;
  final ValueChanged<Terms> onChanged;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final (name, on, set) in [('Toll and state tax included', t.toll, (bool v) => t.copy(toll: v)), ('Parking included', t.parking, (bool v) => t.copy(parking: v)), ('Driver allowance included', t.allowance, (bool v) => t.copy(allowance: v))]) SwitchListTile(contentPadding: EdgeInsets.zero, dense: true, value: on, onChanged: (v) => onChanged(set(v)), title: Text(name, style: const TextStyle(fontSize: 17))),
      Stepper2(label: 'Free waiting (hours)', value: t.waitFree, min: 0, max: 12, onChanged: (v) => onChanged(t.copy(waitFree: v))),
      Stepper2(label: 'Extra distance (₹ per km)', value: t.extraKm ?? 13, min: 5, max: 60, onChanged: (v) => onChanged(t.copy(extraKm: v))),
    ],
  );
}
