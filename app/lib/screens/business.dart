import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

import '../ui.dart';
import 'booking.dart';
import 'customer.dart';
import 'driver.dart';
import 'requests.dart';

const _kinds = {'fuel': ('Fuel', Ph.fuel), 'toll': ('Toll', Ph.coins), 'repair': ('Repair', Ph.wrench), 'food': ('Food', Ph.food), 'other': ('Other', Ph.receipt)};

/// Money in, money out, and what needs attention.
class BusinessPage extends StatefulWidget {
  const BusinessPage({super.key});
  @override
  State<BusinessPage> createState() => _BusinessPageState();
}

class _BusinessPageState extends State<BusinessPage> {
  final _load = GlobalKey<LoadState<Json>>();
  String _month = dayKey().substring(0, 7);

  void _shift(int by) {
    final d = DateTime.parse('$_month-01T00:00:00Z'), n = DateTime.utc(d.year, d.month + by);
    setState(() => _month = '${n.year}-${'${n.month}'.padLeft(2, '0')}');
    _load.currentState?.again();
  }

  void _add() {
    final amount = TextEditingController(), note = TextEditingController();
    var kind = 'fuel';
    sheet<void>(context, 'Add an expense', (ctx) => [
      StatefulBuilder(
        builder: (_, set) => Row(
          children: [
            for (final (i, e) in _kinds.entries.indexed) ...[
              if (i > 0) const Gap(6),
              Expanded(child: Semantics(button: true, selected: kind == e.key, child: Material(color: kind == e.key ? C.ink : C.fill, borderRadius: BorderRadius.circular(12), child: InkWell(borderRadius: BorderRadius.circular(12), onTap: () => set(() => kind = e.key), child: SizedBox(height: 70, child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(e.value.$2, size: 25, color: kind == e.key ? C.yellow : C.ink), const Gap(5), Text(e.value.$1, style: TextStyle(fontSize: 14, height: 1.1, fontWeight: FontWeight.w600, color: kind == e.key ? C.white : C.ink))])))))),
            ],
          ],
        ),
      ),
      Field('Amount', amount, number: true, max: 7, prefix: '₹', autofocus: true, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
      Field('Note (optional)', note, max: 100, caps: TextCapitalization.sentences),
      Btn('Add expense', () async {
        if (await ctx.act('expense.add', {'kind': kind, 'amount': int.tryParse(amount.text), 'note': note.text}, 'Expense added.') && ctx.mounted) ctx.close();
        await _load.currentState?.again();
      }),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final d = context.app.me?.driver;
    return Load<Json>(
      key: _load,
      title: 'Business',
      get: () async => obj(await context.read.backend.call('business', {'month': _month})),
      build: (context, b, again) {
        int n(String k) => (b[k] as num? ?? 0).toInt();
        final days = listOf(b['days'], (j) => j), top = days.fold<num>(1, (a, x) => (x['s'] as num) > a ? x['s'] as num : a), count = DateTime.utc(int.parse(_month.substring(0, 4)), int.parse(_month.substring(5)) + 1, 0).day;
        final expenses = listOf(b['expenses'], (j) => j), unpaid = listOf(b['unpaid'], (j) => j), customers = listOf(b['customers'], (j) => j), expiring = listOf(b['expiring'], (j) => j);
        return Screen(
          title: 'Business',
          onRefresh: again,
          actions: [IconButton(tooltip: 'Demand on routes', icon: const Icon(Ph.fire, size: 26), onPressed: () => context.open<void>(const DemandPage()))],
          children: [
            Row(children: [RoundBtn(Ph.back, 'Month before', () => _shift(-1)), Expanded(child: Text(monthName(DateTime.parse('$_month-15T00:00:00Z')), textAlign: TextAlign.center, style: T.title)), if (_month == dayKey().substring(0, 7)) const SizedBox(width: 48) else RotatedBox(quarterTurns: 2, child: RoundBtn(Ph.back, 'Next month', () => _shift(1)))]),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(rupees(n('profit')), style: const TextStyle(fontSize: 52, height: 1.05, fontWeight: FontWeight.w800, letterSpacing: -2)), Text('profit from ${plural(n('trips'), 'trip')}', style: T.muted)]),
            Row(children: [Expanded(child: Stat(rupees(n('income')), 'income')), Expanded(child: Stat(rupees(n('spent')), 'expenses')), Expanded(child: Stat('${n('enquiries')}', 'enquiries in 30 days'))]),
            Semantics(
              label: 'Income by day. ${days.map((x) => '${x['d']}: ${rupees((x['s'] as num).toInt())}').join(', ')}',
              excludeSemantics: true,
              child: Column(
                children: [
                  SizedBox(
                    height: 110,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (var i = 1; i <= count; i++)
                          Expanded(child: Builder(builder: (_) {
                            final s = days.where((x) => x['d'] == i).firstOrNull?['s'] as num? ?? 0;
                            return Container(margin: const EdgeInsets.symmetric(horizontal: 1), height: s == 0 ? 2 : 6 + 104 * s / top, decoration: BoxDecoration(color: s == 0 ? C.press : C.ink, borderRadius: const BorderRadius.vertical(top: Radius.circular(3))));
                          })),
                      ],
                    ),
                  ),
                  const Gap(6),
                  Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [for (final t in ['1', '8', '15', '22', '$count']) Text(t, style: T.muted.copyWith(fontSize: 13))]),
                ],
              ),
            ),
            for (final e in expiring) Box(color: C.warm, onTap: () => context.open<void>(const RegisterPage()), child: Row(children: [const Icon(Ph.warning, size: 28), const Gap(14), Expanded(child: Text('${e['name']} ends on ${longDay(e['date'] as String)}. Renew it and update the date.', style: const TextStyle(fontWeight: FontWeight.w600)))])),
            Heading('Expenses', action: 'Add', onTap: _add),
            if (expenses.isEmpty) const Text('Add fuel, toll and repairs to see your real profit.', style: T.muted),
            Lines([
              for (final x in expenses)
                Line(_kinds[x['kind']]?.$2 ?? Ph.receipt, _kinds[x['kind']]?.$1 ?? 'Other', null, text: '${dayName(x['date'] as String)}${(x['note'] as String).isEmpty ? '' : ', ${x['note']}'}', end: Row(mainAxisSize: MainAxisSize.min, children: [Text(rupees((x['amount'] as num).toInt()), style: T.strong), IconButton(tooltip: 'Delete expense', icon: const Icon(Ph.trash, size: 21, color: C.muted), onPressed: () async {
                  await context.act('expense.delete', {'id': x['id']}, 'Expense deleted.');
                  await again();
                })])),
            ]),
            if (unpaid.isNotEmpty) const Heading('Payment not marked'),
            if (unpaid.isNotEmpty) Lines([for (final x in unpaid) Line(Ph.wallet, '${(x['from'] as String).split(',').first} to ${(x['to'] as String).split(',').first}', () => context.open<void>(BookingPage(x['id'] as String)), text: dayName(dayKey(DateTime.fromMillisecondsSinceEpoch((x['at'] as num).toInt()))), end: Text(rupees((x['fare'] as num).toInt()), style: T.strong))]),
            const Heading('Your customers'),
            if (customers.isEmpty) const Text('People you have driven show here.', style: T.muted),
            Lines([for (final x in customers) Line(Ph.account, x['name'] as String, null, text: '${plural((x['trips'] as num).toInt(), 'trip')}, last: ${dayName(dayKey(DateTime.fromMillisecondsSinceEpoch((x['last'] as num).toInt())))}', end: Text(rupees((x['total'] as num).toInt()), style: T.strong))]),
            if (d?.card.slug != null) Box(color: C.yellow, onTap: () => context.open<void>(const MyPage()), child: const Row(children: [Icon(Ph.qr, size: 34), Gap(14), Expanded(child: Text('Share your page with old customers, so they book you again', style: T.strong)), Icon(Ph.next, size: 20)])),
          ],
        );
      },
    );
  }
}

