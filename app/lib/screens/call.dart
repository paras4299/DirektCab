import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../calls.dart';
import '../ui.dart';

export '../calls.dart' show CallStage;

String callTime(int s) => '${s ~/ 3600 > 0 ? '${s ~/ 3600}:' : ''}${s ~/ 3600 > 0 ? '${s ~/ 60 % 60}'.padLeft(2, '0') : s ~/ 60}:${'${s % 60}'.padLeft(2, '0')}';

/// Counts the seconds of a call without redrawing the page around it.
class _Clock extends StatefulWidget {
  const _Clock(this.since, this.style);
  final DateTime since;
  final TextStyle style;
  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  late final Timer _t = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  @override
  void initState() {
    super.initState();
    _t.isActive;
  }

  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(callTime(DateTime.now().difference(widget.since).inSeconds.clamp(0, 359999)), style: widget.style.copyWith(fontFeatures: const [FontFeature.tabularFigures()]));
}

/// A strip above the app while a call goes on in the background.
class CallBar extends StatelessWidget {
  const CallBar(this.app, {super.key, required this.child});
  final AppState app;
  final Widget child;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app.calls,
    child: child,
    builder: (context, child) {
      final c = app.calls, on = c.busy && !c.open, m = MediaQuery.of(context);
      // Pages hide everything painted before them from screen readers, so the strip is painted last.
      return Column(
        verticalDirection: VerticalDirection.up,
        children: [
          // The key keeps the pages below alive when the strip comes and goes.
          Expanded(key: const ValueKey('app'), child: MediaQuery(data: on ? m.removePadding(removeTop: true) : m, child: child!)),
          if (on)
            Semantics(
              button: true,
              label: 'Return to the call with ${c.name}',
              excludeSemantics: true,
              onTap: () => c.show(true),
              child: Material(
                color: C.yellow,
                child: InkWell(
                  onTap: () => c.show(true),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(18, m.padding.top + 8, 18, 6),
                    child: Row(
                      children: [
                        const Icon(PhF.phone, size: 20),
                        const Gap(10),
                        Expanded(child: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.strong)),
                        c.since != null && !c.weak ? _Clock(c.since!, T.strong) : Text(c.weak ? 'Weak network' : 'Calling', style: T.strong),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class CallScreen extends StatelessWidget {
  const CallScreen(this.app, {super.key});
  final AppState app;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app.calls,
    builder: (context, _) {
      final c = app.calls;
      if (!c.open || c.stage == CallStage.idle) return const SizedBox();
      final incoming = c.stage == CallStage.incoming, over = c.stage == CallStage.over;
      final status = switch (c.stage) {
        CallStage.calling => c.rang ? 'Ringing' : 'Calling',
        CallStage.incoming => 'Is calling you',
        CallStage.connecting => 'Connecting',
        CallStage.active => c.weak ? 'Weak network, connecting again' : '',
        _ => c.note,
      };
      const big = TextStyle(fontSize: 19, height: 1.35, fontWeight: FontWeight.w600, color: C.ink);
      return Positioned.fill(
        child: BlockSemantics(
          child: Material(
            color: C.yellow,
            child: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  SizedBox(
                    height: 56,
                    child: Row(
                      children: [
                        const Gap(8),
                        if (!incoming) Semantics(button: true, excludeSemantics: true, onTap: over ? c.dismiss : () => c.show(false), label: over ? 'Close' : 'Back to the app', child: IconButton(icon: Icon(over ? Ph.close : Ph.down, size: 26), onPressed: over ? c.dismiss : () => c.show(false))),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(horizontal: 28),
                        child: Column(
                          children: [
                            Container(decoration: const BoxDecoration(shape: BoxShape.circle, color: C.ink), padding: const EdgeInsets.all(4), child: Face(name: c.name, photo: c.photo, size: 132)),
                            const Gap(24),
                            Text(c.name, textAlign: TextAlign.center, style: T.hero),
                            if (c.about.isNotEmpty) Text(c.about, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, color: C.ink)),
                            const Gap(16),
                            Semantics(liveRegion: true, child: status.isEmpty && c.since != null ? _Clock(c.since!, big.copyWith(fontSize: 26, fontWeight: FontWeight.w800)) : Text(status, textAlign: TextAlign.center, style: big)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (app.backend.preview && !over) const Padding(padding: EdgeInsets.fromLTRB(28, 0, 28, 14), child: Text('This preview has no sound', style: TextStyle(fontSize: 15, color: C.ink))),
                  Container(
                    width: double.infinity,
                    decoration: const BoxDecoration(color: C.ink, borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
                    padding: EdgeInsets.fromLTRB(24, 28, 24, 24 + MediaQuery.paddingOf(context).bottom),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: incoming
                          ? [_Round(PhF.hang, 'Decline', c.hangUp, color: const Color(0xFFE5352B)), _Round(PhF.phone, 'Answer', c.accept, color: const Color(0xFF1E9E57))]
                          : [
                              _Round(c.muted ? PhF.micOff : PhF.mic, c.muted ? 'Unmute' : 'Mute', over ? null : c.toggleMute, on: c.muted),
                              if (!kIsWeb) _Round(PhF.speaker, 'Speaker', over ? null : c.toggleSpeaker, on: c.speaker),
                              _Round(over ? Ph.close : PhF.hang, over ? 'Close' : 'End', c.hangUp, color: over ? const Color(0xFF333333) : const Color(0xFFE5352B)),
                            ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _Round extends StatelessWidget {
  const _Round(this.icon, this.label, this.onTap, {this.color, this.on = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? color;
  final bool on;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    toggled: color == null ? on : null,
    label: label == 'Unmute' ? 'Mute' : label,
    excludeSemantics: true,
    onTap: onTap,
    child: Opacity(
      opacity: onTap == null ? .35 : 1,
      child: SizedBox(
        width: 92,
        child: Column(
          children: [
            Material(color: color ?? (on ? C.white : const Color(0xFF2B2B2B)), shape: const CircleBorder(), child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: SizedBox.square(dimension: 72, child: Icon(icon, size: 31, color: on && color == null ? C.ink : C.white)))),
            const Gap(10),
            Text(label, style: const TextStyle(color: C.white, fontSize: 15, height: 1.2, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    ),
  );
}

class CallsPage extends StatelessWidget {
  const CallsPage({super.key});
  @override
  Widget build(BuildContext context) => Load<List<Json>>(
    title: 'Calls',
    get: () async => listOf(await context.read.backend.call('call.list'), (j) => j),
    build: (context, l, again) => Screen(
      title: 'Calls',
      onRefresh: again,
      children: [
        if (l.isEmpty) const Empty('No calls yet', 'Call a driver from a trip or a chat. Calls inside the app are free and keep your number private.', icon: Ph.phone),
        Lines([
          for (final x in l)
            Builder(
              builder: (context) {
                final p = obj(x['peer']), incoming = x['incoming'] == true, answered = x['seconds'] != null, missed = incoming && !answered && x['status'] != 'declined';
                return Line(
                  missed ? Ph.callMissed : incoming ? Ph.callIn : Ph.callOut,
                  p['name'] as String,
                  () => context.read.calls.start({'callId': x['id']}, name: p['name'] as String, photo: p['photo'] as String?),
                  text: '${missed ? 'Missed' : answered ? callTime((x['seconds'] as num).toInt()) : incoming ? 'Declined' : 'No answer'}, ${dayTime(DateTime.fromMillisecondsSinceEpoch((x['at'] as num).toInt()))}',
                  end: const Icon(Ph.phone, size: 22),
                );
              },
            ),
        ]),
      ],
    ),
  );
}
