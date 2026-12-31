import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'backend.dart';
import 'config.dart';
import 'screens/account.dart';
import 'screens/call.dart';
import 'screens/auth.dart';
import 'screens/booking.dart';
import 'screens/chat.dart';
import 'screens/customer.dart';
import 'screens/driver.dart';
import 'screens/requests.dart';
import 'ui.dart';

class DirektCab extends StatefulWidget {
  const DirektCab({super.key, required this.backend, this.onApp});
  final Backend backend;
  final void Function(AppState app)? onApp;
  @override
  State<DirektCab> createState() => _DirektCabState();
}

class _DirektCabState extends State<DirektCab> with WidgetsBindingObserver {
  late final AppState app = AppState(widget.backend);
  final _nav = GlobalKey<NavigatorState>();
  Stage? _stage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    app.openLink = _open;
    app.addListener(_stageChanged);
    widget.onApp?.call(app);
    app.start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    app.removeListener(_stageChanged);
    app.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) app.resumed();
  }

  // The back button closes the big call screen first. The call goes on.
  @override
  Future<bool> didPopRoute() async {
    if (!app.calls.open) return false;
    app.calls.busy ? (app.calls.stage == CallStage.incoming ? null : app.calls.show(false)) : app.calls.dismiss();
    return true;
  }

  // Logging in or out closes every open page.
  void _stageChanged() {
    if (_stage == app.stage) return;
    _stage = app.stage;
    _nav.currentState?.popUntil((r) => r.isFirst);
  }

  /// Opens the page that a notification is about.
  void _open(Json link) {
    final nav = _nav.currentState;
    if (nav == null || app.stage != Stage.home) return;
    final view = link['view'] as String? ?? '';
    Widget? page;
    switch (view) {
      case 'booking':
        page = BookingPage(link['id'] as String);
      case 'chat':
        page = ChatPage(tripId: link['tripId'] as String, customerId: link['customerId'] as String?);
      case 'trip':
        page = TripPage(id: link['id'] as String, pickup: Place.of(obj(link['pickup'])), drop: Place.of(obj(link['drop'])), people: (link['people'] as num).toInt());
      case 'results':
        page = ResultsPage(from: Place.of(obj(link['pickup'])), to: Place.of(obj(link['drop'])), people: (link['people'] as num).toInt(), date: link['date'] as String);
      case 'notices':
        page = const NoticesPage();
      case 'calls':
        page = const CallsPage();
      case 'call':
        app.calls.look();
      case 'plan':
        app.setRole(Role.driver);
        page = const PlanPage();
      case 'register':
        app.setRole(Role.driver);
        page = const RegisterPage();
      case 'post':
        app.setRole(Role.driver);
      case 'request':
        page = RequestPage(link['id'] as String);
    }
    if (page != null) nav.push<void>(MaterialPageRoute(builder: (_) => page!));
  }

  @override
  Widget build(BuildContext context) => AppScope(
    app: app,
    child: MaterialApp(
      title: 'DirektCab',
      debugShowCheckedModeBanner: false,
      navigatorKey: _nav,
      theme: appTheme,
      builder: (context, child) => AnnotatedRegion(
        value: SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: Colors.white),
        child: MediaQuery.withClampedTextScaling(maxScaleFactor: 1.6, child: Stack(children: [CallBar(app, child: child!), _Notice(app), CallScreen(app)])),
      ),
      home: Builder(
        builder: (context) => switch (context.app.stage) {
          Stage.loading => const _Splash(),
          Stage.offline => Scaffold(body: Center(child: Empty('Cannot reach DirektCab', 'Check your internet, then try again. Your bookings are safe.', icon: Ph.offline, button: 'Try again', onTap: app.start))),
          Stage.update => Scaffold(
            body: Center(
              child: Empty('Update DirektCab', 'This version is too old to work safely. Install the new version to continue.', icon: Ph.update, button: 'Get the update', onTap: () => openUri(context, Uri.parse('${Config.apiUrl}/'), 'Open the Play Store and update DirektCab.')),
            ),
          ),
          Stage.login => const AskClose(child: WelcomePage()),
          Stage.home => switch (context.app.role) {
            Role.customer => const CustomerShell(),
            Role.driver => const DriverShell(),
          },
        },
      ),
    ),
  );
}

/// The opening screen: the logo settles, and a cab drives along a road until the app is ready.
class _Splash extends StatefulWidget {
  const _Splash();
  @override
  State<_Splash> createState() => _SplashState();
}

class _SplashState extends State<_Splash> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!MediaQuery.disableAnimationsOf(context) && !_c.isAnimating) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion(
    value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: C.ink),
    child: Scaffold(
      backgroundColor: C.ink,
      body: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          TweenAnimationBuilder<double>(tween: Tween(begin: .9, end: 1), duration: const Duration(milliseconds: 500), curve: Curves.easeOutBack, builder: (_, v, child) => Transform.scale(scale: v, child: child), child: Image.asset('assets/images/logo_dark.png', width: 250, semanticLabel: 'DirektCab')),
          const Gap(44),
          SizedBox(height: 74, width: double.infinity, child: AnimatedBuilder(animation: _c, builder: (_, _) => CustomPaint(painter: _Road(_c.value)))),
        ],
      ),
    ),
  );
}

class _Road extends CustomPainter {
  const _Road(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size s) {
    final y = s.height - 12, mid = s.width / 2, dash = Paint()..color = const Color(0xFF6B6B6B)..strokeWidth = 4..strokeCap = StrokeCap.round;
    for (var x = -t * 52; x < s.width + 52; x += 52) {
      canvas.drawLine(Offset(x, y), Offset(x + 26, y), dash);
    }
    final icon = TextPainter(text: TextSpan(text: String.fromCharCode(PhF.taxi.codePoint), style: TextStyle(fontFamily: PhF.taxi.fontFamily, fontSize: 52, color: C.yellow)), textDirection: TextDirection.ltr)..layout();
    icon.paint(canvas, Offset(mid - icon.width / 2, y - icon.height - 1 + (t < .5 ? t : 1 - t) * 3));
    icon.dispose();
  }

  @override
  bool shouldRepaint(_Road old) => old.t != t;
}

/// Short messages at the top of the screen, above every page and sheet.
class _Notice extends StatelessWidget {
  const _Notice(this.app);
  final AppState app;
  @override
  Widget build(BuildContext context) => SafeArea(
    child: Align(
      alignment: Alignment.topCenter,
      child: ValueListenableBuilder(
        valueListenable: app.notice,
        builder: (_, n, _) => AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: n == null
              ? const SizedBox()
              : Padding(
                  key: ValueKey(n.text),
                  padding: const EdgeInsets.fromLTRB(60, 6, 12, 0),
                  child: Semantics(
                    liveRegion: true,
                    child: Material(
                      color: n.error ? C.bad : C.ink,
                      elevation: 4,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => app.notice.value = null,
                        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12), child: Text(n.text, style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.35, fontWeight: FontWeight.w600))),
                      ),
                    ),
                  ),
                ),
        ),
      ),
    ),
  );
}
