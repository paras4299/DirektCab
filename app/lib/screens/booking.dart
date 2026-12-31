import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../ride_map.dart';
import '../tracking.dart';
import '../ui.dart';
import 'chat.dart';
import 'cng.dart';
import 'customer.dart';
import 'places.dart' show myPlace;
import 'requests.dart' show PostRequestPage;

/// One ride from request to rating, for the customer, the driver and the admin.
class BookingPage extends StatefulWidget {
  const BookingPage(this.id, {super.key});
  final String id;
  @override
  State<BookingPage> createState() => _BookingPageState();
}

class _BookingPageState extends State<BookingPage> {
  final _load = GlobalKey<LoadState<Booking>>();
  StreamSubscription<Json>? _positions;
  Json? _pos, _spot;

  @override
  void initState() {
    super.initState();
    _positions = context.read.positions.stream.where((e) => e['id'] == widget.id).listen((e) => setState(() => e['t'] == 'spot' ? _spot = e : _pos = e));
  }

  @override
  void dispose() {
    _positions?.cancel();
    super.dispose();
  }

  Future<void> _again() async => _load.currentState?.again();
  Future<bool> _do(String name, [Json more = const {}, String? done]) async {
    final ok = await context.act(name, {'id': widget.id, ...more}, done);
    await _again();
    return ok;
  }

  @override
  Widget build(BuildContext context) => Load<Booking>(
    key: _load,
    title: 'Booking',
    get: () async => Booking.of(obj(await context.read.backend.call('booking', {'id': widget.id}))),
    onData: (b) {
      final t = context.read.tracking;
      if (t.bookingId == b.id && !b.active) unawaited(t.stop());
      final app = context.read;
      _spotNow(b) && app.shareSpot ? app.spot.start(b.id) : (app.spot.bookingId == b.id ? app.spot.stop() : null);
    },
    build: (context, b, again) {
      final p = _pos;
      if (p != null && b.active && (b.position == null || (p['at'] as num) > b.position!.at.millisecondsSinceEpoch)) {
        b
          ..position = CarPosition.of(p)
          ..leftKm = (p['leftKm'] as num?)?.toInt()
          ..offRoute = p['offRoute'] != null
          ..eta = p['eta'] == null ? null : DateTime.fromMillisecondsSinceEpoch((p['eta'] as num).toInt());
      }
      if (_spot != null && b.isDriver && b.spot != null) b.spot = CarPosition((_spot!['lat'] as num).toDouble(), (_spot!['lng'] as num).toDouble(), DateTime.now());
      return _view(context, b, again);
    },
  );

  /// The customer may show where he stands: from 3 hours before pickup until the trip starts.
  static bool _spotNow(Booking b) => b.me == 'customer' && const ['confirmed', 'arrived'].contains(b.status) && b.leave.difference(DateTime.now()).inMinutes < 180;

