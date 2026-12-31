import 'package:material_ui/material_ui.dart';

import '../ui.dart';
import 'account.dart';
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

typedef _Home = ({List<Trip> deals, List<Booking> active, List<CabRequest> requests, List<_Way> board, List<Json> week, List<({Place from, Place to})> recent});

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
          final r = obj(await context.read.backend.call('home', {'place': ?at?.toJson(), 'to': ?app.to?.toJson()}));
          return (
            deals: listOf(r['deals'], Trip.of),
            active: listOf(r['active'], Booking.of),
            requests: listOf(r['requests'], CabRequest.of),
            board: listOf(r['board'], _Way.of),
            week: listOf(r['week'], (j) => j),
            recent: [
              for (final x in listOf(r['recent'], (j) => j))
                if ((town(x['from'] as String), town(x['to'] as String)) case (final Place a, final Place b)) (from: a, to: b),
            ],
          );
        },
        build: (context, d, again) => Scaffold(
          body: RefreshIndicator(
            onRefresh: again,
            color: C.ink,
            edgeOffset: MediaQuery.paddingOf(context).top,
            child: ListView(
              padding: EdgeInsets.zero,
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                _Sign(at: at, ways: d.board, recent: d.recent),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 36),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final b in d.active) Padding(padding: const EdgeInsets.only(bottom: 14), child: ActiveCard(b)),
                      for (final r in d.requests) Padding(padding: const EdgeInsets.only(bottom: 14), child: RequestCard(r)),
                      if (d.week.any((x) => x['min'] != null)) ...[_Week(from: at!, to: app.to!, week: d.week), const Gap(30)],
                      const _Tiles(),
                      if (d.deals.isNotEmpty) ...[
                        const Gap(30),
                        Heading(at == null ? 'Leaving soon' : 'Next cabs through ${at.short}'),
                        for (final (i, t) in d.deals.take(6).indexed) ...[if (i > 0) const Divider(), TripRow(t, () => context.open<void>(TripPage(id: t.id, pickup: at ?? t.from, drop: t.to, people: 1)), when: t.when, showDay: true)],
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
    );
  }
}

/// The top of the app is a highway sign: the towns ahead, how far they are, and what a cab costs right now.
class _Sign extends StatelessWidget {
  const _Sign({required this.at, required this.ways, required this.recent});
  final Place? at;
  final List<_Way> ways;
  final List<({Place from, Place to})> recent;

