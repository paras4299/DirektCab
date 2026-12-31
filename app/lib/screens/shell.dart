import 'package:material_ui/material_ui.dart';

import '../ui.dart';

class TabItem {
  const TabItem(this.label, this.icon, this.on, this.page, {this.badge = 0});
  final String label;
  final IconData icon, on;
  final Widget page;
  final int badge;
}

/// Bottom tabs. A page is built the first time it is opened and then kept.
class TabShell extends StatefulWidget {
  const TabShell({super.key, required this.tab, required this.items});
  final ValueNotifier<int> tab;
  final List<TabItem> items;
  @override
  State<TabShell> createState() => _TabShellState();
}

class _TabShellState extends State<TabShell> {
  final _seen = <int>{};
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: widget.tab,
    builder: (context, i, _) {
      _seen.add(i);
      return AskClose(
        onBack: i == 0 ? null : () => widget.tab.value = 0,
        child: Scaffold(
          body: IndexedStack(index: i, children: [for (final (n, t) in widget.items.indexed) _seen.contains(n) ? _Fade(on: n == i, child: t.page) : const SizedBox()]),
          bottomNavigationBar: DecoratedBox(
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: C.line))),
            child: NavigationBar(
              selectedIndex: i,
              onDestinationSelected: (n) => widget.tab.value = n,
              destinations: [
                for (final t in widget.items)
                  NavigationDestination(
                    icon: Badge(isLabelVisible: t.badge > 0, backgroundColor: C.bad, label: Text('${t.badge}'), child: Icon(t.icon, size: 26, color: C.muted)),
                    selectedIcon: Badge(isLabelVisible: t.badge > 0, backgroundColor: C.bad, label: Text('${t.badge}'), child: Icon(t.on, size: 26, color: C.ink)),
                    label: t.label,
                    tooltip: t.badge > 0 ? '${t.label}, ${t.badge} waiting' : t.label,
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// A tab comes in softly instead of jumping.
class _Fade extends StatelessWidget {
  const _Fade({required this.on, required this.child});
  final bool on;
  final Widget child;
  @override
  Widget build(BuildContext context) => AnimatedOpacity(opacity: on ? 1 : 0, duration: MediaQuery.disableAnimationsOf(context) || !on ? Duration.zero : const Duration(milliseconds: 180), curve: Curves.easeOut, child: child);
}