  Widget _view(BuildContext context, Booking b, Future<void> Function() again) {
    final driver = b.isDriver, customer = b.me == 'customer', myTurn = (b.status == 'requested' && driver) || (b.status == 'countered' && customer);
    final otherName = driver ? b.customerName : b.driver.name, phone = driver ? b.customerPhone : b.driver.phone, app = context.app;
    final (title, text) = switch (b.status) {
      'requested' => driver ? ('${b.customerName} wants this trip', 'Accept, offer your price, or decline.') : ('Waiting for ${b.driver.firstName}', 'We tell you as soon as the driver answers.'),
      'countered' => driver ? ('Waiting for ${b.customerName}', 'You offered ${rupees(b.offer)}.') : ('${b.driver.firstName} offers ${rupees(b.offer)}', 'Agree to book, or withdraw your request.'),
      'confirmed' => ('Booked for ${clock(b.leave)}', '${dayName(dayKey(b.leave))}. ${driver ? 'Call the customer before you leave.' : b.readyAt != null ? '${b.driver.firstName} confirmed again and is coming.' : 'The driver will call you before pickup.'}'),
      'arrived' => driver ? ('You are at pickup', 'Ask the customer for the start code.') : ('Your driver is here', 'Check the car number, then tell the start code.'),
      'live' => (b.eta == null ? 'On the way' : 'Arriving about ${clock(b.eta!)}', b.position == null ? 'Waiting for the car location' : '${b.leftKm == null ? 'Car seen' : '${b.leftKm} km left, updated'} ${ago(b.position!.at)}'),
      'done' => ('Trip complete', driver ? 'Collect ${rupees(b.price)}. Do not ask for more.' : 'Pay ${rupees(b.price)} to your driver, nothing more.'),
      'declined' => ('Not accepted', driver ? 'You did not take this request.' : 'This driver could not take your trip.'),
      _ => ('Cancelled', [if (b.cancelledBy != null) 'By the ${b.cancelledBy}.', if (b.reason != null) '${b.reason}.', if (b.fee > 0) 'Late cancellation fee: ${rupees(b.fee)}.'].join(' ')),
    };
    final done = b.status == 'done' || b.closed, share = b.active && b.share != null;
    return MapSheet(
      start: b.status == 'live' ? .46 : done ? .72 : .6,
      map: RideMap(route: b.route, from: b.pickup, to: b.drop, car: done ? null : b.position, person: driver && (b.status == 'confirmed' || b.status == 'arrived') ? b.spot : null, round: false, pad: const EdgeInsets.fromLTRB(60, 130, 96, 60)),
      top: [
        FloatBtn(Ph.back, 'Back', () => context.close()),
        const Spacer(),
        if (driver && b.active)
          FloatBtn(Ph.navigate, 'Navigate in Google Maps', () => openMaps(context, mapsRoute(context.read, b.status == 'live' ? b.drop : b.pickup)), text: b.status == 'live' ? 'Navigate to drop' : 'Navigate to pickup')
        else
          FloatBtn(Ph.map, 'Open in Google Maps', () => openMaps(context, b.active && b.position != null ? mapsPoint(b.position!.lat, b.position!.lng) : mapsRoute(context.read, b.drop, from: b.pickup)), text: b.active && b.position != null ? 'Car in Google Maps' : 'Google Maps'),
      ],
      footer: _footer(context, b, myTurn),
      children: [
        Semantics(liveRegion: true, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Text(title, style: T.hero.copyWith(fontSize: 29)), const Gap(3), Text(text, style: T.muted.copyWith(fontSize: 17))])),
        if (b.offRoute && b.status == 'live') Padding(padding: const EdgeInsets.only(top: 14), child: Box(color: C.badSoft, child: Row(children: [const Icon(Ph.warning, color: C.bad), const Gap(12), Expanded(child: Text(driver ? 'You are off the planned route. Tell your customer why.' : 'The car is off the planned route. If you feel unsafe, use Emergency.', style: const TextStyle(color: C.bad, fontWeight: FontWeight.w600)))]))),
        if (customer && b.status == 'confirmed' && b.readyLate && b.readyAt == null) const Padding(padding: EdgeInsets.only(top: 14), child: Box(color: C.warm, child: Row(children: [Icon(Ph.warning), Gap(12), Expanded(child: Text('Your driver has not confirmed again yet. Please call now to be sure.', style: TextStyle(fontWeight: FontWeight.w600)))]))),
        if (b.code != null)
          Padding(
            padding: const EdgeInsets.only(top: 18),
            child: Box(
              color: C.yellow,
              child: Row(
                children: [
                  const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Start code', style: T.title), Text('Tell the driver only when you sit in the car.', style: T.small)])),
                  const Gap(12),
                  Semantics(label: 'Start code ${b.code!.split('').join(' ')}', excludeSemantics: true, child: Text(b.code!, style: const TextStyle(fontSize: 38, height: 1.1, fontWeight: FontWeight.w800, letterSpacing: 4))),
                ],
              ),
            ),
          ),
        const Gap(20),
        if (driver)
          Row(children: [Face(name: b.customerName, size: 58), const Gap(14), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(b.customerName, style: T.title), Text(plural(b.people, 'passenger'), style: T.muted)]))])
        else ...[
          DriverHead(b.driver, onTap: b.me == 'admin' ? null : () => context.open<void>(DriverPage(b.driver.id))),
          if (b.status == 'confirmed' || b.status == 'arrived') Padding(padding: const EdgeInsets.only(top: 14), child: Row(children: [const Expanded(child: Text('Look for this number plate', style: T.muted)), const Gap(12), Plate(b.driver.plate, big: true)])),
        ],
        const Gap(16),
        if (!b.closed || !driver) ...[
          Row(
            children: [
              if (app.me?.settings.calls ?? true) Expanded(child: Btn('Free call', () => driver ? context.read.calls.start({'customerId': b.customerId}, name: b.customerName) : callDriver(context, b.driver), icon: Ph.phone)),
              if (phone != null) ...[if (app.me?.settings.calls ?? true) const Gap(8), Expanded(child: Btn(!driver && b.driver.team ? 'Call DirektCab' : 'Phone call', () => callPhone(context, phone), look: Look.line))],
            ],
          ),
          const Gap(8),
        ],
        Row(
          children: [
            for (final (i, (icon, label, go)) in <(IconData, String, VoidCallback)>[
              if (phone != null) (Ph.whatsapp, 'WhatsApp', () => openWhatsApp(context, 'Hello ${otherName.split(' ').first}, about our DirektCab trip ${way(b.pickup, b.drop)}, ${dayTime(b.leave)}.', phone: phone)),
              (Ph.chat, 'Chat', () => context.open<void>(ChatPage(tripId: b.tripId, customerId: driver ? b.customerId : null))),
              if (share) (Ph.share, 'Live link', () => _share(context, b)),
            ].indexed) ...[
              if (i > 0) const Gap(8),
              Expanded(child: Semantics(button: true, child: Material(color: C.fill, borderRadius: BorderRadius.circular(12), child: InkWell(borderRadius: BorderRadius.circular(12), onTap: go, child: SizedBox(height: 68, child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(icon, size: 25), const Gap(5), Text(label, style: const TextStyle(fontSize: 14, height: 1.1, fontWeight: FontWeight.w600))])))))),
            ],
          ],
        ),
        if (customer && b.driver.team && phone != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text('The phone number is our team. We connect you with ${b.driver.firstName}.', style: T.muted)),
        if (b.active && driver && (app.me?.settings.cng ?? true)) Padding(padding: const EdgeInsets.only(top: 14), child: Line(Ph.fuel, 'CNG pumps on this road', () => context.open<void>(CngPage(bookingId: b.id, from: b.pickup, to: b.drop)), text: 'Gas and line, told by other drivers')),
        if (b.active && driver) Padding(padding: const EdgeInsets.only(top: 18), child: _LocationBox(b)),
        if (_spotNow(b)) Padding(padding: const EdgeInsets.only(top: 18), child: _SpotBox(b)),
        if (b.passenger != null) Padding(padding: const EdgeInsets.only(top: 18), child: Line(Ph.family, b.passenger!.name, driver && b.passenger!.phone.isNotEmpty ? () => callPhone(context, b.passenger!.phone) : null, text: 'Is travelling, ${b.passenger!.phone}', end: driver ? const Icon(Ph.phone, size: 22) : null)),
        const Gap(24),
        RouteLine(b.pickup.name, b.route?.local == true ? 'Back at the pickup place' : b.drop.name, fromSub: dayTime(b.leave), toSub: b.route?.local == true ? '${b.route!.minutes ~/ 60} hours, ${b.km} km' : '${b.km} km'),
        const Padding(padding: EdgeInsets.symmetric(vertical: 18), child: Divider()),
        if (b.waiting && b.offer != b.listed) Padding(padding: const EdgeInsets.only(bottom: 8), child: Pair('Listed price', rupees(b.listed))),
        Pair(b.fare != null ? 'Agreed fare' : b.offerBy == 'driver' ? "Driver's price" : driver ? "Customer's offer" : 'Your offer', rupees(b.price), bold: true, big: true),
        const Gap(8),
        TermsList(b.terms, km: b.km, hours: b.route?.local == true ? b.route!.minutes ~/ 60 : null),
        if (b.note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text('Note: ${b.note}')),
        if (b.me != 'admin' && (app.me?.settings.supportPhone ?? '').isNotEmpty) ...[const Gap(14), Line(Ph.support, 'Need help with this trip?', () => callPhone(context, app.me!.settings.supportPhone), text: 'Call our team, ${app.me!.settings.supportPhone}')],
        if (b.fare != null && !b.closed) TextButton.icon(style: TextButton.styleFrom(foregroundColor: C.ink, alignment: Alignment.centerLeft, padding: EdgeInsets.zero), onPressed: () => openWhatsApp(context, _agreement(b)), icon: const Icon(Ph.whatsapp, size: 22), label: Text(b.status == 'done' ? 'Send the receipt on WhatsApp' : 'Send the fare agreement on WhatsApp', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, decoration: TextDecoration.underline))),
        if (b.status == 'done' && driver) ...[
          const Gap(18),
          Heading(b.paid == null ? 'How were you paid?' : 'Paid by ${b.paid == 'upi' ? 'UPI' : 'cash'}'),
          if (b.paid == null) Padding(padding: const EdgeInsets.only(top: 10), child: Choice(options: const {'upi': 'UPI', 'cash': 'Cash'}, value: null, onChanged: (v) => _do('booking.paid', {'method': v}, 'Saved.'))),
        ],
        if (b.status == 'done' && customer) ...[
          const Gap(18),
          Heading(b.paid == null ? 'Pay ${b.driver.firstName} by UPI or cash' : 'The driver marked this trip as paid'),
          if (b.paid == null && b.driver.upi != null) ...[
            const Gap(10),
            Btn('Open UPI app', () => payUpi(context, id: b.driver.upi!, name: b.driver.name, amount: b.price, note: 'DirektCab trip'), look: Look.line, icon: Ph.wallet),
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: C.ink),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: b.driver.upi!));
                app.say('UPI ID copied.');
              },
              icon: const Icon(Ph.copy, size: 20),
              label: Text('UPI ID: ${b.driver.upi}', style: const TextStyle(fontSize: 16)),
            ),
          ],
        ],
      ],
    );
  }

  String _agreement(Booking b) => [
    b.status == 'done' ? 'DirektCab receipt' : 'DirektCab trip agreement',
    '${b.pickup.name} to ${b.drop.name}',
    dayTime(b.leave),
    'Driver: ${b.driver.name}, ${b.driver.color} ${b.driver.car}, ${Plate.spaced(b.driver.plate)}',
    'Fare: ${rupees(b.price)}',
    'Toll: ${b.terms.toll ? 'included' : 'extra'}. Parking: ${b.terms.parking ? 'included' : 'extra'}. Driver allowance: ${b.terms.allowance ? 'included' : 'extra'}. Free waiting: ${plural(b.terms.waitFree, 'hour')}.${b.terms.extraKm == null ? '' : ' Extra distance: ${rupees(b.terms.extraKm!)} per km.'}',
    if (b.status == 'done') 'Paid: ${b.paid == null ? 'not marked yet' : b.paid == 'upi' ? 'UPI' : 'cash'}',
  ].join('\n');

  List<Widget> _footer(BuildContext context, Booking b, bool myTurn) => [
    if (myTurn) ...[
      Btn('Agree to ${rupees(b.offer)}', () async {
        await askPlace(context, driver: b.isDriver);
        await _do('booking.accept', const {}, 'The ride is booked.');
      }, look: Look.go),
      Row(
        children: [
          if (b.isDriver) Expanded(child: Btn('Offer price', () => _counter(context, b), look: Look.line)),
          if (b.isDriver) const SizedBox(width: 10),
          Expanded(child: Btn('Decline', () => _do('booking.decline'), look: Look.line)),
        ],
      ),
    ] else if (b.waiting && b.me != 'admin')
      Btn('Withdraw', () => _do('booking.decline'), look: Look.line),
    if (b.isDriver && b.status == 'confirmed' && b.readyAt == null && b.leave.difference(DateTime.now()).inHours < 12) Btn('Yes, I am coming on time', () => _do('booking.ready', const {}, 'We told the customer.'), look: Look.go),
    if (b.active && b.isDriver)
      switch (b.status) {
        'confirmed' => Btn('I have reached pickup', () => _do('booking.arrived'), look: b.readyAt == null && b.leave.difference(DateTime.now()).inHours < 12 ? Look.line : Look.go),
        'arrived' => Btn('Enter start code', () => _start(context, b), look: Look.go),
        _ => Btn('Complete trip', () => _finish(context, b), look: Look.go),
      },
    if (b.active && b.me != 'admin')
      Row(
        children: [
          Expanded(child: Btn('Emergency', () => _emergency(context, b), look: Look.danger, icon: Ph.warning)),
          if (b.status != 'live') const SizedBox(width: 10),
          if (b.status != 'live') Expanded(child: Btn('Cancel', () => _cancel(context, b), look: Look.line)),
        ],
      ),
    if (b.status == 'done' && b.me == 'customer')
      b.rating == null ? Btn('Rate this trip', () => context.open<void>(RatePage(b))) : const Good('Thank you for rating this trip.', icon: Ph.check),
    if ((b.closed || b.status == 'done') && b.me == 'customer')
      Btn(b.closed ? 'Find another driver' : 'Book this route again', () {
        final app = context.read, day = dayKey(b.leave).compareTo(dayKey()) >= 0 ? dayKey(b.leave) : dayKey();
        app.setSearch(from: b.pickup, to: b.route?.local == true ? null : b.drop, people: b.people, date: day);
        if (b.route?.local == true) {
          app.setTrip(kind: Kind.local, hours: b.route!.minutes ~/ 60);
          context.open<void>(const PostRequestPage(kind: Kind.local));
          return;
        }
        context.open<void>(ResultsPage(from: b.pickup, to: b.drop, people: b.people, date: day));
      }, look: b.closed ? Look.main : Look.line),
  ];

  void _counter(BuildContext c, Booking b) => askText(
    c,
    title: 'Offer your price',
    label: 'Full price with toll (₹)',
    value: '${b.offer}',
    number: true,
    max: 6,
    button: 'Send offer',
    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
    save: (v) => _do('booking.counter', {'price': int.tryParse(v)}, 'Offer sent.'),
  );

  void _start(BuildContext c, Booking b) => askText(
    c,
    title: "Enter the customer's start code",
    label: '4-digit code',
    number: true,
    max: 4,
    button: 'Start trip',
    style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: 12),
    save: (v) async {
      final ok = await _do('booking.start', {'code': v}, 'Trip started.');
      if (ok && c.mounted) await shareLocation(c, b.id);
      return ok;
    },
  );

  void _finish(BuildContext c, Booking b) => sheet<void>(
    c,
    'Complete this trip?',
    (ctx) => [
      Text('Collect ${rupees(b.price)} from the customer. Do not ask for more.'),
      Btn('Yes, complete trip', () async {
        if (await _do('booking.done') && ctx.mounted) ctx.close();
      }),
      Btn('Not yet', () => ctx.close(), look: Look.line),
    ],
  );

  void _cancel(BuildContext c, Booking b) {
    final s = c.read.me!.settings, late = !b.isDriver && b.leave.difference(DateTime.now()).inMinutes < s.freeCancelHours * 60;
    sheet<void>(
      c,
      'Cancel this booking?',
      (ctx) => [
        Text(
          b.isDriver
              ? 'This lowers your completed-trips score. The customer will be told.'
              : late && s.cancelFee > 0
              ? 'It is less than ${plural(s.freeCancelHours, 'hour')} to pickup, so a fee of ${rupees(s.cancelFee)} applies.'
              : 'There is no fee.',
        ),
        for (final r in b.isDriver ? const ['Car problem', 'Personal reason', 'Customer not reachable'] : const ['Plans changed', 'Found another ride', 'Driver not reachable', 'Driver asked for extra money'])
          Btn(r, () async {
            if (await _do('booking.cancel', {'reason': r}, 'Booking cancelled.') && ctx.mounted) ctx.close();
          }, look: Look.line),
        Btn('Keep booking', () => ctx.close()),
      ],
    );
  }

  String _link(BuildContext c, Booking b) => '${c.read.server['shareUrl'] ?? ''}${b.share}';

  void _share(BuildContext c, Booking b) {
    final link = _link(c, b), text = 'Follow my cab live, ${way(b.pickup, b.drop)}. Car ${Plate.spaced(b.driver.plate)}, driver ${b.driver.name}: $link';
    sheet<void>(c, 'Share live location', (ctx) => [
      const Text('Anyone with the link sees the car moving on a map, without the app. It stops when the trip ends.', style: T.muted),
      Btn('Send on WhatsApp', () => openWhatsApp(ctx, text), icon: Ph.whatsapp),
      if (b.position != null) Btn('Car in Google Maps', () => openMaps(ctx, mapsPoint(b.position!.lat, b.position!.lng)), look: Look.line, icon: Ph.map),
      if (!b.isDriver && b.driver.phone != null)
        Btn('Send my pickup point to the driver', () async {
          final p = await myPlace(ctx);
          if (p != null && ctx.mounted) await openWhatsApp(ctx, 'My pickup point: ${mapsPoint(p.lat, p.lng)}', phone: b.driver.phone);
        }, look: Look.line, icon: Ph.here),
      Btn('Copy the link', () async {
        final app = ctx.read;
        await Clipboard.setData(ClipboardData(text: link));
        app.say('Live link copied.');
      }, look: Look.line, icon: Ph.copy),
      Btn('More ways to share', () => shareText(ctx, text), look: Look.plain),
    ]);
  }

  void _emergency(BuildContext c, Booking b) {
    final app = c.read, contact = app.me?.contact;
    final msg = 'I need help. Trip: ${b.pickup.name} to ${b.drop.name}. Car ${b.driver.plate}, driver ${b.driver.name}.${b.share == null ? '' : ' Live trip: ${_link(c, b)}'}';
    sheet<void>(
      c,
      'Emergency help',
      color: C.bad,
      (ctx) => [
        const Text('Call 112 first if you are in danger.'),
        Btn('Call 112', () => callPhone(ctx, '112'), look: Look.danger, icon: Ph.phone),
        if (contact != null)
          Btn('Message ${contact.name}', () => openUri(ctx, Uri.parse('sms:+91${contact.phone}?body=${Uri.encodeComponent(msg)}'), 'Messages could not open. Call ${contact.phone}.'), look: Look.line)
        else
          const Text('Add an emergency contact in Account to message them from here.', style: T.muted),
        Btn('Alert the DirektCab team', () async {
          Json where = const {};
          if (!app.backend.preview) {
            try {
              // Uses location only when it is already allowed; help is never delayed by a question.
              if (await Tracking.known() case final p?) where = {'lat': p.latitude, 'lng': p.longitude};
            } catch (_) {
              where = const {};
            }
          }
          if (!ctx.mounted) return;
          if (await ctx.act('sos', {'id': b.id, ...where}, 'The DirektCab team has been alerted. Call 112 if you are in danger.') && ctx.mounted) ctx.close();
        }, look: Look.line),
        Btn('Close', () => ctx.close(), look: Look.plain),
      ],
    );
  }
}

