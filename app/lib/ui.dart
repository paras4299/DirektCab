import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_state.dart';
import 'backend.dart';
import 'format.dart';
import 'icons.dart';
import 'models.dart';
import 'theme.dart';

export 'app_state.dart';
export 'backend.dart' show ApiError;
export 'format.dart';
export 'icons.dart';
export 'models.dart';
export 'theme.dart';

/// Gives every screen the shared app state and rebuilds it when that changes.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState app, required super.child}) : super(notifier: app);
  static AppState of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
  static AppState read(BuildContext c) => c.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

extension AppContext on BuildContext {
  AppState get app => AppScope.of(this);
  AppState get read => AppScope.read(this);
  Future<T?> open<T>(Widget page) => Navigator.of(this).push<T>(MaterialPageRoute(builder: (_) => page));
  void close<T>([T? value]) => Navigator.of(this).pop(value);

  /// Runs an action and shows its error, if any. Returns whether it worked.
  Future<bool> attempt(Future<void> Function() f) async {
    final app = read;
    try {
      await f();
      return true;
    } on ApiError catch (e) {
      if (e.loggedOut && app.stage == Stage.home) await app.leave(tellServer: false);
      app.say(e.message, error: true);
      return false;
    }
  }

  Future<bool> act(String name, [Json body = const {}, String? done]) => attempt(() async {
    final app = read;
    await app.backend.call(name, body);
    app.touch();
    if (done != null) app.say(done);
  });
}

/* ---------- opening other apps ---------- */
Future<void> openUri(BuildContext c, Uri uri, String problem) async {
  final app = c.read;
  if (app.backend.preview && uri.scheme != 'https') return app.say('In the installed app this opens ${uri.scheme == 'tel' ? 'a call to ${uri.path}' : uri.scheme == 'upi' ? 'your UPI app' : 'your messages'}.');
  try {
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
  } catch (_) {
    // Shown below.
  }
  app.say(problem, error: true);
}

Future<void> callPhone(BuildContext c, String phone) => openUri(c, Uri(scheme: 'tel', path: phone.length == 10 ? '+91$phone' : phone), 'Calling is not possible on this device. The number is $phone.');
Future<void> payUpi(BuildContext c, {required String id, required String name, required int amount, required String note}) =>
    openUri(c, Uri.parse('upi://pay?pa=${Uri.encodeComponent(id)}&pn=${Uri.encodeComponent(name)}&am=$amount&cu=INR&tn=${Uri.encodeComponent(note)}'), 'No UPI app was found. Pay to $id in your UPI app.');

/// A free call inside the app. The number stays private.
void callDriver(BuildContext c, Driver d) => !(c.read.me?.settings.calls ?? true) ? (d.phone != null ? unawaited(callPhone(c, d.phone!)) : c.read.say('Calls are off right now. Send a chat message.')) : unawaited(c.read.calls.start({'driverId': d.id}, name: d.name, photo: d.photo));
Future<void> openWhatsApp(BuildContext c, String text, {String? phone}) => openUri(c, Uri.parse('https://wa.me/${phone == null ? '' : phone.length == 10 ? '91$phone' : phone.replaceAll(RegExp(r'\D'), '')}?text=${Uri.encodeComponent(text)}'), 'WhatsApp could not open on this device.');
Future<void> shareText(BuildContext c, String text) async {
  final app = c.read, box = c.findRenderObject() as RenderBox?;
  try {
    if (app.backend.preview) throw UnsupportedError('preview');
    await SharePlus.instance.share(ShareParams(text: text, sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size));
  } catch (_) {
    await Clipboard.setData(ClipboardData(text: text));
    app.say('Copied. Paste it where you want to share it.');
  }
}

Uri mapsPoint(double lat, double lng) => Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng');

/// Google Maps with the way to a place, or the whole route when [from] is given.
/// A town goes by its name, because Google names a bare point after the nearest shop. A street or a pin goes by its exact point.
Uri mapsRoute(AppState app, Place to, {Place? from}) => Uri.https('www.google.com', '/maps/dir/', {'api': '1', if (from != null) 'origin': app.mapsName(from), 'destination': app.mapsName(to), 'travelmode': 'driving', if (from == null) 'dir_action': 'navigate'});
Future<void> openMaps(BuildContext c, Uri uri) => openUri(c, uri, 'Google Maps could not open on this device.');

/* ---------- buttons ---------- */
enum Look { main, line, dark, danger, plain, go, white }

class Btn extends StatefulWidget {
  const Btn(this.label, this.onTap, {super.key, this.look = Look.main, this.icon, this.small = false});
  final String label;
  final FutureOr<void> Function()? onTap;
  final Look look;
  final IconData? icon;
  final bool small;
  @override
  State<Btn> createState() => _BtnState();
}

