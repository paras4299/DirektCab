import 'package:material_ui/material_ui.dart';

import '../ride_map.dart';
import '../ui.dart';
import 'booking.dart';
import 'customer.dart';

/// The customer says what is needed; drivers answer with their price.
class PostRequestPage extends StatefulWidget {
  const PostRequestPage({super.key, this.group = false, this.now = false});
  final bool group, now;
  @override
  State<PostRequestPage> createState() => _PostRequestPageState();
}

class _PostRequestPageState extends State<PostRequestPage> {
  final _note = TextEditingController(), _budget = TextEditingController();
  TimeOfDay _time = const TimeOfDay(hour: 6, minute: 0);
  late int _cars = widget.group ? 3 : 1, _people = widget.group ? 12 : 4;
  int _days = 1;
  String? _type;
  bool _flexible = false;
  int _wait = 45;

  Future<void> _post() async {
    final app = context.read;
    if (app.from == null || app.to == null) return app.say('Choose where you are going ${app.from == null ? 'from' : 'to'}.', error: true);
    String? id;
    var drivers = 0;
    final ok = await context.attempt(() async {
      final r = obj(await app.backend.call('request.post', {'from': app.from!.toJson(), 'to': app.to!.toJson(), 'leave': widget.now ? DateTime.now().millisecondsSinceEpoch + _wait * 60000 : istMoment(app.date, _time.hour, _time.minute).millisecondsSinceEpoch, 'flexible': _flexible, 'people': _people, 'carType': _type, 'cars': _cars, 'days': _days, 'budget': int.tryParse(_budget.text), 'note': _note.text}));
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
  Widget build(BuildContext context) => Screen(
    title: widget.group ? 'Many cars' : widget.now ? 'Cab now' : 'Get offers',
    footer: [Btn('Send to drivers', _post)],
    children: [
      Text(widget.group ? 'For weddings, tours and events. Accept offers until you have all the cars.' : widget.now ? 'Every working driver around you gets this at once. You choose from their offers.' : 'Drivers near you see your trip and send their price. You choose.', style: T.muted),
      const FromTo(),
      if (widget.now) ...[const Text('How soon?', style: T.strong), Choice(options: const {45: '45 minutes', 90: '90 minutes', 150: '2½ hours'}, value: _wait, onChanged: (v) => setState(() => _wait = v))] else const DayChoice(),
      Lines([
        if (!widget.now) Line(Ph.clock, 'Pickup time', () async {
          final t = await showTimePicker(context: context, initialTime: _time);
          if (t != null) setState(() => _time = t);
        }, end: Text(clock(istMoment(dayKey(), _time.hour, _time.minute)), style: T.title)),
        if (!widget.now) SwitchListTile(contentPadding: EdgeInsets.zero, value: _flexible, onChanged: (v) => setState(() => _flexible = v), title: const Text('My time is flexible', style: TextStyle(fontWeight: FontWeight.w600)), subtitle: const Text('More drivers can offer, often for less', style: T.muted)),
        Stepper2(label: 'People', value: _people, min: 1, max: widget.group ? 200 : 12, onChanged: (v) => setState(() => _people = v)),
        if (widget.group) Stepper2(label: 'Cars', value: _cars, min: 1, max: 20, onChanged: (v) => setState(() => _cars = v)),
        if (widget.group) Stepper2(label: 'Days', value: _days, min: 1, max: 15, onChanged: (v) => setState(() => _days = v)),
      ]),
      const Text('Car', style: T.strong),
      Row(
        children: [
          for (final (i, (k, icon, label)) in const [(null, Ph.taxi, 'Any'), ('hatchback', Ph.car, 'Small'), ('sedan', Ph.car, 'Sedan'), ('suv', Ph.jeep, 'SUV'), ('tempo', Ph.van, 'Tempo')].indexed) ...[
            if (i > 0) const Gap(6),
            Expanded(
              child: Semantics(
                button: true,
                selected: _type == k,
                child: Material(
                  color: _type == k ? C.ink : C.fill,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(borderRadius: BorderRadius.circular(12), onTap: () => setState(() => _type = k), child: SizedBox(height: 74, child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(icon, size: 27, color: _type == k ? C.yellow : C.ink), const Gap(5), Text(label, style: TextStyle(fontSize: 14, height: 1.1, fontWeight: FontWeight.w600, color: _type == k ? C.white : C.ink))]))),
                ),
              ),
            ),
          ],
        ],
      ),
      Field('Your budget (optional)', _budget, number: true, max: 7, prefix: '₹', hint: widget.group ? 'For each car' : 'Drivers see it'),
      Field('Note (optional)', _note, max: 300, lines: 3, hint: 'Bags, stops, or anything the driver should know', caps: TextCapitalization.sentences),
    ],
  );
}

class RequestCard extends StatelessWidget {
  const RequestCard(this.r, {super.key});
  final CabRequest r;
  @override
  Widget build(BuildContext context) => Box(
    onTap: () => context.open<void>(RequestPage(r.id)),
    child: Row(
      children: [
        const Icon(Ph.megaphone, size: 30),
        const Gap(14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${r.from.short} to ${r.to.short}', style: T.strong), Text('${dayTime(r.leave)}${r.cars > 1 ? ', ${r.cars} cars' : ''}', style: T.muted), const Gap(5), r.offerCount == 0 ? const Tag('Waiting for offers') : Tag.good('${plural(r.offerCount, 'offer')}, from ${rupees(r.best ?? 0)}')])),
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
      RouteLine(r.from.name, r.to.name),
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
        map: RideMap(route: r.route, from: r.from, to: r.to, round: false, pad: const EdgeInsets.fromLTRB(70, 130, 70, 50)),
        top: [FloatBtn(Ph.back, 'Back', () => context.close()), const Spacer(), FloatBtn(Ph.map, 'Open in Google Maps', () => openMaps(context, mapsRoute(r.to, from: r.from)), text: 'Google Maps')],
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
            for (final (i, o) in r.offers.indexed) ...[if (i > 0) const Divider(), _OfferRow(o, open, again)],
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
  const _OfferRow(this.o, this.open, this.again);
  final Offer o;
  final bool open;
  final Future<void> Function() again;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
            TermsList(o.terms),
            const Text('Your number is shared with this driver. You pay the driver directly.', style: T.muted),
            Btn('Agree and book', () async {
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
