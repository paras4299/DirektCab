import 'dart:async';

import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../ride_map.dart';
import '../ui.dart';
import 'account.dart';
import 'customer.dart';
import 'driver.dart';

/// The first screen: a cab driving down the real highway, and two clear ways in.
class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});

  void _join(BuildContext context, Role r) {
    context.read.setRole(r);
    context.open<void>(const SignUpPage());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: C.yellow,
    body: Column(
      children: [
        const Expanded(child: IgnorePointer(child: ExcludeSemantics(child: _Highway()))),
        Container(
          color: C.yellow,
          padding: const EdgeInsets.fromLTRB(24, 26, 24, 12),
          child: SafeArea(
            top: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Settle(child: Align(alignment: Alignment.centerLeft, child: Image.asset('assets/images/logo_yellow.png', width: 156, semanticLabel: 'DirektCab'))),
                const Gap(16),
                Settle(step: 1, child: Text('Cabs already going your way', style: T.hero.copyWith(fontSize: 38, height: 1.03, letterSpacing: -1.3))),
                const Gap(8),
                const Settle(step: 2, child: Text('Agree on the fare with the driver. Pay the driver directly.')),
                const Gap(22),
                Settle(step: 3, child: Btn('I need a cab', () => _join(context, Role.customer), icon: PhF.taxi)),
                const Gap(10),
                Settle(step: 4, child: Btn('I drive a cab', () => _join(context, Role.driver), look: Look.white, icon: PhF.steering)),
                const Gap(4),
                Btn('I have an account. Log in', () => context.open<void>(const LogInPage()), look: Look.plain),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// Delhi to Mumbai, the busiest long road in the country, with one cab on its way.
class _Highway extends StatefulWidget {
  const _Highway();
  @override
  State<_Highway> createState() => _HighwayState();
}

class _HighwayState extends State<_Highway> {
  static const _stops = [(28.61, 77.21), (28.02, 76.53), (27.55, 76.2), (26.91, 75.79), (26.45, 74.64), (25.75, 74.1), (24.58, 73.71), (23.6, 72.96), (23.02, 72.57), (22.31, 73.18), (21.7, 73.0), (21.17, 72.83), (20.37, 72.91), (19.69, 72.77), (19.08, 72.88)];
  static final _road = RoadRoute.of({'pts': [for (final (a, b) in _stops) [a, b]], 'km': 1400, 'min': 1400, 'src': 'osrm'});
  int _i = 4;
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _timer?.cancel();
    } else {
      _timer ??= Timer.periodic(const Duration(milliseconds: 1500), (_) => setState(() => _i = _i >= _stops.length - 2 ? 1 : _i + 1));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RideMap(center: const LatLng(24.2, 74.4), zoom: 5.9, round: false, tools: false, route: _road, car: CarPosition(_stops[_i].$1, _stops[_i].$2, DateTime.now()), pad: EdgeInsets.fromLTRB(40, MediaQuery.paddingOf(context).top + 30, 40, 30));
}

mixin _Enter<W extends StatefulWidget> on State<W> {
  bool hidden = true;
  Widget eye() => IconButton(tooltip: hidden ? 'Show password' : 'Hide password', icon: Icon(hidden ? Ph.eye : Ph.eyeOff, color: C.ink), onPressed: () => setState(() => hidden = !hidden));
  Future<void> enter(String action, Json body) => context.attempt(() async {
    final app = context.read;
    await app.backend.call(action, body);
    CustomerShell.tab.value = DriverShell.tab.value = 0;
    TextInput.finishAutofillContext();
    await app.entered();
  });
}

class SignUpPage extends StatefulWidget {
  const SignUpPage({super.key});
  @override
  State<SignUpPage> createState() => _SignUpPageState();
}

class _SignUpPageState extends State<SignUpPage> with _Enter {
  final _form = GlobalKey<FormState>(), _name = TextEditingController(), _phone = TextEditingController(), _email = TextEditingController(), _pass = TextEditingController();

  Future<void> _go() async {
    if (formOk(_form)) await enter('auth.signup', {'name': _name.text, 'phone': _phone.text, 'email': _email.text, 'password': _pass.text});
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return Screen(
      title: '',
      footer: [Btn('Create account', _go)],
      children: [
        const Text('Create your account', style: T.hero),
        Choice(options: const {Role.customer: 'I need a cab', Role.driver: 'I drive a cab'}, value: app.role, onChanged: app.setRole),
        Form(
          key: _form,
          child: AutofillGroup(
            child: Column(
              children: [
                Field('Full name', _name, caps: TextCapitalization.words, max: 50, autofill: const [AutofillHints.name], check: (v) => v.length < 2 ? 'Enter your name.' : null),
                const Gap(16),
                Field('Mobile number', _phone, phone: true, max: 16, prefix: '+91  ', autofill: const [AutofillHints.telephoneNumberNational], check: (v) => v.replaceAll(RegExp(r'\D'), '').length < 10 ? 'Enter a 10-digit mobile number.' : null),
                const Gap(16),
                Field('Email', _email, email: true, max: 120, autofill: const [AutofillHints.email], check: (v) => RegExp(r'^\S+@\S+\.\S{2,}$').hasMatch(v) ? null : 'Enter a valid email address.'),
                const Gap(16),
                Field('Password', _pass, secret: hidden, end: eye(), max: 200, hint: 'At least 8 characters', autofill: const [AutofillHints.newPassword], check: (v) => v.length < 8 ? 'Use at least 8 characters.' : null, onDone: _go),
              ],
            ),
          ),
        ),
        Row(
          children: [
            const Expanded(child: Text('By creating an account you accept our terms.', style: T.muted)),
            TextButton(onPressed: () => context.open<void>(const LegalPage()), child: const Text('Read', style: TextStyle(color: C.ink, fontWeight: FontWeight.w600, decoration: TextDecoration.underline))),
          ],
        ),
      ],
    );
  }
}

class LogInPage extends StatefulWidget {
  const LogInPage({super.key});
  @override
  State<LogInPage> createState() => _LogInPageState();
}

class _LogInPageState extends State<LogInPage> with _Enter {
  final _login = TextEditingController(), _pass = TextEditingController();
  Future<void> _go() => enter('auth.login', {'login': _login.text, 'password': _pass.text});

  @override
  Widget build(BuildContext context) => Screen(
    title: '',
    children: [
      const Text('Welcome back', style: T.hero),
      AutofillGroup(
        child: Column(
          children: [
            Field('Email or mobile number', _login, email: true, max: 120, autofill: const [AutofillHints.username]),
            const Gap(16),
            Field('Password', _pass, secret: hidden, end: eye(), max: 200, autofill: const [AutofillHints.password], onDone: _go),
          ],
        ),
      ),
      Btn('Log in', _go),
      Btn('Forgot password', () => context.open<void>(ForgotPage(_login.text)), look: Look.plain),
    ],
  );
}

class ForgotPage extends StatefulWidget {
  const ForgotPage(this.login, {super.key});
  final String login;
  @override
  State<ForgotPage> createState() => _ForgotPageState();
}

class _ForgotPageState extends State<ForgotPage> with _Enter {
  late final _login = TextEditingController(text: widget.login);
  final _code = TextEditingController(), _pass = TextEditingController();
  bool _asked = false, _sent = false;

  Future<void> _ask() => context.attempt(() async {
    final r = obj(await context.read.backend.call('auth.forgot', {'login': _login.text}));
    setState(() {
      _asked = true;
      _sent = r['sent'] == true;
    });
  });

  @override
  Widget build(BuildContext context) => Screen(
    title: '',
    children: [
      const Text('Set a new password', style: T.hero),
      Field('Email or mobile number', _login, email: true, max: 120),
      if (!_asked) Btn('Get a code', _ask) else ...[
        Text(_sent ? 'If this account exists, we sent a code to its email. It works for 15 minutes.' : 'Call our support team. After checking that it is you, they give you a code.'),
        Field('Code', _code, number: true, max: 8, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: 6)),
        Field('New password', _pass, secret: hidden, end: eye(), max: 200, hint: 'At least 8 characters'),
        Btn('Save and log in', () => enter('auth.reset', {'login': _login.text, 'code': _code.text, 'password': _pass.text})),
      ],
    ],
  );
}