class DemandPage extends StatelessWidget {
  const DemandPage({super.key});
  @override
  Widget build(BuildContext context) => Load<List<Json>>(
    title: 'Demand on routes',
    get: () async => listOf(await context.read.backend.call('demand'), (j) => j),
    build: (context, l, again) {
      final top = l.fold<num>(1, (a, x) => (x['people'] as num) > a ? x['people'] as num : a);
      return Screen(
        title: 'Demand on routes',
        onRefresh: again,
        children: [
          const Text('How many customers looked for a cab in the last 7 days.', style: T.muted),
          if (l.isEmpty) const Empty('Not enough searches yet', 'Routes show here when several customers look for them.', icon: Ph.fire),
          for (final x in l)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [Expanded(child: Text('${x['from']} to ${x['to']}', style: const TextStyle(fontWeight: FontWeight.w600))), Text('${x['people']}', style: T.price.copyWith(fontSize: 20))]),
                const Gap(5),
                Align(alignment: Alignment.centerLeft, child: FractionallySizedBox(widthFactor: ((x['people'] as num) / top).clamp(.03, 1).toDouble(), child: Container(height: 9, decoration: const BoxDecoration(color: C.yellow, borderRadius: BorderRadius.horizontal(right: Radius.circular(4)))))),
              ],
            ),
        ],
      );
    },
  );
}

class CalendarPage extends StatelessWidget {
  const CalendarPage({super.key});

  void _set(BuildContext context, DayStatus d, Future<void> Function() again) {
    if (d.status == 'booked' || d.status == 'returning') return context.read.say('This day comes from your trips and bookings.');
    Future<void> save(BuildContext ctx, String s, [int? after]) async {
      if (await ctx.act('driver.day', {'date': d.date, 'status': s, 'after': after}) && ctx.mounted) ctx.close();
      await again();
    }

    sheet<void>(context, dayName(d.date), (ctx) => [
      Btn('Free all day', () => save(ctx, 'available'), look: d.status == 'available' ? Look.main : Look.line),
      Btn('Free after a time', () async {
        final t = await showTimePicker(context: ctx, initialTime: TimeOfDay(hour: d.after ?? 15, minute: 0));
        if (t != null && ctx.mounted) await save(ctx, 'after', t.hour);
      }, look: d.status == 'after' ? Look.main : Look.line),
      Btn('Busy', () => save(ctx, 'busy'), look: d.status == 'busy' ? Look.main : Look.line),
    ]);
  }