class _BtnState extends State<Btn> {
  bool _busy = false;
  Future<void> _tap() async {
    if (_busy) return;
    final r = widget.onTap!();
    if (r is Future) {
      setState(() => _busy = true);
      try {
        await r;
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (widget.look) {
      Look.main || Look.dark => (C.ink, C.white),
      Look.go => (C.yellow, C.ink),
      Look.line => (C.fill, C.ink),
      Look.danger => (C.bad, C.white),
      Look.plain => (Colors.transparent, C.ink),
      Look.white => (C.white, C.ink),
    };
    final text = Text(widget.label, textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700, height: 1.2, decoration: widget.look == Look.plain ? TextDecoration.underline : null));
    return Press(on: widget.onTap != null, child: FilledButton(
      onPressed: widget.onTap == null ? null : _tap,
      style: FilledButton.styleFrom(
        backgroundColor: bg,
        foregroundColor: fg,
        disabledBackgroundColor: C.fill,
        disabledForegroundColor: const Color(0xFF8A8A8A),
        minimumSize: Size(widget.small ? 0 : double.infinity, widget.small ? 44 : 56),
        padding: EdgeInsets.fromLTRB(widget.small ? 16 : 18, 8, widget.small ? 16 : 18, 6),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(widget.small ? 10 : 12))),
        textStyle: TextStyle(fontFamily: 'Overpass', fontSize: widget.small ? 16 : 18, letterSpacing: 0, fontWeight: FontWeight.w700),
      ),
      child: _busy
          ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: fg, semanticsLabel: 'Working'))
          : widget.icon == null
          ? text
          : Row(mainAxisSize: MainAxisSize.min, children: [Padding(padding: const EdgeInsets.only(bottom: 2), child: Icon(widget.icon, size: widget.small ? 20 : 22)), if (widget.label.isNotEmpty) const SizedBox(width: 8), if (widget.label.isNotEmpty) Flexible(child: text)]),
    ));
  }
}

class RoundBtn extends StatelessWidget {
  const RoundBtn(this.icon, this.label, this.onTap, {super.key, this.color = C.fill, this.ink = C.ink});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color, ink;
  @override
  Widget build(BuildContext context) => IconButton(onPressed: onTap, tooltip: label, icon: Icon(icon, size: 23), style: IconButton.styleFrom(backgroundColor: color, foregroundColor: ink, minimumSize: const Size(48, 48)));
}

/// Gives a little under the finger, so every tap feels answered at once.
class Press extends StatefulWidget {
  const Press({super.key, required this.child, this.on = true});
  final Widget child;
  final bool on;
  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool _down = false;
  void _set(bool v) {
    if (widget.on && v != _down) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => _set(true),
    onPointerUp: (_) => _set(false),
    onPointerCancel: (_) => _set(false),
    child: AnimatedScale(scale: _down && !MediaQuery.disableAnimationsOf(context) ? .975 : 1, duration: const Duration(milliseconds: 110), curve: Curves.easeOut, child: widget.child),
  );
}

/// Lets the parts of a page settle in one after the other, once, when the page first has its data.
class Settle extends StatefulWidget {
  const Settle({super.key, required this.child, this.step = 0});
  final Widget child;
  final int step;
  @override
  State<Settle> createState() => _SettleState();
}

class _SettleState extends State<Settle> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 340));
  late final Animation<double> _a = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
  Timer? _wait;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.isAnimating || _c.isCompleted || _wait != null) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else {
      _wait = Timer(Duration(milliseconds: 45 * widget.step.clamp(0, 7)), () => mounted ? _c.forward() : null);
    }
  }

  @override
  void dispose() {
    _wait?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: _a, child: SlideTransition(position: Tween(begin: const Offset(0, .06), end: Offset.zero).animate(_a), child: widget.child));
}

/// Grey shapes in the place of what is coming, instead of a spinner on an empty page.
class Skeleton extends StatefulWidget {
  const Skeleton({super.key});
  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 850), lowerBound: .45)..repeat(reverse: true);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget bar(double w, double h, [double r = 8]) => Container(width: w, height: h, decoration: BoxDecoration(color: C.press, borderRadius: BorderRadius.circular(r)));
    return Semantics(
      label: 'Loading',
      child: FadeTransition(
        opacity: _c,
        child: ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          children: [
            bar(double.infinity, 128, 16),
            for (var i = 0; i < 5; i++) Padding(padding: const EdgeInsets.only(top: 26), child: Row(children: [bar(52, 52, 26), const SizedBox(width: 14), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [bar(170, 16), const SizedBox(height: 9), bar(110, 13)])), bar(58, 20)])),
          ],
        ),
      ),
    );
  }
}

/// Asks before the app closes. Nobody leaves by a tap on Back that was meant for a page.
Future<void> askToClose(BuildContext c) async {
  final yes = await showDialog<bool>(
    context: c,
    builder: (ctx) => Dialog(
      backgroundColor: C.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 26, 22, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Do you want to close DirektCab?', style: T.head),
            const SizedBox(height: 6),
            const Text('Your bookings stay, and we still send you messages about them.', style: T.muted),
            const SizedBox(height: 20),
            Row(children: [Expanded(child: Btn('Yes, close', () => ctx.close(true), look: Look.line)), const SizedBox(width: 10), Expanded(child: Btn('No, stay', () => ctx.close(false)))]),
          ],
        ),
      ),
    ),
  );
  if (yes == true) await SystemNavigator.pop();
}

/// The first page: Back asks, or does [onBack] when there is one.
class AskClose extends StatelessWidget {
  const AskClose({super.key, required this.child, this.onBack});
  final Widget child;
  final VoidCallback? onBack;
  @override
  Widget build(BuildContext context) => PopScope(canPop: false, onPopInvokedWithResult: (did, _) => did ? null : onBack != null ? onBack!() : unawaited(askToClose(context)), child: BackHome(onBack: onBack, child: child));
}

/// Tells the title bar of a first page where its back arrow leads. Without it there is no arrow.
class BackHome extends InheritedWidget {
  const BackHome({super.key, required this.onBack, required super.child});
  final VoidCallback? onBack;
  @override
  bool updateShouldNotify(BackHome old) => (old.onBack == null) != (onBack == null);
}

