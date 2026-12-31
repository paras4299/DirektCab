import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../ui.dart';
import 'customer.dart';
import 'business.dart';
import 'call.dart';
import 'driver.dart';

class AccountPage extends StatelessWidget {
  const AccountPage({super.key});

  void _role(BuildContext c, Role r) {
    CustomerShell.tab.value = 0;
    DriverShell.tab.value = 0;
    c.read.setRole(r);
  }

  void _contact(BuildContext c) {
    final now = c.read.me!.contact, name = TextEditingController(text: now?.name), phone = TextEditingController(text: now?.phone);
    sheet<void>(
      c,
      'Emergency contact',
      (ctx) => [
        const Text('In an emergency you can message this person your trip and car details with one tap.', style: T.muted),
        Field('Name', name, caps: TextCapitalization.words, max: 50),
        Field('Mobile number', phone, phone: true, max: 16),
        Btn('Save', () async {
          if (await ctx.act('me.update', {
                'contact': {'name': name.text, 'phone': phone.text},
              }, 'Contact saved.') &&
              ctx.mounted) {
            ctx.close();
          }
        }),
        if (now != null)
          Btn('Remove contact', () async {
            if (await ctx.act('me.update', {'contact': null}, 'Contact removed.') && ctx.mounted) ctx.close();
          }, look: Look.plain),
      ],
    );
  }

  void _password(BuildContext c) {
    final old = TextEditingController(), pass = TextEditingController();
    sheet<void>(c, 'Change password', (ctx) => [
      Field('Current password', old, secret: true, max: 200),
      Field('New password', pass, secret: true, max: 200, hint: 'At least 8 characters'),
      Btn('Save', () async {
        if (await ctx.act('me.password', {'old': old.text, 'password': pass.text}, 'Password changed. Other phones are logged out.') && ctx.mounted) ctx.close();
      }),
    ]);
  }

  void _delete(BuildContext c) => sheet<void>(
    c,
    'Delete your account?',
    (ctx) => [
      const Text('Your number, name, documents and messages will be removed. This cannot be undone.'),
      Btn('Delete my account', () async {
        final app = ctx.read;
        if (await ctx.attempt(() => app.backend.call('me.delete'))) {
          await app.leave(tellServer: false);
          app.say('Your account is deleted.');
        }
      }, look: Look.danger),
      Btn('Keep account', () => ctx.close(), look: Look.line),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final app = context.app, me = app.me;
    if (me == null) return const SizedBox();
    final d = me.driver, s = me.settings;
    return Screen(
      title: 'Account',
      actions: [BellButton(() => context.open<void>(const NoticesPage()))],
      onRefresh: app.refreshMe,
      children: [
        Row(
          children: [
            Face(name: me.name, photo: d?.photo, size: 60),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(me.name.isEmpty ? 'Add your name' : me.name, style: T.title), Text('+91 ${me.phone}', style: T.muted)])),
          ],
        ),
        Lines([
          if (app.role == Role.customer) ...[
            Line(Ph.heart, 'Saved drivers', () => context.open<void>(const SavedPage()), text: 'Drivers your family trusts'),
            Line(Ph.bell, 'Route alerts', () => context.open<void>(const AlertsPage()), text: 'Get told when a cab is posted'),
          ],
          if (app.role == Role.driver) ...[
            Line(Ph.card, 'Car and documents', () => context.open<void>(const RegisterPage()), text: driverStatus[d?.status] ?? 'Not started'),
            Line(Ph.wallet, 'Monthly plan', () => context.open<void>(const PlanPage()), text: d?.planOn == true ? 'On until ${dayName(dayKey(d!.planUntil))}' : 'Off'),
            if (d?.card.slug != null) Line(Ph.qr, 'My page and QR code', () => context.open<void>(const MyPage()), text: 'Share it with your customers'),
            Line(Ph.calendar, 'My calendar', () => context.open<void>(const CalendarPage()), text: 'Free, busy and returning days'),
          ],
          Line(Ph.history, 'Calls', () => context.open<void>(const CallsPage()), text: 'Calls inside the app'),
          Line(Ph.family, 'Emergency contact', () => _contact(context), text: me.contact == null ? 'Not added' : '${me.contact!.name}, ${me.contact!.phone}'),
        ]),
        const Heading('Account'),
        Lines([
          Line(Ph.edit, 'Your name', () => askText(context, title: 'Your name', label: 'Full name', value: me.name, max: 50, caps: TextCapitalization.words, save: (v) => context.act('me.update', {'name': v}, 'Saved.')), text: me.name),
          Line(Ph.mail, 'Email', () => askText(context, title: 'Your email', label: 'Email', value: me.email, max: 120, caps: TextCapitalization.none, save: (v) => context.act('me.update', {'email': v}, 'Saved.')), text: me.email),
          Line(Ph.key, 'Change password', () => _password(context)),
          Line(app.role == Role.customer ? Ph.steering : Ph.account, app.role == Role.customer ? (d == null ? 'Drive with DirektCab' : 'Switch to driver') : 'Switch to customer', () => _role(context, app.role == Role.customer ? Role.driver : Role.customer)),
        ]),
        const Heading('Help'),
        Lines([
          if (s.supportPhone.isNotEmpty) Line(Ph.support, 'Call support', () => callPhone(context, s.supportPhone), text: s.supportPhone),
          if (s.supportPhone.isNotEmpty) Line(Ph.whatsapp, 'WhatsApp support', () => openWhatsApp(context, 'Hello DirektCab, I need help.', phone: s.supportPhone)),
          Line(Ph.help, 'How it works', () => context.open<void>(const HelpPage())),
          Line(Ph.doc, 'Terms and privacy', () => context.open<void>(const LegalPage())),
        ]),
        Btn('Log out', app.leave, look: Look.line),
        Btn('Delete my account', () => _delete(context), look: Look.plain),
        const Text('Version ${Config.build}', style: T.muted, textAlign: TextAlign.center),
      ],
    );
  }
}