/// Asks for location before a ride is confirmed, with the reason first. A "Not now" never stops the booking.
Future<void> askPlace(BuildContext c, {required bool driver}) async {
  final app = c.read, ok = !app.backend.preview && await Tracking.allowed();
  if (ok && (driver || app.shareSpot)) return;
  if (app.backend.preview && (driver ? _shownDriver : app.shareSpot)) return;
  if (!c.mounted) return;
  final yes = await sheet<bool>(
    c,
    driver ? 'Let your customer see your car' : 'Let your driver find you',
    (ctx) => [
      Text(driver ? 'DirektCab collects your location to show your car to the customer during a booking, even when the app is closed or not in use.' : 'From 3 hours before pickup until the trip starts, your driver sees where you are standing. At all other times it is off.'),
      Text(driver ? 'It starts with the ride and stops when the trip ends, or when you tap Stop.' : 'Only the driver of your confirmed ride sees it, and you can turn it off in the booking.', style: T.muted),
      Btn('Allow location', () => ctx.close(true), look: Look.go, icon: Ph.gps),
      Btn('Not now', () => ctx.close(false), look: Look.line),
    ],
  );
  if (yes != true) return;
  if (app.backend.preview) {
    driver ? _shownDriver = true : app.shareSpot = true;
    return;
  }
  final problem = await Tracking.allow();
  if (problem != null) return app.say(problem, error: true);
  if (!driver) {
    app
      ..shareSpot = true
      ..savePrefs();
  }
}

