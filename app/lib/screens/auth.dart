import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../ride_map.dart';
import '../ui.dart';
import 'account.dart';
import 'customer.dart';
import 'driver.dart';

/// The first screen: the road network of India, and two clear ways in.
class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: C.yellow,
    body: Column(
      children: [
        const Expanded(child: IgnorePointer(child: ExcludeSemantics(child: RideMap(center: LatLng(22.6, 72.4), zoom: 6.4, round: false)))),
        Container(
          color: C.yellow,
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
          child: SafeArea(
            top: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(alignment: Alignment.centerLeft, child: Image.asset('assets/images/logo_yellow.png', width: 156, semanticLabel: 'DirektCab')),
                const Gap(18),
                Text('Cabs already going your way', style: T.hero.copyWith(fontSize: 40, height: 1.02, letterSpacing: -1.4)),
                const Gap(8),
                const Text('Agree on the fare with the driver. Pay the driver directly.'),
                const Gap(24),
                Btn('Create account', () => context.open<void>(const SignUpPage())),
                const Gap(10),
                Btn('Log in', () => context.open<void>(const LogInPage()), look: Look.plain),
              ],
            ),
          ),
        ),
      ],
    ),
  );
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