/* ---------- boxes and text ---------- */
class Box extends StatelessWidget {
  const Box({super.key, required this.child, this.onTap, this.color = C.fill, this.border, this.pad = 18, this.width = 2});
  final Widget child;
  final VoidCallback? onTap;
  final Color color;
  final Color? border;
  final double pad, width;
  @override
  Widget build(BuildContext context) {
    final dark = color == C.ink || color == C.bad;
    final box = Material(
      color: color,
      shape: RoundedRectangleBorder(borderRadius: const BorderRadius.all(Radius.circular(14)), side: border == null ? BorderSide.none : BorderSide(color: border!, width: width)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.all(pad),
          child: dark ? DefaultTextStyle.merge(style: const TextStyle(color: Colors.white), child: IconTheme.merge(data: const IconThemeData(color: Colors.white), child: child)) : child,
        ),
      ),
    );
    return onTap == null ? box : Semantics(button: true, container: true, child: Press(child: box));
  }
}

class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.color = C.press, this.ink = C.ink});
  const Tag.good(this.text, {super.key}) : color = C.goodSoft, ink = C.good;
  const Tag.bad(this.text, {super.key}) : color = C.badSoft, ink = C.bad;
  const Tag.warm(this.text, {super.key}) : color = C.warm, ink = C.ink;
  Tag.status(String s, {super.key})
    : text = statusText[s] ?? s,
      ink = switch (s) { 'confirmed' || 'arrived' || 'live' => C.good, 'cancelled' || 'declined' => C.bad, _ => C.ink },
      color = switch (s) {
        'requested' || 'countered' => C.warm,
        'confirmed' || 'arrived' || 'live' => C.goodSoft,
        'cancelled' || 'declined' => C.badSoft,
        _ => C.press,
      };
  final String text;
  final Color color, ink;
  static const statusText = {
    'requested': 'Waiting for driver',
    'countered': 'New price offered',
    'confirmed': 'Booked',
    'arrived': 'Driver at pickup',
    'live': 'On the way',
    'done': 'Completed',
    'cancelled': 'Cancelled',
    'declined': 'Not accepted',
  };
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(8, 5, 8, 2),
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)),
    child: Text(text, style: TextStyle(fontSize: 14, height: 1.25, fontWeight: FontWeight.w700, color: ink)),
  );
}

/// The number plate of a commercial car in India is yellow with black letters. Customers look for exactly this at pickup.
class Plate extends StatelessWidget {
  const Plate(this.text, {super.key, this.big = false});
  final String text;
  final bool big;
  /// GJ03BT4821 is easier to compare with the car as GJ 03 BT 4821.
  static String spaced(String s) => s.replaceFirstMapped(RegExp(r'^([A-Z]{2})(\d{1,2})([A-Z]{0,3})(\d{4})$'), (m) => '${m[1]} ${m[2]} ${m[3]}${m[3]!.isEmpty ? '' : ' '}${m[4]}');
  @override
  Widget build(BuildContext context) => Container(
    padding: big ? const EdgeInsets.fromLTRB(12, 8, 12, 4) : const EdgeInsets.fromLTRB(7, 4, 7, 1),
    decoration: BoxDecoration(color: C.yellow, border: Border.all(color: C.ink, width: big ? 2.5 : 1.5), borderRadius: BorderRadius.circular(big ? 7 : 5)),
    child: Text(spaced(text), semanticsLabel: 'Car number $text', style: TextStyle(fontSize: big ? 24 : 14, height: 1.2, letterSpacing: big ? 1.2 : .6, fontWeight: FontWeight.w800, color: C.ink)),
  );
}

/// Two texts with the second one at the right edge.
class Pair extends StatelessWidget {
  const Pair(this.left, this.right, {super.key, this.bold = false, this.big = false});
  final String left, right;
  final bool bold, big;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(flex: 2, child: Text(left, style: bold ? T.strong : null)),
      const SizedBox(width: 12),
      Expanded(flex: 3, child: Text(right, textAlign: TextAlign.right, style: big ? T.price : T.strong)),
    ],
  );
}

class Good extends StatelessWidget {
  const Good(this.text, {super.key, this.icon = Ph.shield});
  final String text;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, color: C.good, size: 21),
      const SizedBox(width: 10),
      Expanded(child: Text(text, style: const TextStyle(fontSize: 14.5, height: 1.35, color: C.good, fontWeight: FontWeight.w700))),
    ],
  );
}

class Face extends StatelessWidget {
  const Face({super.key, required this.name, this.photo, this.size = 48});
  final String name;
  final String? photo;
  final double size;
  @override
  Widget build(BuildContext context) {
    final letters = Container(width: size, height: size, alignment: Alignment.center, color: C.press, padding: const EdgeInsets.only(top: 3), child: Text(initials(name), style: TextStyle(fontWeight: FontWeight.w700, fontSize: size * .32)));
    return ClipOval(child: photo == null ? ExcludeSemantics(child: letters) : ServerImage(photo!, label: 'Photo of $name', width: size, height: size, fallback: letters));
  }
}

class ServerImage extends StatelessWidget {
  const ServerImage(this.id, {super.key, required this.label, this.width, this.height, this.fit = BoxFit.cover, this.fallback});
  final String id, label;
  final double? width, height;
  final BoxFit fit;
  final Widget? fallback;
  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: context.read.backend.file(id),
    builder: (c, s) {
      final none = fallback ?? SizedBox(width: width, height: height ?? 200, child: Center(child: s.hasError ? const Text('This file could not be opened.') : const CircularProgressIndicator()));
      if (!s.hasData) return none;
      return Image.memory(s.data!, width: width, height: height, fit: fit, gaplessPlayback: true, semanticLabel: label, cacheWidth: width == null || !width!.isFinite ? null : (width! * MediaQuery.devicePixelRatioOf(c)).round(), errorBuilder: (_, _, _) => fallback ?? const Padding(padding: EdgeInsets.all(24), child: Text('This is a PDF or a file that cannot be shown here.')));
    },
  );
}