bool _shownDriver = false;

class _SpotBox extends StatefulWidget {
  const _SpotBox(this.b);
  final Booking b;
  @override
  State<_SpotBox> createState() => _SpotBoxState();
}

class _SpotBoxState extends State<_SpotBox> {
  Future<void> _flip(bool v) async {
    final app = context.read;
    if (v) {
      await askPlace(context, driver: false);
      if (app.shareSpot) app.spot.start(widget.b.id);
    } else {
      app
        ..shareSpot = false
        ..savePrefs();
      await app.spot.off(widget.b.id);
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final on = context.app.shareSpot;
    return Box(
      pad: 14,
      child: Row(
        children: [
          Icon(on ? Ph.gps : Ph.gpsOff, color: on ? C.good : C.muted),
          const Gap(12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('Show the driver where I am', style: T.strong), Text(on ? 'On until the trip starts, while the app is open.' : 'Off. The driver goes to the pickup address.', style: T.muted)])),
          const Gap(8),
          Switch(value: on, onChanged: _flip),
        ],
      ),
    );
  }
}

/// Explains why location is needed before the phone asks for it.
Future<void> shareLocation(BuildContext c, String id) async {
  final app = c.read;
  if (!app.backend.preview && !await Tracking.allowed()) {
    if (!c.mounted) return;
    final yes = await sheet<bool>(
      c,
      'Share your location during this ride',
      (ctx) => [
        const Text('DirektCab collects your location to show your car to the customer during a booking, even when the app is closed or not in use.'),
        const Text('It stops when the trip ends, or when you tap Stop.', style: T.muted),
        Btn('Continue', () => ctx.close(true)),
        Btn('Not now', () => ctx.close(false), look: Look.line),
      ],
    );
    if (yes != true) return;
  }
  await app.tracking.start(id);
}

