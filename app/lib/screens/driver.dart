import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../ui.dart';
import 'account.dart';
import 'booking.dart';
import 'business.dart';
import 'chat.dart';
import 'customer.dart';
import 'home.dart';
import 'places.dart';
import 'requests.dart';
import 'shell.dart';

const driverStatus = {'draft': 'Not sent yet', 'pending': 'Being checked', 'approved': 'Approved', 'rejected': 'Needs changes'};
const docNames = {'licence': 'Driving licence', 'rc': 'Registration certificate (RC)', 'permit': 'Commercial permit', 'insurance': 'Car insurance', 'police': 'Police verification'};

class DriverShell extends StatelessWidget {
  const DriverShell({super.key});
  static final tab = ValueNotifier<int>(0);
  static final waiting = ValueNotifier<int>(0);
  @override
  Widget build(BuildContext context) {
    if (context.app.me?.driver == null) return const RegisterPage(first: true);
    return ValueListenableBuilder(
      valueListenable: waiting,
      builder: (_, n, _) => TabShell(
        tab: tab,
        items: [TabItem('Requests', Ph.inbox, PhF.inbox, const DriverHomePage(), badge: n), const TabItem('Post trip', Ph.road, PhF.road, PostPage()), const TabItem('Business', Ph.chart, PhF.chart, BusinessPage()), const TabItem('Account', Ph.account, PhF.account, AccountPage())],
      ),
    );
  }
}

class DriverHomePage extends StatelessWidget {
  const DriverHomePage({super.key});
  @override
  Widget build(BuildContext context) => Load<({List<Trip> trips, List<Json> leads, List<Booking> requests, List<Booking> active, List<CabRequest> open, List<Json> demand})>(
    title: 'Requests',
    get: () async {
      final b = context.read.backend, d = context.read.me?.driver, r = obj(await b.call('driver.home'));
      final open = d != null && d.approved && d.planOn ? listOf(await b.call('request.open'), CabRequest.of) : const <CabRequest>[];
      final demand = open.isEmpty && (d == null || !d.approved || !d.planOn) ? const <Json>[] : listOf(await b.call('demand'), (j) => j);
      return (demand: demand, open: open, trips: listOf(r['trips'], Trip.of), leads: listOf(r['leads'], (j) => j), requests: listOf(r['requests'], Booking.of), active: listOf(r['active'], Booking.of));
    },
    onData: (d) => DriverShell.waiting.value = d.requests.where((b) => b.status == 'requested').length,
    build: (context, d, again) {
      final me = context.app.me?.driver;
      if (me == null) return const SizedBox();
      final warn = !me.approved
          ? ('Finish your registration', 'Customers can book you after your documents are approved.', const RegisterPage() as Widget)
          : !me.planOn
          ? ('Start your monthly plan', 'Your plan is off, so customers cannot see your trips.', const PlanPage() as Widget)
          : null;
      return Screen(
        head: _DriverSign(me, d.demand),
        onRefresh: again,
        children: [
          if (warn != null)
            Box(
              color: C.yellow,
              onTap: () => context.open<void>(warn.$3),
              child: Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(warn.$1, style: T.title), Text(warn.$2, style: T.small)])), const Icon(Ph.next)]),
            ),
          for (final b in d.active) ActiveCard(b),
          if (d.requests.isNotEmpty) Heading('${plural(d.requests.length, 'customer')} want${d.requests.length == 1 ? 's' : ''} your trip'),
          for (final b in d.requests) _Request(b, again),
          if (warn == null) Heading(d.open.isEmpty ? 'Customer requests' : 'Customers asking for offers', action: 'See all', onTap: () => context.open<void>(const OpenRequestsPage())),
          if (warn == null && d.open.isEmpty) const Text('No open requests near your town or your trips. New ones show here at once.', style: T.muted),
          for (final (i, q) in d.open.take(4).indexed) ...[if (i > 0) const Divider(), OpenRequestRow(q)],
          Heading('Your trips', action: 'Post a trip', onTap: () => DriverShell.tab.value = 1),
          if (d.trips.isEmpty) const Text('Going back empty? Post the trip and earn on the way.', style: T.muted),
          for (final t in d.trips)
            Row(
              children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${t.from.short} to ${t.to.short}', style: T.strong), Text('${dayTime(t.leave)}, ${rupees(t.price)}', style: T.muted)])),
                const Gap(10),
                if (t.status == 'open')
                  Btn('Remove', () async {
                    await context.act('trip.cancel', {'id': t.id}, 'Trip removed.');
                    await again();
                  }, look: Look.line, small: true)
                else
                  const Tag.good('Booked'),
              ],
            ),
          if (d.leads.isNotEmpty) const Heading('Looking on your route'),
          for (final a in d.leads) Text('${a['name']}, ${plural((a['people'] as num).toInt(), 'passenger')}, ${Place.of(obj(a['pickup'])).short} to ${Place.of(obj(a['drop'])).short}. We told them about your trip.', style: T.small),
        ],
      );
    },
  );
}

