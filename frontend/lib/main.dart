import 'package:flutter/material.dart';

import 'api.dart';
import 'screens/demo_lab.dart';
import 'screens/leak_log.dart';
import 'screens/login.dart';
import 'screens/overview.dart';
import 'theme.dart';

void main() => runApp(const MyApp());

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  final Network _network = Network();
  final _navigator = GlobalKey<NavigatorState>();
  bool _signedIn = false;

  @override
  void initState() {
    super.initState();
    _network.addListener(_onChange);
  }

  /// Switches between the login page and the dashboard.
  void _onChange() {
    if (_network.signedIn == _signedIn) return;
    // Close any open zone page before showing the login page.
    if (!_network.signedIn) {
      _navigator.currentState?.popUntil((route) => route.isFirst);
    }
    setState(() => _signedIn = _network.signedIn);
  }

  @override
  void dispose() {
    _network.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'LeakWatch',
        debugShowCheckedModeBanner: false,
        theme: appTheme,
        navigatorKey: _navigator,
        home: _signedIn ? HomeShell(_network) : LoginScreen(_network),
      );
}

class HomeShell extends StatefulWidget {
  const HomeShell(this.network, {super.key});
  final Network network;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  Network get _network => widget.network;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _network.addListener(_alert);
    _network.start();
  }

  Set<String>? _known; // confirmed leaks already announced

  /// Pops up a message when a new leak is confirmed.
  void _alert() {
    final state = _network.state;
    if (state == null || !mounted) return;
    final confirmed = {
      for (final e in state.events)
        if (e.confirmedAt != null)
          '${e.segment}|${e.detectedAt}': e
    };
    final known = _known;
    _known = {...?known, ...confirmed.keys};
    if (known == null) return; // first load: nothing is "new"
    for (final entry in confirmed.entries) {
      if (known.contains(entry.key)) continue;
      final e = entry.value;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: red,
        showCloseIcon: true,
        closeIconColor: Colors.white,
        content: Text('Leak detected in zone ${e.segment}',
            style: const TextStyle(color: Colors.white)),
        action: SnackBarAction(
          label: 'VIEW',
          textColor: Colors.white,
          onPressed: () => openSegment(context, _network,
              state.segments.indexWhere((s) => s.name == e.segment)),
        ),
      ));
    }
  }

  @override
  void dispose() {
    _network.removeListener(_alert);
    _network.stop();
    super.dispose();
  }

  Widget _body() {
    if (_network.state == null) {
      return const Center(child: Text('Waiting for the Python backend...'));
    }
    return switch (_page) {
      1 => LeakLogScreen(_network),
      2 when _network.canRepair => DemoLabScreen(_network),
      _ => OverviewScreen(_network),
    };
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _network,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          backgroundColor: background,
          title: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.water_drop_rounded, color: accent, size: 21),
            const SizedBox(width: 9),
            const Text('LEAKWATCH', style: TextStyle(
              fontSize: 13, fontWeight: FontWeight.w900, letterSpacing: 1.8)),
            const SizedBox(width: 13),
            Container(width: 1, height: 18, color: outline),
            const SizedBox(width: 13),
            Text(_network.offline ? 'OFFLINE' : 'NETWORK CONSOLE',
              style: const TextStyle(color: muted, fontSize: 9, letterSpacing: 1.2)),
          ]),
          actions: [
            if (MediaQuery.sizeOf(context).width > 520)
              Center(child: Text('${_network.userName}  ·  ${_network.role.toUpperCase()}',
                style: const TextStyle(color: muted, fontSize: 11))),
            IconButton(
              tooltip: 'Sign out',
              icon: const Icon(Icons.logout, size: 19),
              onPressed: _network.logout,
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: _body(),
        bottomNavigationBar: NavigationBar(
          backgroundColor: surface,
          indicatorColor: accent.withAlpha(25),
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          selectedIndex: _page,
          onDestinationSelected: (i) => setState(() => _page = i),
          destinations: [
            const NavigationDestination(
                icon: Icon(Icons.dashboard), label: 'Overview'),
            const NavigationDestination(
                icon: Icon(Icons.history), label: 'Leak log'),
            if (_network.canRepair)
              const NavigationDestination(
                  icon: Icon(Icons.science), label: 'Demo lab'),
          ],
        ),
      ),
    );
  }
}