class Stat extends StatelessWidget {
  const Stat(this.value, this.label, {super.key});
  final String value, label;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [Text(value, style: T.head), Text(label, style: T.muted.copyWith(fontSize: 14, height: 1.3))],
  );
}

class Empty extends StatelessWidget {
  const Empty(this.title, this.text, {super.key, this.icon, this.button, this.onTap});
  final String title, text;
  final IconData? icon;
  final String? button;
  final FutureOr<void> Function()? onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 12),
    child: Column(mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) Icon(icon, size: 44, color: C.ink),
        if (icon != null) const SizedBox(height: 12),
        Text(title, style: T.title, textAlign: TextAlign.center),
        const SizedBox(height: 6),
        Text(text, style: T.muted, textAlign: TextAlign.center),
        if (button != null) const SizedBox(height: 16),
        if (button != null) Btn(button!, onTap, small: true),
      ],
    ),
  );
}

class Line extends StatelessWidget {
  const Line(this.icon, this.title, this.onTap, {super.key, this.text, this.end});
  final IconData icon;
  final String title;
  final String? text;
  final Widget? end;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    container: true,
    child: _row(),
  );

  Widget _row() => InkWell(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 62),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            Icon(icon, size: 25),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [Text(title, style: const TextStyle(fontWeight: FontWeight.w600)), if (text != null && text!.isNotEmpty) Text(text!, style: T.muted)]),
            ),
            const SizedBox(width: 8),
            end ?? (onTap == null ? const SizedBox() : const Icon(Ph.next, size: 18, color: C.muted)),
          ],
        ),
      ),
    ),
  );
}

class Lines extends StatelessWidget {
  const Lines(this.children, {super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Material(color: Colors.transparent, child: Column(children: [for (final (i, w) in children.indexed) ...[if (i > 0) const Divider(), w]]));
}

class Stepper2 extends StatelessWidget {
  const Stepper2({super.key, required this.label, required this.value, required this.min, required this.max, required this.onChanged});
  final String label;
  final int value, min, max;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) {
    Widget b(IconData i, String t, int v, bool on) => IconButton(onPressed: on ? () => onChanged(v) : null, tooltip: t, icon: Icon(i, size: 20), style: IconButton.styleFrom(backgroundColor: C.fill, disabledBackgroundColor: C.fill, minimumSize: const Size(46, 46)));
    return SizedBox(
      height: 58,
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600))),
          b(Ph.minus, 'Less', value - 1, value > min),
          SizedBox(width: 44, child: Text('$value', textAlign: TextAlign.center, style: T.title)),
          b(Ph.plus, 'More', value + 1, value < max),
        ],
      ),
    );
  }
}

/// A row of choices where one is on.
class Choice<V> extends StatelessWidget {
  const Choice({super.key, required this.options, required this.value, required this.onChanged});
  final Map<V, String> options;
  final V? value;
  final ValueChanged<V> onChanged;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(color: C.fill, borderRadius: BorderRadius.circular(12)),
    padding: const EdgeInsets.all(4),
    child: Row(
      children: [
        for (final e in options.entries)
          Expanded(
            child: Semantics(
              button: true,
              selected: e.key == value,
              child: Material(
                color: e.key == value ? C.white : Colors.transparent,
                elevation: e.key == value ? 1.5 : 0,
                shadowColor: const Color(0x66000000),
                borderRadius: BorderRadius.circular(9),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onChanged(e.key),
                  child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 44), child: Center(child: Padding(padding: const EdgeInsets.fromLTRB(4, 9, 4, 6), child: Text(e.value, textAlign: TextAlign.center, style: TextStyle(fontSize: 16, height: 1.15, fontWeight: e.key == value ? FontWeight.w700 : FontWeight.w600))))),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class Field extends StatelessWidget {
  const Field(this.label, this.controller, {super.key, this.hint, this.number = false, this.decimal = false, this.phone = false, this.max, this.lines = 1, this.caps = TextCapitalization.none, this.check, this.style, this.autofocus = false, this.onDone, this.autofill, this.prefix, this.secret = false, this.email = false, this.end});
  final String label;
  final TextEditingController controller;
  final String? hint, prefix;
  final Widget? end;
  final bool number, decimal, phone, autofocus, secret, email;
  final int? max;
  final int lines;
  final TextCapitalization caps;
  final String? Function(String)? check;
  final TextStyle? style;
  final VoidCallback? onDone;
  final Iterable<String>? autofill;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ExcludeSemantics(child: Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
      const SizedBox(height: 6),
      Semantics(
        label: label,
        child: TextFormField(
          controller: controller,
          autofocus: autofocus,
          autofillHints: autofill,
          maxLines: lines,
          maxLength: max,
          obscureText: secret,
          keyboardType: email ? TextInputType.emailAddress : phone ? TextInputType.phone : decimal ? const TextInputType.numberWithOptions(decimal: true) : number ? TextInputType.number : lines > 1 ? TextInputType.multiline : TextInputType.text,
          textInputAction: lines > 1 ? null : TextInputAction.done,
          inputFormatters: [if (number) FilteringTextInputFormatter.digitsOnly, if (decimal) FilteringTextInputFormatter.allow(RegExp(r'[\d.]')), if (phone) FilteringTextInputFormatter.allow(RegExp(r'[\d+ ]'))],
          textCapitalization: caps,
          autocorrect: false,
          style: style ?? const TextStyle(fontSize: 18),
          decoration: InputDecoration(hintText: hint, counterText: '', prefixText: prefix, prefixStyle: (style ?? const TextStyle(fontSize: 18)).copyWith(color: C.ink), suffixIcon: end),
          validator: check == null ? null : (v) => check!((v ?? '').trim()),
          onFieldSubmitted: onDone == null ? null : (_) => onDone!(),
        ),
      ),
    ],
  );
}

/* ---------- page layout ---------- */
class Screen extends StatelessWidget {
  const Screen({super.key, this.head, this.title, this.sub, this.actions, required this.children, this.footer, this.onRefresh, this.pad = const EdgeInsets.fromLTRB(20, 12, 20, 32), this.gap = 16});
  /// A coloured top that scrolls with the page, instead of a title.
  final Widget? head;
  final String? title, sub;
  final List<Widget>? actions, footer;
  final List<Widget> children;
  final Future<void> Function()? onRefresh;
  final EdgeInsets pad;
  final double gap;
  @override
  Widget build(BuildContext context) {
    final items = [for (final (i, w) in children.indexed) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : gap), child: w)];
    final list = ListView(
      padding: head == null ? pad : EdgeInsets.zero,
      physics: const AlwaysScrollableScrollPhysics(),
      children: head == null ? items : [head!, Padding(padding: pad.copyWith(top: 22), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: items))],
    );
    return Scaffold(
      appBar: title == null ? null : bar(title!, sub: sub, actions: actions),
      body: SafeArea(top: title == null && head == null, bottom: footer == null, child: onRefresh == null ? list : RefreshIndicator(onRefresh: onRefresh!, color: C.ink, child: list)),
      bottomNavigationBar: footer == null || footer!.isEmpty ? null : Footer(footer!),
    );
  }
}