/// The same highway sign that customers see, from the driver's side: which roads have people waiting.
class _DriverSign extends StatelessWidget {
  const _DriverSign(this.me, this.demand);
  final DriverAccount me;
  final List<Json> demand;

  @override
  Widget build(BuildContext context) {
    Place? town(String n) => context.read.cities.where((c) => c.name == n).firstOrNull;
    void post([Json? x]) {
      if (x != null) context.read.setSearch(from: town(x['from'] as String), to: town(x['to'] as String));
      DriverShell.tab.value = 1;
    }

    const soft = TextStyle(color: Color(0xFFDCEFE4), fontSize: 15, height: 1.35);
    return SignHead(
      children: [
        Row(
          children: [
            Expanded(child: Padding(padding: const EdgeInsets.only(left: 4, top: 4), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Hello, ${me.name.split(' ').first}', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.head.copyWith(color: C.white)), Text(me.planOn ? 'Plan on until ${dayName(dayKey(me.planUntil))}' : 'Plan is off', style: soft)]))),
            const SignBell(),
          ],
        ),
        if (demand.isNotEmpty) ...[
          const Gap(14),
          SignFrame([
            for (final x in demand.take(3))
              Semantics(
                button: true,
                child: InkWell(
                  onTap: () => post(x),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 12, 9),
                    child: Row(
                      children: [
                        Expanded(child: Text('${x['from']} to ${x['to']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: C.white, fontSize: 20, height: 1.2, fontWeight: FontWeight.w700))),
                        const Gap(10),
                        Text('${x['people']} looking', style: const TextStyle(color: C.white, fontSize: 16, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                ),
              ),
          ]),
        ],
        if (me.approved && me.planOn) ...[const Gap(14), Btn('Post a return trip', post, look: Look.go)],
      ],
    );
  }
}

class _Request extends StatelessWidget {
  const _Request(this.b, this.again);
  final Booking b;
  final Future<void> Function() again;
  @override
  Widget build(BuildContext context) => Box(
    onTap: () => context.open<void>(BookingPage(b.id)),
    child: Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${b.customerName}, ${plural(b.people, 'passenger')}', style: T.strong), Text('${b.pickup.short} to ${b.drop.short}\n${dayTime(b.leave)}', style: T.muted)])),
            const SizedBox(width: 10),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [Text(rupees(b.offer), style: T.price.copyWith(fontSize: 21)), if (b.offer < b.listed) Text('you asked ${rupees(b.listed)}', style: T.muted)]),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            RoundBtn(Ph.chat, 'Chat with ${b.customerName}', () => context.open<void>(ChatPage(tripId: b.tripId, customerId: b.customerId)), color: C.white),
            const SizedBox(width: 10),
            Expanded(
              child: b.status == 'requested'
                  ? Btn('Accept', () async {
                      final nav = Navigator.of(context);
                      if (await context.act('booking.accept', {'id': b.id}, 'The ride is booked.')) await nav.push<void>(MaterialPageRoute(builder: (_) => BookingPage(b.id)));
                      await again();
                    }, small: true)
                  : const Align(alignment: Alignment.centerLeft, child: Tag.warm('Waiting for customer')),
            ),
          ],
        ),
      ],
    ),
  );
}

class PostPage extends StatefulWidget {
  const PostPage({super.key});
  @override
  State<PostPage> createState() => _PostPageState();
}

class _PostPageState extends State<PostPage> {
  final _price = TextEditingController(text: '1800'), _usual = TextEditingController();
  TimeOfDay _time = const TimeOfDay(hour: 17, minute: 0);
  int? _seats;
  int _detour = 15;
  Terms _terms = const Terms(extraKm: 13);

  void _step(int by) => setState(() => _price.text = '${((int.tryParse(_price.text) ?? 0) + by).clamp(100, 100000)}');

  Future<void> _post(int seats) async {
    final app = context.read;
    if (app.from == null || app.to == null) return app.say('Choose both places.', error: true);
    final leave = istMoment(app.date, _time.hour, _time.minute);
    if (await context.act('trip.post', {'from': app.from!.toJson(), 'to': app.to!.toJson(), 'leave': leave.millisecondsSinceEpoch, 'seats': seats, 'price': int.tryParse(_price.text), 'regular': int.tryParse(_usual.text), 'detour': _detour, 'terms': _terms.toJson()}, 'Your trip is live.')) DriverShell.tab.value = 0;
  }

  void _editTerms() {
    var t = _terms;
    sheet<void>(context, 'What your price covers', (ctx) => [
      StatefulBuilder(builder: (_, set) => TermsEditor(t, (v) => set(() => t = v))),
      Btn('Save', () {
        setState(() => _terms = t);
        ctx.close();
      }),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final d = context.app.me?.driver;
    if (d == null || !d.approved || !d.planOn) {
      final plan = d?.approved == true;
      return Screen(title: 'Post a return trip', children: [Empty(plan ? 'Your plan is off' : 'Finish your registration', plan ? 'Start the monthly plan to post trips.' : 'Your documents must be approved before you post trips.', icon: Ph.road, button: 'Continue', onTap: () => context.open<void>(plan ? const PlanPage() : const RegisterPage()))]);
    }
    final seats = (_seats ?? d.seats).clamp(1, d.seats), price = int.tryParse(_price.text) ?? 0, usual = int.tryParse(_usual.text) ?? 0;
    return Screen(
      title: 'Post a return trip',
      footer: [Btn('Post trip', () => _post(seats), look: Look.go)],
      children: [
        const FromTo(fromLabel: 'Returning from', toLabel: 'Going to'),
        const DayChoice(),
        Lines([
          Line(Ph.clock, 'Leaving at', () async {
            final t = await showTimePicker(context: context, initialTime: _time);
            if (t != null) setState(() => _time = t);
          }, end: Text(clock(istMoment(dayKey(), _time.hour, _time.minute)), style: T.title)),
          Stepper2(label: 'Empty seats', value: seats, min: 1, max: d.seats, onChanged: (v) => setState(() => _seats = v)),
          Stepper2(label: 'Detour for pickup (km)', value: _detour, min: 2, max: 50, onChanged: (v) => setState(() => _detour = v)),
        ]),
        Box(
          child: Column(
            children: [
              const Text('Return price for the whole car', style: TextStyle(fontWeight: FontWeight.w600)),
              const Gap(4),
              Row(
                children: [
                  RoundBtn(Ph.minus, 'Lower price', () => _step(-50), color: C.white),
                  Expanded(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text('₹', style: TextStyle(fontSize: 38, fontWeight: FontWeight.w800)),
                        IntrinsicWidth(
                          child: Semantics(
                            label: 'Price in rupees',
                            child: TextField(controller: _price, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)], style: const TextStyle(fontSize: 38, fontWeight: FontWeight.w800, letterSpacing: -1), decoration: const InputDecoration(filled: false, isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 2, vertical: 8), border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: UnderlineInputBorder(borderSide: BorderSide(width: 2)))),
                          ),
                        ),
                      ],
                    ),
                  ),
                  RoundBtn(Ph.plus, 'Raise price', () => _step(50), color: C.white),
                ],
              ),
              if (usual > price) Text('Customers see ${((usual - price) * 100 / usual).round()}% less than usual', style: const TextStyle(color: C.good, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
        Field('Your usual fare on this route (optional)', _usual, number: true, max: 6, prefix: '₹', hint: 'What you really charge one way'),
        Lines([Line(Ph.receipt, 'What the price covers', _editTerms, text: '${_terms.extras}, ${plural(_terms.waitFree, 'hour')} free waiting')]),
        const Text('Customers on your road can join for a part of the way. The app lowers the fare by distance, never below half.', style: T.muted),
      ],
    );
  }
}

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key, this.first = false});
  final bool first;
  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _form = GlobalKey<FormState>();
  late final DriverAccount? _d = context.read.me?.driver;
  late final _name = TextEditingController(text: _d?.name ?? context.read.me?.name);
  late final _car = TextEditingController(text: _d?.car);
  late final _color = TextEditingController(text: _d?.color);
  late final _plate = TextEditingController(text: _d?.plate);
  late final _upi = TextEditingController(text: _d?.upi);
  late final _about = TextEditingController(text: _d?.card.about), _year = TextEditingController(text: _d?.card.year?.toString()), _perKm = TextEditingController(text: _d?.card.perKm?.toString());
  late String _type = _d?.card.carType ?? 'sedan';
  late int _bags = _d?.card.luggage ?? 2;
  late Place? _home = _d?.homePlace;
  late String? _insurance = _d?.insuranceUntil, _permit = _d?.permitUntil;
  late int _seats = _d?.seats ?? 4;
  late bool _ac = _d?.ac ?? true, _call = _d?.showPhone ?? true;
  String? _busy;

  static String? _need(String v) => v.length < 2 ? 'Fill this in.' : null;

  Future<void> _save() async {
    if (!formOk(_form)) return;
    if (_home == null) return context.read.say('Choose your town, so nearby customers find you.', error: true);
    final app = context.read, nav = Navigator.of(context), first = widget.first;
    final ok = await context.attempt(() async {
      await app.backend.call('driver.save', {'name': _name.text, 'car': _car.text, 'color': _color.text, 'plate': _plate.text, 'seats': _seats, 'upi': _upi.text, 'ac': _ac, 'showPhone': _call, 'carType': _type, 'luggage': _bags, 'year': int.tryParse(_year.text), 'perKm': int.tryParse(_perKm.text), 'about': _about.text, 'home': _home?.toJson(), 'insuranceUntil': _insurance, 'permitUntil': _permit});
      await app.refreshMe();
      app.say(first ? 'Saved. Now add your documents.' : 'Saved.');
    });
    // The driver home opens behind; the next step, documents, stays in front.
    if (ok && first) await nav.push<void>(MaterialPageRoute(builder: (_) => const RegisterPage()));
  }

  Future<void> _add(String kind, ImageSource from) async {
    final app = context.read;
    XFile? f;
    try {
      f = await ImagePicker().pickImage(source: from, maxWidth: 1800, maxHeight: 1800, imageQuality: 82);
    } on PlatformException {
      return app.say(from == ImageSource.camera ? 'Allow the camera for DirektCab in your phone settings.' : 'Allow photos for DirektCab in your phone settings.', error: true);
    }
    if (f == null || !mounted) return;
    setState(() => _busy = kind);
    await context.attempt(() async {
      final id = await app.backend.upload(await f!.readAsBytes());
      await app.backend.call('driver.doc', {'kind': kind, 'file': id});
      await app.refreshMe();
      app.say('Added.');
    });
    if (mounted) setState(() => _busy = null);
  }

  void _choose(String kind, String name) => sheet<void>(
    context,
    name,
    (ctx) => [
      Text(kind.startsWith('car_') ? 'Use a clear photo in daylight. Customers see it.' : kind == 'photo' ? 'Use a clear photo of your face. Customers see it.' : 'Keep the whole paper in the picture, with all text easy to read.', style: T.muted),
      Btn('Take a photo', () {
        ctx.close();
        _add(kind, ImageSource.camera);
      }, icon: Ph.camera),
      Btn('Choose from phone', () {
        ctx.close();
        _add(kind, ImageSource.gallery);
      }, look: Look.line, icon: Ph.image),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final app = context.app, d = app.me?.driver;
    return Screen(
      title: 'Driver registration',
      sub: d?.approved == true ? 'Approved' : 'Car details and documents',
      footer: d != null && const ['draft', 'rejected'].contains(d.status) ? [Btn('Send for checking', () => context.act('driver.submit', const {}, 'Sent for checking.'))] : null,
      children: [
        if (d?.status == 'pending') const Box(color: C.warm, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Text('We are checking your documents', style: T.strong), Text('You get a message when it is done.', style: T.small)])),
        if (d?.status == 'rejected') Box(border: C.bad, width: 2, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [const Text('Please fix this', style: TextStyle(color: C.bad, fontWeight: FontWeight.w800)), Text(d!.reason ?? '')])),
        if (d?.approved == true && !d!.planOn) Box(child: Column(children: [const Good('Your documents are approved', icon: Ph.check), const SizedBox(height: 12), Btn('Start monthly plan', () => context.open<void>(const PlanPage()))])),
        if (d != null) ...[
          Row(children: [const Expanded(child: Text('Documents', style: T.title)), Text('${d.docs.length} of 5 added', style: T.muted)]),
          Lines([
            for (final e in {...docNames, 'photo': 'Your photo (customers see this)', 'car_front': 'Car from the front', 'car_inside': 'Seats and inside', 'car_boot': 'Boot space'}.entries)
              Line(
                e.key == 'photo' ? Ph.account : e.key.startsWith('car_') ? Ph.camera : Ph.doc,
                e.value,
                _busy == null ? () => _choose(e.key, e.value) : null,
                end: _busy == e.key
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: C.ink))
                    : (e.key == 'photo' ? d.photo != null : e.key.startsWith('car_') ? d.card.photos.any((p) => 'car_${p.kind}' == e.key) : d.docs.contains(e.key))
                    ? const Text('Added', style: TextStyle(color: C.good, fontWeight: FontWeight.w800))
                    : const Text('Upload', style: T.strong),
              ),
          ]),
          const Row(children: [Icon(Ph.lock, size: 20, color: C.muted), SizedBox(width: 10), Expanded(child: Text('Only you and our checking team can see your documents.', style: T.muted))]),
          const Text('Your car', style: T.title),
        ],
        Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Field('Full name', _name, caps: TextCapitalization.words, max: 50, check: _need),
              const SizedBox(height: 12),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: Field('Car model', _car, hint: 'Dzire', caps: TextCapitalization.words, max: 40, check: _need)), const SizedBox(width: 10), Expanded(child: Field('Colour', _color, hint: 'White', caps: TextCapitalization.words, max: 20, check: _need))]),
              const SizedBox(height: 12),
              Field('Car number', _plate, hint: 'RJ14TA1234', caps: TextCapitalization.characters, max: 14, check: _need),
              const SizedBox(height: 12),
              Field('UPI ID (customers pay here)', _upi, hint: 'name@bank', max: 100, check: (v) => v.contains('@') ? null : 'Enter a UPI ID, like name@bank.'),
              const SizedBox(height: 14),
              Choice(options: const {'hatchback': 'Small', 'sedan': 'Sedan', 'suv': 'SUV', 'tempo': 'Tempo'}, value: _type, onChanged: (v) => setState(() => _type = v)),
              const Gap(12),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: Field('Car year', _year, number: true, max: 4, hint: '2022')), const Gap(10), Expanded(child: Field('Rate per km', _perKm, number: true, max: 3, prefix: '₹', hint: '13'))]),
              const Gap(8),
              Lines([
                Line(Ph.pin, 'Your town', () async {
                  final p = await pickPlace(context, 'Your town');
                  if (p != null) setState(() => _home = p);
                }, text: _home?.name ?? 'Customers nearby find you'),
                Stepper2(label: 'Passenger seats', value: _seats, min: 1, max: 12, onChanged: (v) => setState(() => _seats = v)),
                Stepper2(label: 'Bags that fit', value: _bags, min: 0, max: 20, onChanged: (v) => setState(() => _bags = v)),
                SwitchListTile(contentPadding: EdgeInsets.zero, value: _ac, onChanged: (v) => setState(() => _ac = v), title: const Text('Car has AC', style: TextStyle(fontWeight: FontWeight.w600))),
                SwitchListTile(contentPadding: EdgeInsets.zero, value: _call, onChanged: (v) => setState(() => _call = v), title: const Text('Show my mobile number on my web page', style: TextStyle(fontWeight: FontWeight.w600))),
                for (final (name, date, set) in [('Insurance valid until', _insurance, (String v) => _insurance = v), ('Permit valid until', _permit, (String v) => _permit = v)])
                  Line(Ph.calendar, name, () async {
                    final v = await pickDay(context, date != null && date.compareTo(dayKey()) > 0 ? date : dayAfter(30), days: 3650);
                    if (v != null) setState(() => set(v));
                  }, text: date == null ? 'We remind you before it ends' : longDay(date)),
              ]),
              const Gap(8),
              Field('About you (optional)', _about, lines: 3, max: 400, hint: 'Years of driving, languages, routes you know', caps: TextCapitalization.sentences),
              const Gap(16),
              Btn(d == null ? 'Save and add documents' : 'Save changes', _save, look: d == null ? Look.main : Look.line),
            ],
          ),
        ),
        if (widget.first) Btn('Use as customer instead', () => app.setRole(Role.customer), look: Look.plain),
      ],
    );
  }
}

