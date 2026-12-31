import 'package:material_ui/material_ui.dart';

import '../ui.dart';

class ChatPage extends StatefulWidget {
  const ChatPage({super.key, required this.tripId, this.customerId});
  final String tripId;
  final String? customerId;
  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _text = TextEditingController();
  bool _sending = false;
  Json get _q => {'tripId': widget.tripId, 'customerId': ?widget.customerId};

  Future<void> _send(String text, Future<void> Function() again) async {
    if (text.trim().isEmpty || _sending) return;
    _sending = true;
    final app = context.read;
    final ok = await context.attempt(() => app.backend.call('chat.send', {..._q, 'text': text}));
    _sending = false;
    if (!ok) return;
    if (text == _text.text) _text.clear();
    await again();
  }

  @override
  Widget build(BuildContext context) => Load<Json>(
    title: 'Chat',
    get: () async => obj(await context.read.backend.call('chat', _q)),
    build: (context, d, again) {
      final other = obj(d['other']), trip = obj(d['trip']), otherName = (other['name'] as String?)?.isNotEmpty == true ? other['name'] as String : 'Customer';
      final list = listOf(d['list'], (m) => m).reversed.toList();
      final quick = context.app.role == Role.driver ? const ['I am on the way', 'How many bags?', 'I have reached'] : const ['Can you pick me up here?', 'How many bags are allowed?', 'I am ready'];
      return Scaffold(
        appBar: bar(
          otherName,
          sub: '${(trip['from'] as String).split(',').first} to ${(trip['to'] as String).split(',').first}, ${dayTime(DateTime.fromMillisecondsSinceEpoch((trip['leave'] as num).toInt()))}',
          actions: [RoundBtn(Ph.phone, 'Call $otherName', () => context.read.calls.start(other['driverId'] != null ? {'driverId': other['driverId']} : {'customerId': other['id']}, name: otherName))],
        ),
        body: list.isEmpty
            ? const Empty('Say hello', 'Ask about pickup, bags or timing. Never share codes or card details here.', icon: Ph.chat)
            : ListView.builder(reverse: true, padding: const EdgeInsets.all(18), itemCount: list.length, itemBuilder: (_, i) => _Bubble(list[i])),
        bottomNavigationBar: Footer([
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [for (final q in quick) Padding(padding: const EdgeInsets.only(right: 8), child: ActionChip(label: Text(q, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15, height: 1.2, color: C.ink)), backgroundColor: C.fill, side: BorderSide.none, shape: const StadiumBorder(), onPressed: () => _send(q, again)))],
            ),
          ),
          Row(
            children: [
              Expanded(child: TextField(controller: _text, maxLength: 500, minLines: 1, maxLines: 4, textCapitalization: TextCapitalization.sentences, textInputAction: TextInputAction.send, onSubmitted: (v) => _send(v, again), decoration: const InputDecoration(hintText: 'Type a message', counterText: ''))),
              const SizedBox(width: 10),
              RoundBtn(Ph.send, 'Send', () => _send(_text.text, again), color: C.yellow),
            ],
          ),
        ]),
      );
    },
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.m);
  final Json m;
  @override
  Widget build(BuildContext context) {
    final me = m['me'] == true, color = me ? Colors.white : C.ink;
    return Align(
      alignment: me ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .76),
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
        decoration: BoxDecoration(color: me ? C.ink : C.fill, borderRadius: BorderRadius.circular(16)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [Text(m['text'] as String, style: TextStyle(color: color)), Text(clock(DateTime.fromMillisecondsSinceEpoch((m['at'] as num).toInt())), style: TextStyle(color: color.withValues(alpha: .75), fontSize: 13))],
        ),
      ),
    );
  }
}