PreferredSizeWidget bar(String title, {String? sub, List<Widget>? actions}) => _Bar(title, sub, actions);

/// Every page has the same way back at the same place.
class _Bar extends StatelessWidget implements PreferredSizeWidget {
  const _Bar(this.title, this.sub, this.actions);
  final String title;
  final String? sub;
  final List<Widget>? actions;
  @override
  Size get preferredSize => const Size.fromHeight(62);
  @override
  Widget build(BuildContext context) {
    final back = Navigator.canPop(context) ? () => unawaited(Navigator.maybePop(context)) : context.dependOnInheritedWidgetOfExactType<BackHome>()?.onBack;
    return AppBar(
      toolbarHeight: 62,
      automaticallyImplyLeading: false,
      leadingWidth: 64,
      leading: back == null ? null : Padding(padding: const EdgeInsets.only(left: 10), child: Center(child: IconButton(tooltip: 'Back', onPressed: back, icon: const Icon(Ph.back, size: 25), style: IconButton.styleFrom(minimumSize: const Size(48, 48))))),
      titleSpacing: back == null ? 20 : 4,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Text(title, maxLines: 1, overflow: TextOverflow.ellipsis), if (sub != null) Text(sub!, style: T.muted, maxLines: 1, overflow: TextOverflow.ellipsis)],
      ),
      actions: actions == null ? null : [...actions!, const SizedBox(width: 8)],
    );
  }
}

class Footer extends StatelessWidget {
  const Footer(this.children, {super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(color: C.white, border: Border(top: BorderSide(color: C.line))),
    padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + MediaQuery.viewInsetsOf(context).bottom),
    child: SafeArea(top: false, child: Column(mainAxisSize: MainAxisSize.min, children: [for (final (i, w) in children.indexed) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 10), child: w)])),
  );
}

/// Fetches data, shows waiting and error states, and fetches again when something changes on the server.
class Load<V> extends StatefulWidget {
  const Load({super.key, required this.title, required this.get, required this.build, this.live = true, this.onData});
  final String title;
  final Future<V> Function() get;
  final Widget Function(BuildContext context, V data, Future<void> Function() again) build;
  final bool live;
  final void Function(V data)? onData;
  @override
  State<Load<V>> createState() => LoadState<V>();
}

class LoadState<V> extends State<Load<V>> {
  V? _data;
  String? _error;
  int _turn = 0;
  ValueNotifier<int>? _changes;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_changes != null) return;
    _changes = context.read.changes;
    if (widget.live) _changes!.addListener(again);
    again();
  }

  @override
  void dispose() {
    _changes?.removeListener(again);
    super.dispose();
  }

  Future<void> again() async {
    final turn = ++_turn, app = context.read;
    try {
      final d = await widget.get();
      if (!mounted || turn != _turn) return;
      setState(() {
        _data = d;
        _error = null;
      });
      widget.onData?.call(d);
    } on ApiError catch (e) {
      if (!mounted || turn != _turn) return;
      if (e.loggedOut) return unawaited(app.leave(tellServer: false));
      if (_data == null) {
        setState(() => _error = e.message);
      } else if (!e.offline) {
        app.say(e.message, error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_data != null) return widget.build(context, _data as V, again);
    return Scaffold(
      appBar: bar(widget.title),
      body: _error == null
          ? const Skeleton()
          : Center(
              child: Empty(_error!, 'Try again in a moment.', icon: Ph.offline, button: 'Try again', onTap: () async {
                setState(() => _error = null);
                await again();
              }),
            ),
    );
  }
}

/* ---------- sheets ---------- */
Future<R?> sheet<R>(BuildContext c, String title, List<Widget> Function(BuildContext context) build, {Color color = C.ink}) => showModalBottomSheet<R>(
  context: c,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (ctx) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(20, 26, 20, 20 + MediaQuery.viewInsetsOf(ctx).bottom + MediaQuery.viewPaddingOf(ctx).bottom),
    child: Builder(
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [Semantics(header: true, child: Text(title, style: T.head.copyWith(color: color))), for (final w in build(ctx)) Padding(padding: const EdgeInsets.only(top: 14), child: w)],
      ),
    ),
  ),
);