  @override
  Widget build(BuildContext context) => Load<List<DayStatus>>(
    title: 'My calendar',
    get: () async => listOf(await context.read.backend.call('driver.calendar'), DayStatus.of),
    build: (context, l, again) => Screen(title: 'My calendar', onRefresh: again, children: [const Text('Customers see these days on your page. Tap a day to change it. Trips and bookings fill in by themselves.', style: T.muted), CalendarGrid(l, onTap: (d) => _set(context, d, again))]),
  );
}

/// The driver's visiting card.
class MyPage extends StatelessWidget {
  const MyPage({super.key});
  @override
  Widget build(BuildContext context) {
    final d = context.app.me!.driver!.card, link = driverLink(context, d.slug!);
    return Screen(
      title: 'My page',
      footer: [Btn('Send on WhatsApp', () => openWhatsApp(context, 'Book my cab directly: ${d.name}, ${d.color} ${d.car}. $link'), icon: Ph.whatsapp), Btn('Copy or share the link', () => shareText(context, link), look: Look.line, icon: Ph.link)],
      children: [
        Container(
          decoration: BoxDecoration(color: C.yellow, borderRadius: BorderRadius.circular(18)),
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(d.name, style: T.hero),
              Text('${d.color} ${d.car}${d.home == null ? '' : ', ${d.home!.split(',').first}'}', style: const TextStyle(fontSize: 18)),
              const Gap(20),
              Center(child: Container(color: C.white, padding: const EdgeInsets.all(16), child: Semantics(label: 'QR code that opens your page', child: SizedBox.square(dimension: 208, child: CustomPaint(painter: _Qr(link)))))),
              const Gap(20),
              Center(child: Plate(d.plate, big: true)),
              const Gap(14),
              Center(child: Image.asset('assets/images/logo_yellow.png', width: 120, semanticLabel: 'DirektCab')),
            ],
          ),
        ),
        const Text('Print it for hotels, shops and hospitals, or put it in your car. Your page shows your photos, reviews, free days and return trips.', style: T.muted),
      ],
    );
  }
}

class _Qr extends CustomPainter {
  _Qr(this.text);
  final String text;
  late final _image = QrImage(QrCode(payload: QrPayload.fromString(text)));
  @override
  void paint(Canvas canvas, Size size) {
    final n = _image.moduleCount, u = size.width / n, p = Paint()..color = C.ink..isAntiAlias = false;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (_image.isDark(y, x)) canvas.drawRect(Rect.fromLTRB(x * u, y * u, (x + 1) * u + .4, (y + 1) * u + .4), p);
      }
    }
  }

  @override
  bool shouldRepaint(_Qr old) => old.text != text;
}

/* ---------- open requests ---------- */
class OpenRequestRow extends StatelessWidget {
  const OpenRequestRow(this.r, {super.key});
  final CabRequest r;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: () => context.open<void>(RequestPage(r.id)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${r.from.short} to ${r.to.short}', style: T.strong),
                  Text('${dayTime(r.leave)}, ${r.people} people${r.cars > 1 ? ', ${r.cars} cars' : ''}${r.budget == null ? '' : ', budget ${rupees(r.budget!)}'}', style: T.muted),
                  const Gap(6),
                  Wrap(spacing: 6, runSpacing: 6, children: [if (r.myPrice != null) Tag.good('You offered ${rupees(r.myPrice!)}'), if (r.onWay) const Tag.warm('On your way'), if (r.away != null) Tag(r.away == 0 ? 'In your town' : '${r.away} km from you'), Tag(r.offerCount == 0 ? 'No offers yet' : plural(r.offerCount, 'offer'))]),
                ],
              ),
            ),
            const Icon(Ph.next, size: 20),
          ],
        ),
      ),
    ),
  );
}

class OpenRequestsPage extends StatefulWidget {
  const OpenRequestsPage({super.key});
  @override
  State<OpenRequestsPage> createState() => _OpenRequestsPageState();
}

class _OpenRequestsPageState extends State<OpenRequestsPage> {
  bool _all = false;
  @override
  Widget build(BuildContext context) => Load<List<CabRequest>>(
    key: ValueKey(_all),
    title: 'Customer requests',
    get: () async => listOf(await context.read.backend.call('request.open', {'all': _all}), CabRequest.of),
    build: (context, l, again) => Screen(
      title: 'Customer requests',
      onRefresh: again,
      children: [
        Choice(options: const {false: 'Near me', true: 'Everywhere'}, value: _all, onChanged: (v) => setState(() => _all = v)),
        if (l.isEmpty) const Empty('No open requests', 'We send you a message when a customer near you needs a cab.', icon: Ph.megaphone),
        for (final (i, r) in l.indexed) ...[if (i > 0) const Divider(), OpenRequestRow(r)],
      ],
    ),
  );
}
