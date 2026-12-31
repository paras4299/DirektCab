import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'backend.dart';
import 'config.dart';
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
          Stage.offline => Scaffold(body: Center(child: Empty('No internet', 'Check your connection. Your bookings are safe.', icon: Ph.offline, button: 'Try again', onTap: app.start))),
          Stage.update => Scaffold(
            body: Center(
              child: Empty('Update DirektCab', 'This version is too old to work safely. Install the new version to continue.', icon: Ph.update, button: 'Get the update', onTap: () => openUri(context, Uri.parse('${Config.apiUrl}/'), 'Open the Play Store and update DirektCab.')),
            ),
          ),
          Stage.login => const WelcomePage(),
          Stage.home => switch (context.app.role) {
            Role.customer => const CustomerShell(),
            Role.driver => const DriverShell(),
          },
        },
      ),
    ),
  );
}

class _Splash extends StatelessWidget {
  const _Splash();
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: C.ink,
    body: Center(child: Image.asset('assets/images/logo_dark.png', width: 250, semanticLabel: 'DirektCab')),
  );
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