/// Asks for one text or number. Closes itself only when [save] worked.
Future<void> askText(BuildContext c, {required String title, required String label, String value = '', String? hint, String button = 'Save', bool number = false, int? max, int lines = 1, String? help, TextStyle? style, TextCapitalization caps = TextCapitalization.sentences, required Future<bool> Function(String) save}) async {
  final t = TextEditingController(text: value);
  await sheet<void>(c, title, (ctx) {
    Future<void> go() async {
      if (await save(t.text.trim()) && ctx.mounted) ctx.close();
    }

    return [Field(label, t, hint: hint, number: number, max: max, lines: lines, style: style, caps: caps, autofocus: true, onDone: lines == 1 ? go : null), if (help != null) Text(help, style: T.muted), Btn(button, go)];
  });
}

class BellButton extends StatelessWidget {
  const BellButton(this.onTap, {super.key});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final n = context.app.me?.unread ?? 0;
    return IconButton(onPressed: onTap, tooltip: n > 0 ? 'Notifications, $n new' : 'Notifications', icon: Badge(isLabelVisible: n > 0, backgroundColor: C.bad, smallSize: 10, child: const Icon(Ph.bell, size: 26)));
  }
}

/// A round white button that floats on the map.
class FloatBtn extends StatelessWidget {
  const FloatBtn(this.icon, this.label, this.onTap, {super.key, this.text});
  final IconData icon;
  final String label;
  final String? text;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: Material(
      color: C.white,
      elevation: 3,
      shadowColor: const Color(0x80000000),
      borderRadius: BorderRadius.circular(26),
      child: InkWell(
        borderRadius: BorderRadius.circular(26),
        onTap: onTap,
        child: SizedBox(
          height: 48,
          width: text == null ? 48 : null,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: text == null ? 0 : 16),
            child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [Icon(icon, size: 23), if (text != null) const SizedBox(width: 8), if (text != null) Padding(padding: const EdgeInsets.only(top: 3), child: Text(text!, style: T.strong))]),
          ),
        ),
      ),
    ),
  );
}

/// A sheet over a full-screen map. The person can pull it up to read and down to see the road.
class MapSheet extends StatefulWidget {
  const MapSheet({super.key, required this.map, required this.children, this.top = const [], this.start = .56, this.footer, this.onRefresh});
  final Widget map;
  final List<Widget> children, top;
  final List<Widget>? footer;
  final double start;
  final Future<void> Function()? onRefresh;

  /// How far the sheet comes up when it is pulled down: the rest is map.
  static const low = .24;
  @override
  State<MapSheet> createState() => _MapSheetState();
}

class _MapSheetState extends State<MapSheet> {
  late final _part = ValueNotifier<double>(widget.start);
  @override
  void dispose() {
    _part.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: LayoutBuilder(
      builder: (context, box) => NotificationListener<DraggableScrollableNotification>(
        onNotification: (n) {
          _part.value = n.extent;
          return false;
        },
        child: Stack(
          children: [
            Positioned.fill(bottom: box.maxHeight * MapSheet.low - 24, child: MapCover(part: _part, height: box.maxHeight, start: widget.start, child: widget.map)),
            Positioned(left: 14, right: 14, top: MediaQuery.paddingOf(context).top + 10, child: Row(children: widget.top)),
            DraggableScrollableSheet(
              initialChildSize: widget.start,
              minChildSize: MapSheet.low,
              maxChildSize: .92,
              snap: true,
              snapSizes: [widget.start],
              builder: (context, scroll) => DecoratedBox(
                decoration: const BoxDecoration(color: C.white, borderRadius: BorderRadius.vertical(top: Radius.circular(20)), boxShadow: [BoxShadow(color: Color(0x29000000), blurRadius: 18, offset: Offset(0, -2))]),
                child: ListView(
                  controller: scroll,
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 32),
                  children: [Center(child: Container(width: 40, height: 4, margin: const EdgeInsets.only(bottom: 16), decoration: BoxDecoration(color: const Color(0xFFCFCFCF), borderRadius: BorderRadius.circular(2)))), ...widget.children],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
    bottomNavigationBar: widget.footer == null || widget.footer!.isEmpty ? null : Footer(widget.footer!),
  );
}

/// Tells the map how much of it a sheet hides, so that buttons and the route stay in view.
class MapCover extends InheritedWidget {
  const MapCover({super.key, required this.part, required this.height, required this.start, required super.child});
  final ValueNotifier<double> part;
  final double height, start;
  double hidden(double part) => ((part - MapSheet.low) * height + 24).clamp(24.0, height);
  static MapCover? of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<MapCover>();
  @override
  bool updateShouldNotify(MapCover old) => old.height != height || old.start != start;
}

class Gap extends StatelessWidget {
  const Gap(this.size, {super.key});
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox(height: size, width: size);
}

class Heading extends StatelessWidget {
  const Heading(this.text, {super.key, this.action, this.onTap});
  final String text;
  final String? action;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Row(children: [Expanded(child: Semantics(header: true, child: Text(text, style: T.title))), if (action != null) TextButton(onPressed: onTap, child: Text(action!, style: const TextStyle(fontSize: 16, color: C.ink, fontWeight: FontWeight.w600, decoration: TextDecoration.underline)))]);
}

/// Pickup and drop with the road line between them.
class RouteLine extends StatelessWidget {
  const RouteLine(this.from, this.to, {super.key, this.fromSub, this.toSub});
  final String from, to;
  final String? fromSub, toSub;
  @override
  Widget build(BuildContext context) {
    Widget text(String t, String? s) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t, style: const TextStyle(fontWeight: FontWeight.w600, height: 1.3)), if (s != null) Text(s, style: T.muted)]);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ExcludeSemantics(child: SizedBox(width: 14, child: CustomPaint(painter: _RoutePaint()))),
          const Gap(14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [text(from, fromSub), const Gap(16), text(to, toSub)])),
        ],
      ),
    );
  }
}