class NoticesPage extends StatelessWidget {
  const NoticesPage({super.key});
  @override
  Widget build(BuildContext context) => Load<List<Json>>(
    title: 'Notifications',
    live: false,
    get: () async {
      final app = context.read, l = listOf(await app.backend.call('notifs'), (j) => j);
      await app.refreshMe();
      return l;
    },
    build: (context, l, again) => Screen(
      title: 'Notifications',
      onRefresh: again,
      gap: 10,
      children: [
        if (l.isEmpty) const Empty('Nothing new', 'Booking updates and messages show here.', icon: Ph.bell),
        for (final n in l)
          Box(
            color: n['read'] == true ? C.fill : C.warm,
            onTap: n['link'] == null ? null : () => context.read.openLink?.call(obj(n['link'])),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Text(n['text'] as String, style: const TextStyle(fontWeight: FontWeight.w700)), Text(capital(ago(DateTime.fromMillisecondsSinceEpoch((n['at'] as num).toInt()))), style: T.muted)]),
          ),
      ],
    ),
  );
}

class HelpPage extends StatelessWidget {
  const HelpPage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.app.me?.settings;
    Widget q(String title, String text) => Material(
      color: C.white,
      child: ExpansionTile(tilePadding: EdgeInsets.zero, shape: const Border(), title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)), childrenPadding: const EdgeInsets.only(bottom: 16), expandedCrossAxisAlignment: CrossAxisAlignment.stretch, iconColor: C.ink, children: [Text(text, style: T.small)]),
    );
    return Screen(
      title: 'How it works',
      children: [
        Lines([
          q('How do I book?', 'Choose where you go, pick a driver who is already going that way, and send a request. The price is locked when one of you accepts.'),
          q('Can the driver ask for more?', 'Only for what is written as extra before you book, like parking. If a driver asks for more, say it when you rate the trip and our team checks it.'),
          q('What is the start code?', 'A 4-digit code shown to the customer. The driver needs it to start the trip, so nobody can start a trip without you in the car.'),
          q('What if I cancel?', 'Cancelling is free until ${plural(s?.freeCancelHours ?? 2, 'hour')} before pickup. After that a fee of ${rupees(s?.cancelFee ?? 0)} applies.'),
          q('How do I stay safe?', 'Check the car number before you sit. Share your live trip with family. In danger, tap Emergency and call 112.'),
          q('How do drivers pay DirektCab?', 'Drivers pay ${rupees(s?.planPrice ?? 299)} for ${s?.planDays ?? 30} days. DirektCab takes no commission from any trip.'),
        ]),
      ],
    );
  }
}

class LegalPage extends StatelessWidget {
  const LegalPage({super.key});
  @override
  Widget build(BuildContext context) => Screen(
    title: 'Terms and privacy',
    children: [
      const Text('How DirektCab works', style: T.title),
      const Text('DirektCab connects customers with independent drivers. The driver provides the ride. Before you book, you see the fare and what it covers.'),
      const Text('Your data', style: T.title),
      const Text('We store your mobile number, name, trips and messages to run the service. Maps, roads and part of the CNG pumps use data by OpenStreetMap contributors. Driver documents, with a masked Aadhaar card, are used only for checking and are never shown to customers. A driver is located only during a booking. A customer is located only after saying yes, in the last 3 hours before pickup. Only the latest position is stored.'),
      const Text('After a ride is booked, each side can call the other. DirektCab decides if a customer sees the driver\'s own number or the number of our team.'),
      const Text('You can delete your account in Account. This removes your number, name, documents and messages.'),
      Lines([
        for (final (t, p) in const [('Full terms', 'terms'), ('Full privacy policy', 'privacy')]) Line(Ph.open, t, () => openUri(context, Uri.parse('${Config.apiUrl}/$p'), 'The page could not open. Check your internet.')),
        Line(Ph.doc, 'Open source licences', () => showLicensePage(context: context, applicationName: 'DirektCab')),
      ]),
    ],
  );
}