  void _go(BuildContext context, _Way w) {
    final app = context.read;
    app.setSearch(to: w.to);
    if (w.min == null) {
      context.open<void>(const PostRequestPage());
    } else {
      context.open<void>(ResultsPage(from: at!, to: w.to, people: app.people, date: dayKey(w.at)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    Future<void> place() async {
      final p = await pickPlace(context, 'Where are you?');
      if (p != null) app.setSearch(from: p);
    }

    return SignHead(
      children: [
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Semantics(
                      button: true,
                      label: at == null ? 'Set your place' : 'You are in ${at!.short}. Change your place',
                      excludeSemantics: true,
                      onTap: place,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: place,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(4, 9, 10, 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [const Padding(padding: EdgeInsets.only(bottom: 3), child: Icon(PhF.pin, size: 24, color: C.yellow)), const Gap(8), Flexible(child: Text(at?.short ?? 'Set your place', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.head.copyWith(color: C.white))), const Gap(6), const Icon(Ph.down, size: 18, color: C.white)],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SignBell(),
              ],
            ),
            const Gap(10),
            Semantics(
              button: true,
              label: 'Where are you going?',
              excludeSemantics: true,
              onTap: () => context.open<void>(const SearchPage()),
              child: Material(
                color: C.white,
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => context.open<void>(const SearchPage()),
                  child: SizedBox(
                    height: 64,
                    child: Row(
                      children: [
                        const Gap(18),
                        const Expanded(child: Padding(padding: EdgeInsets.only(top: 4), child: Text('Where are you going?', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.head))),
                        Container(margin: const EdgeInsets.all(7), width: 50, height: 50, decoration: BoxDecoration(color: C.yellow, borderRadius: BorderRadius.circular(10)), child: const Icon(Ph.search, size: 25)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (recent.isNotEmpty) ...[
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
                          color: const Color(0x26FFFFFF),
                          borderRadius: BorderRadius.circular(10),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () {
                              app.setSearch(from: r.from, to: r.to);
                              context.open<void>(ResultsPage(from: r.from, to: r.to, people: app.people, date: app.date));
                            },
                            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 13), child: Center(child: Row(children: [const Icon(Ph.history, size: 18, color: C.white), const Gap(8), Padding(padding: const EdgeInsets.only(top: 3), child: Text('${r.from.short} to ${r.to.short}', style: const TextStyle(color: C.white, fontSize: 15, height: 1.2, fontWeight: FontWeight.w600)))]))),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            const Gap(16),
            SignFrame([
              if (ways.isEmpty)
                Semantics(
                  button: true,
                  child: InkWell(onTap: place, child: Padding(padding: const EdgeInsets.fromLTRB(18, 22, 18, 20), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Text('Which town are you in?', style: T.head.copyWith(color: C.white)), const Gap(4), const Text('This sign then shows every town that cabs go to from there, with the lowest fare.', style: TextStyle(color: C.white, fontSize: 16, height: 1.4))]))),
                ),
              for (final w in ways) _WayRow(w, () => _go(context, w)),
            ]),
      ],
    );
  }
}

/// The bell on a green sign.
class SignBell extends StatelessWidget {
  const SignBell({super.key});
  @override
  Widget build(BuildContext context) => Badge(isLabelVisible: (context.app.me?.unread ?? 0) > 0, backgroundColor: C.yellow, smallSize: 12, alignment: const Alignment(.7, -.7), child: IconButton(tooltip: 'Notifications', icon: const Icon(Ph.bell, size: 27, color: C.white), onPressed: () => context.open<void>(const NoticesPage())));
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
            Expanded(child: Semantics(header: true, child: Text('${from.short} to ${to.short}', style: T.title))),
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

/// Ways to get a cab. The sizes follow how often people need them.
class _Tiles extends StatelessWidget {
  const _Tiles();
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: 6, child: _Tile('Drivers send you prices', 'Post your trip once', PhF.megaphone, C.yellow, () => context.open<void>(const PostRequestPage()), tall: true)),
            const Gap(10),
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _Tile('Cab now', 'In 45 minutes', PhF.bolt, C.ink, () => context.open<void>(const PostRequestPage(now: true)))),
                  const Gap(10),
                  Expanded(child: _Tile('Is it fair?', 'Check any fare', PhF.scales, C.fill, () => context.open<void>(const FarePage()))),
                ],
              ),
            ),
          ],
        ),
      ),
      const Gap(10),
      Semantics(
        button: true,
        child: Material(
          color: C.fill,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => context.open<void>(const RoundTripPage()),
            child: const Padding(
              padding: EdgeInsets.fromLTRB(18, 16, 18, 14),
              child: Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Go and come back', style: T.title), Text('Two return cabs make one low fare', style: T.small)])), Gap(12), SizedBox(width: 74, height: 40, child: CustomPaint(painter: _BothWays()))]),
            ),
          ),
        ),
      ),
      const Gap(8),
      Lines([
        Line(Ph.steering, 'Drivers near you', () => context.open<void>(NearPage(context.read.from)), text: 'Call them free, inside the app'),
        Line(Ph.group, 'Cars for a wedding or group', () => context.open<void>(const PostRequestPage(group: true)), text: 'Up to 20 cars in one request'),
      ]),
    ],
  );
}

class _Tile extends StatelessWidget {
  const _Tile(this.title, this.sub, this.icon, this.color, this.onTap, {this.tall = false});
  final String title, sub;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  final bool tall;
  @override
  Widget build(BuildContext context) {
    final dark = color == C.ink, ink = dark ? C.white : C.ink;
    return Semantics(
      button: true,
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              // The picture is larger than the tile on purpose, like a sign painted on a car door.
              Positioned(right: tall ? -10 : -12, bottom: tall ? -14 : -16, child: Icon(icon, size: tall ? 122 : 78, color: dark ? C.yellow : color == C.yellow ? const Color(0xFFE09F00) : const Color(0xFFDADADA))),
              Container(
                width: double.infinity,
                constraints: BoxConstraints(minHeight: tall ? 206 : 98),
                padding: const EdgeInsets.fromLTRB(16, 16, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [Text(title, style: tall ? T.head.copyWith(color: ink) : T.title.copyWith(color: ink)), const Gap(2), Text(sub, style: TextStyle(fontSize: 15, height: 1.3, color: dark ? const Color(0xFFD6D6D6) : C.ink))],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Two roads side by side, one each way.
class _BothWays extends CustomPainter {
  const _BothWays();
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, line = Paint()..strokeWidth = 5..strokeCap = StrokeCap.round..style = PaintingStyle.stroke;
    void way(double y, Color c, bool right) {
      line.color = c;
      canvas.drawLine(Offset(4, y), Offset(w - 4, y), line);
      final x = right ? w - 4 : 4.0, d = right ? -10.0 : 10.0;
      canvas.drawPath(Path()..moveTo(x + d, y - 9)..lineTo(x, y)..lineTo(x + d, y + 9), line);
    }

    way(h * .27, C.ink, true);
    way(h * .76, C.yellow, false);
  }

  @override
  bool shouldRepaint(_BothWays old) => false;
}