class _RoutePaint extends CustomPainter {
  const _RoutePaint();
  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2, p = Paint()..color = C.ink;
    canvas.drawRect(Rect.fromLTRB(x - 1, 14, x + 1, size.height - 16), p);
    canvas.drawCircle(Offset(x, 11), 5.5, p);
    canvas.drawCircle(Offset(x, 11), 2.2, Paint()..color = C.white);
    canvas.drawRect(Rect.fromCenter(center: Offset(x, size.height - 12), width: 11, height: 11), p);
    canvas.drawRect(Rect.fromCenter(center: Offset(x, size.height - 12), width: 4.4, height: 4.4), Paint()..color = C.yellow);
  }

  @override
  bool shouldRepaint(_RoutePaint old) => false;
}

/// The fare, with the driver's usual price struck out when this trip is cheaper.
class Fare extends StatelessWidget {
  const Fare(this.now, {super.key, this.usual, this.end = true});
  final int now;
  final int? usual;
  final bool end;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: end ? CrossAxisAlignment.end : CrossAxisAlignment.start,
    children: [Text(rupees(now), style: T.price), if (usual != null) Text(rupees(usual!), semanticsLabel: 'usual fare ${rupees(usual!)}', style: T.muted.copyWith(decoration: TextDecoration.lineThrough, height: 1.2))],
  );
}

/// What is in the fare and what is not, each with its own picture.
class TermsList extends StatelessWidget {
  const TermsList(this.t, {super.key, this.km, this.hours});
  final Terms t;
  final int? km, hours;
  @override
  Widget build(BuildContext context) {
    final more = t.extraKm == null ? null : '${rupees(t.extraKm!)} for each km after that';
    final yes = [
      if (hours != null) (Ph.timer, '$hours hours included', 'Counted from pickup until you are dropped back'),
      if (km != null && km! > 0) (Ph.gauge, '$km km included', more),
      (Ph.fuel, 'Fuel included', 'You do not pay for petrol, diesel or CNG'),
      if (t.toll) (Ph.receipt, 'Toll and state tax included', null),
      if (t.allowance) (Ph.driverHat, 'Driver allowance included', 'Food and night stay of the driver'),
      if (t.parking) (Ph.parking, 'Parking included', null),
      if (t.waitFree > 0) (Ph.clock, '${plural(t.waitFree, 'hour')} free waiting', null),
    ];
    final no = [
      if (!t.toll) (Ph.receipt, 'Toll and state tax', 'You pay what the receipt says'),
      if (!t.allowance) (Ph.driverHat, 'Driver allowance', 'Ask the driver how much'),
      if (!t.parking) (Ph.parking, 'Parking', 'You pay what the receipt says'),
    ];
    Widget row((IconData, String, String?) x, bool good) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: 46,
            height: 42,
            child: Stack(
              children: [
                Container(width: 40, height: 40, decoration: BoxDecoration(color: good ? C.goodSoft : C.badSoft, borderRadius: BorderRadius.circular(12)), child: Icon(x.$1, size: 23, color: good ? C.good : C.bad)),
                Positioned(right: 0, bottom: 0, child: Container(width: 17, height: 17, decoration: BoxDecoration(color: good ? C.good : C.bad, shape: BoxShape.circle, border: Border.all(color: C.white, width: 1.5)), child: Icon(good ? Ph.check : Ph.plus, size: 10, color: C.white))),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(x.$2, style: const TextStyle(height: 1.3, fontWeight: FontWeight.w600)), if (x.$3 != null) Text(x.$3!, style: T.muted.copyWith(height: 1.3))])),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final x in yes) row(x, true),
        if (no.isNotEmpty) const Padding(padding: EdgeInsets.only(top: 12, bottom: 2), child: Text('You pay extra', style: TextStyle(fontWeight: FontWeight.w700))),
        for (final x in no) row(x, false),
      ],
    );
  }
}

/// A picture of the car type. The driver's own photo comes first when there is one.
class CarPic extends StatelessWidget {
  const CarPic(this.type, {super.key, this.width = 110, this.photo});
  final String? type, photo;
  final double width;
  @override
  Widget build(BuildContext context) {
    final drawn = Image.asset('assets/images/car_${carTypes.containsKey(type) ? type : 'sedan'}.png', width: width, height: width / 2, fit: BoxFit.contain, filterQuality: FilterQuality.medium, excludeFromSemantics: true);
    return photo == null ? drawn : ClipRRect(borderRadius: BorderRadius.circular(10), child: ServerImage(photo!, label: 'The car', width: width, height: width * .68, fallback: drawn));
  }
}

/// A few facts side by side, each a picture with few words.
class IconSteps extends StatelessWidget {
  const IconSteps(this.l, {super.key, this.arrows = false});
  final List<(IconData, String)> l;
  final bool arrows;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(6, 16, 6, 12),
    decoration: BoxDecoration(color: C.sign, borderRadius: BorderRadius.circular(16)),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, (icon, text)) in l.indexed) ...[
          if (i > 0 && arrows) const Padding(padding: EdgeInsets.only(top: 12), child: Icon(Ph.next, size: 18, color: Color(0xFFBFE0CD))),
          Expanded(child: Column(children: [Container(width: 44, height: 44, decoration: const BoxDecoration(color: C.yellow, shape: BoxShape.circle), child: Icon(icon, size: 24)), const SizedBox(height: 8), Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: C.white, fontSize: 15, height: 1.2, fontWeight: FontWeight.w600)))])),
        ],
      ],
    ),
  );
}