class _LocationBox extends StatelessWidget {
  const _LocationBox(this.b);
  final Booking b;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: context.read.tracking,
    builder: (context, _) {
      final on = context.read.tracking.bookingId == b.id;
      return Box(
        child: Row(
          children: [
            Icon(on ? Ph.gps : Ph.gpsOff, color: on ? C.good : C.muted),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('Location sharing', style: T.strong), Text(on ? 'On. Your customer sees your car.' : 'Off. The customer cannot see your car.', style: T.muted)])),
            const SizedBox(width: 10),
            Btn(on ? 'Stop' : 'Start', () => on ? context.read.tracking.stop() : shareLocation(context, b.id), look: on ? Look.line : Look.main, small: true),
          ],
        ),
      );
    },
  );
}

class RatePage extends StatefulWidget {
  const RatePage(this.b, {super.key});
  final Booking b;
  @override
  State<RatePage> createState() => _RatePageState();
}

class _RatePageState extends State<RatePage> {
  int _stars = 0;
  bool _extra = false;
  final _text = TextEditingController();

  Future<void> _send() async {
    if (_stars == 0) return context.read.say('Tap a star to rate.', error: true);
    if (await context.act('booking.rate', {'id': widget.b.id, 'rating': _stars, 'overcharge': _extra, 'review': _text.text}, 'Thank you for your rating.') && mounted) context.close();
  }

  @override
  Widget build(BuildContext context) => Screen(
    title: 'Rate your trip',
    footer: [Btn('Submit', _send)],
    children: [
      Text('How was your ride with ${widget.b.driver.firstName}?', style: T.head),
      Box(
        pad: 8,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [for (var i = 1; i <= 5; i++) IconButton(onPressed: () => setState(() => _stars = i), tooltip: plural(i, 'star'), isSelected: i <= _stars, iconSize: 40, color: C.ink, icon: Icon(i <= _stars ? PhF.star : Ph.star, color: i <= _stars ? C.yellow : const Color(0xFFB0B0B0)))],
        ),
      ),
      Box(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Did the driver ask for extra money?', style: T.strong),
            const SizedBox(height: 10),
            Choice(options: const {false: 'No', true: 'Yes'}, value: _extra, onChanged: (v) => setState(() => _extra = v)),
            if (_extra) const Padding(padding: EdgeInsets.only(top: 10), child: Text('We will report this to the DirektCab team.', style: TextStyle(color: C.bad, fontWeight: FontWeight.w700))),
          ],
        ),
      ),
      Field('Comment (optional)', _text, lines: 3, max: 300, hint: 'What went well?', caps: TextCapitalization.sentences),
    ],
  );
}