class PlanPage extends StatefulWidget {
  const PlanPage({super.key});
  @override
  State<PlanPage> createState() => _PlanPageState();
}

class _PlanPageState extends State<PlanPage> {
  final _ref = TextEditingController();

  Future<void> _online() async {
    String? url;
    final ok = await context.attempt(() async => url = obj(await context.read.backend.call('plan.online'))['url'] as String);
    if (ok && mounted) await openUri(context, Uri.parse(url!), 'The payment page did not open. Try again.');
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app, me = app.me;
    if (me == null) return const SizedBox();
    final d = me.driver, s = me.settings;
    return Screen(
      title: 'Monthly plan',
      onRefresh: app.refreshMe,
      children: [
        const Text('One plan. Keep every rupee of your fare.', style: T.hero),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Text(rupees(s.planPrice), style: const TextStyle(fontSize: 68, height: 1, fontWeight: FontWeight.w800, letterSpacing: -2)), const SizedBox(width: 8), Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('for ${s.planDays} days', style: T.strong))]),
        Box(
          color: C.ink,
          child: Column(
            children: [
              for (final (i, t) in const ['0% commission on every trip', 'Customers call and chat with you directly', 'Your own web page with a QR code', 'Customer requests near your town', 'Income, expenses and reminders'].indexed)
                Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 10), child: Row(children: [const Icon(Ph.check, color: C.yellow), const SizedBox(width: 10), Expanded(child: Text(t))])),
            ],
          ),
        ),
        if (d?.planOn == true) Box(child: Good('Your plan is on until ${dayName(dayKey(d!.planUntil))}', icon: Ph.check)),
        if (d?.approved != true) ...[
          const Text('Your documents must be approved first.'),
          Btn('Go to documents', () => context.open<void>(const RegisterPage())),
        ] else if (d!.paying != null)
          Box(color: C.warm, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [const Text('We are checking your payment', style: T.strong), Text('Reference ${d.paying!.ref}, sent ${d.paying!.at == null ? '' : ago(d.paying!.at!)}.', style: T.small)]))
        else ...[
          if (s.onlinePay) Btn(d.planOn ? 'Renew now' : 'Pay ${rupees(s.planPrice)}', _online),
          if (s.businessUpi.isNotEmpty)
            Box(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(s.onlinePay ? 'Or pay by UPI yourself' : d.planOn ? 'Renew early' : 'Pay by UPI', style: T.title),
                  const SizedBox(height: 8),
                  Text('1. Pay ${rupees(s.planPrice)} to ${s.businessUpi}'),
                  const SizedBox(height: 10),
                  Btn('Open UPI app', () => payUpi(context, id: s.businessUpi, name: 'DirektCab', amount: s.planPrice, note: 'DirektCab plan'), look: Look.line),
                  const SizedBox(height: 14),
                  Field('2. Enter the 12-digit reference (UTR)', _ref, number: true, max: 12),
                  const SizedBox(height: 10),
                  Btn('Send for confirmation', () => context.act('plan.pay', {'ref': _ref.text}, 'Sent. We will confirm soon.'), look: s.onlinePay ? Look.line : Look.main),
                ],
              ),
            ),
          if (!s.onlinePay && s.businessUpi.isEmpty) const Box(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Text('Payments open soon', style: T.strong), Text('Our team has not added a payment method yet.', style: T.muted)])),
        ],
      ],
    );
  }
}