/// Seats, bags and AC in one line of small pictures.
class CarFacts extends StatelessWidget {
  const CarFacts(this.d, {super.key});
  final Driver d;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 12,
    runSpacing: 4,
    children: [
      for (final (icon, text, label) in [(Ph.people, '${d.seats}', plural(d.seats, 'seat')), (Ph.bag, '${d.luggage}', plural(d.luggage, 'bag')), (Ph.thermometer, d.ac ? 'AC' : 'No AC', d.ac ? 'AC' : 'No AC')])
        Semantics(label: label, excludeSemantics: true, child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 19, color: C.muted), const SizedBox(width: 5), Padding(padding: const EdgeInsets.only(top: 3), child: Text(text, style: const TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w600)))])),
    ],
  );
}

/// A line of car types to choose from, each with its picture.
class CarChoice extends StatelessWidget {
  const CarChoice({super.key, required this.value, required this.onChanged, this.any = 'All cars', this.only});
  final String? value;
  final String any;
  final Set<String>? only;
  final ValueChanged<String?> onChanged;
  static const names = {'hatchback': 'Small', 'sedan': 'Sedan', 'suv': 'SUV', 'tempo': 'Tempo'};
  static const seats = {'hatchback': '4 seats', 'sedan': '4 seats', 'suv': '6 to 7 seats', 'tempo': '9 or more'};
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 96,
    child: ListView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      children: [
        for (final k in <String?>[null, ...names.keys.where((k) => only == null || only!.contains(k))])
          Padding(
            padding: const EdgeInsets.only(right: 9),
            child: Semantics(
              button: true,
              selected: value == k,
              child: Press(
                child: Material(
                  color: value == k ? C.warm : C.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: value == k ? C.ink : C.line, width: value == k ? 2 : 1.5)),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onChanged(k),
                    child: SizedBox(
                      width: k == null ? 84 : 104,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SizedBox(height: 42, child: k == null ? const Icon(PhF.taxi, size: 31) : CarPic(k, width: 82)),
                          const SizedBox(height: 4),
                          Text(k == null ? any : names[k]!, style: const TextStyle(fontSize: 15, height: 1.15, fontWeight: FontWeight.w700)),
                          if (k != null) Text(seats[k]!, style: const TextStyle(fontSize: 13, height: 1.25, color: C.muted)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// Checks a form and shows the first wrong field, also when it is off the screen.
bool formOk(GlobalKey<FormState> form) {
  final wrong = form.currentState!.validateGranularly();
  if (wrong.isEmpty) return true;
  Scrollable.ensureVisible(wrong.first.context, alignment: .2, duration: const Duration(milliseconds: 250));
  return false;
}

/// The yellow top of both home screens. Black on taxi yellow reads well in the sun.
class HomeTop extends StatelessWidget {
  const HomeTop({super.key, required this.title, required this.sub, required this.child, this.onSub});
  final String title, sub;
  final VoidCallback? onSub;
  final Widget child;
  @override
  Widget build(BuildContext context) => AnnotatedRegion(
    value: SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: Colors.white),
    child: Stack(
      children: [
        const Positioned(left: 0, right: 0, top: 0, bottom: 54, child: DecoratedBox(decoration: BoxDecoration(color: C.yellow, borderRadius: BorderRadius.vertical(bottom: Radius.circular(26))))),
        Padding(
          padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 10, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      button: onSub != null,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: onSub,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(4, 5, 4, 3),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.head), Row(mainAxisSize: MainAxisSize.min, children: [Flexible(child: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, height: 1.35, fontWeight: FontWeight.w600))), if (onSub != null) const Padding(padding: EdgeInsets.only(left: 5), child: Icon(Ph.down, size: 16))])]),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const _TopBell(),
                ],
              ),
              const SizedBox(height: 14),
              child,
            ],
          ),
        ),
      ],
    ),
  );
}

class _TopBell extends StatelessWidget {
  const _TopBell();
  @override
  Widget build(BuildContext context) {
    final n = context.app.me?.unread ?? 0;
    return Badge(isLabelVisible: n > 0, backgroundColor: C.bad, label: Text('$n'), offset: const Offset(-4, 4), child: RoundBtn(Ph.bell, n > 0 ? 'Notifications, $n new' : 'Notifications', () => context.app.openLink?.call(const {'view': 'notices'}), color: const Color(0x66FFFFFF)));
  }
}

/// A white card that lies half on the yellow top.
class TopCard extends StatelessWidget {
  const TopCard({super.key, required this.children, this.pad = const EdgeInsets.all(14)});
  final List<Widget> children;
  final EdgeInsets pad;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: C.white, borderRadius: BorderRadius.circular(18), boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 16, offset: Offset(0, 5))]),
    child: Padding(padding: pad, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)),
  );
}

class SignFrame extends StatelessWidget {
  const SignFrame(this.rows, {super.key});
  final List<Widget> rows;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(border: Border.all(color: C.white, width: 2.5), borderRadius: BorderRadius.circular(16)),
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Material(color: Colors.transparent, child: Column(children: [for (final (i, w) in rows.indexed) ...[if (i > 0) const Padding(padding: EdgeInsets.symmetric(horizontal: 14), child: Divider(color: Color(0x4DFFFFFF))), w]])),
  );
}
