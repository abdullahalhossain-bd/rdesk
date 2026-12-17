import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'app_state.dart';
import 'protocol.dart';
import 'ui/files.dart';
import 'ui/home.dart';
import 'ui/active_session.dart';
import 'ui/other.dart';

ThemeData _rdeskTheme(Brightness brightness) {
  const accent = Color(0xFF55D6A5);
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: brightness,
    surface: dark ? const Color(0xFF101817) : const Color(0xFFF5F8F7),
  );
  final outline = dark ? const Color(0xFF293633) : const Color(0xFFDCE6E2);
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: dark ? const Color(0xFF0A1110) : const Color(0xFFF3F7F5),
    appBarTheme: AppBarTheme(
      backgroundColor: dark ? const Color(0xFF0A1110) : const Color(0xFFF3F7F5),
      foregroundColor: scheme.onSurface,
      elevation: 0,
      centerTitle: false,
      surfaceTintColor: Colors.transparent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? const Color(0xFF17221F) : const Color(0xFFEDF3F0),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(15), borderSide: BorderSide(color: outline)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(15), borderSide: BorderSide(color: outline)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(15), borderSide: const BorderSide(color: accent, width: 1.5)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 50),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        side: BorderSide(color: outline),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 72,
      backgroundColor: dark ? const Color(0xFF101817) : Colors.white,
      indicatorColor: accent.withValues(alpha: dark ? .16 : .13),
      labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
        fontSize: 11,
        fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
      )),
      iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
        size: 22,
        color: states.contains(WidgetState.selected) ? accent : scheme.onSurfaceVariant,
      )),
    ),
    dividerTheme: DividerThemeData(color: outline, thickness: 1, space: 1),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}


Future<void> main() async {
  AppState? state;
  await runZonedGuarded<Future<void>>(() async {
    WidgetsFlutterBinding.ensureInitialized();
    state = AppState();
    final appState = state!;

    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      unawaited(appState.recordCrash(
        details.exception,
        details.stack ?? StackTrace.current,
        source: 'Flutter framework',
      ));
    };

    ui.PlatformDispatcher.instance.onError = (error, stack) {
      unawaited(appState.recordCrash(error, stack, source: 'Platform dispatcher'));
      return true;
    };

    await appState.init();
    runApp(RdeskApp(state: appState));
  }, (error, stack) {
    final current = state;
    if (current != null) {
      unawaited(current.recordCrash(error, stack, source: 'Uncaught async zone'));
    }
  });
}

class RdeskApp extends StatelessWidget {
  const RdeskApp({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'RDesk',
        navigatorKey: state.navKey,
        theme: _rdeskTheme(Brightness.light),
        darkTheme: _rdeskTheme(Brightness.dark),
        themeMode: ThemeMode.dark,
        builder: (context, child) => Stack(children: [child!, Overlays(state: state)]),
        routes: {'/active': (_) => ActiveSessionPage(state: state)},
      home: Shell(state: state),
      );
}

class Shell extends StatefulWidget {
  const Shell({super.key, required this.state});
  final AppState state;
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int _i = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.state.notices.listen((n) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(n)));
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) widget.state.refreshAccessibility();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final pages = [
      HomePage(state: s),
      ActiveSessionPage(state: s),
      const FilesPage(),
      RecentsPage(state: s),
      SecurityPage(state: s),
      SettingsPage(state: s),
    ];
    return ListenableBuilder(
      listenable: s,
      builder: (_, __) => Scaffold(
        body: SafeArea(child: LayoutBuilder(builder: (context, constraints) {
        final wide = constraints.maxWidth >= 760;
        final page = AnimatedSwitcher(duration: const Duration(milliseconds: 220), child: KeyedSubtree(key: ValueKey(_i), child: pages[_i]));
        if (!wide) return page;
        return Row(children: [
          NavigationRail(selectedIndex: _i, onDestinationSelected: (i) => setState(() => _i = i), labelType: NavigationRailLabelType.all,
            leading: const Padding(padding: EdgeInsets.symmetric(vertical: 18), child: Icon(Icons.desktop_windows_rounded, color: Color(0xFF55D6A5), size: 28)),
            destinations: const [
              NavigationRailDestination(icon: Icon(Icons.dashboard_outlined), selectedIcon: Icon(Icons.dashboard_rounded), label: Text('Home')),
              NavigationRailDestination(icon: Icon(Icons.monitor_heart_outlined), selectedIcon: Icon(Icons.monitor_heart_rounded), label: Text('Session')),
              NavigationRailDestination(icon: Icon(Icons.folder_outlined), selectedIcon: Icon(Icons.folder_rounded), label: Text('Files')),
              NavigationRailDestination(icon: Icon(Icons.history_rounded), label: Text('Recent')),
              NavigationRailDestination(icon: Icon(Icons.shield_outlined), selectedIcon: Icon(Icons.shield_rounded), label: Text('Security')),
              NavigationRailDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: Text('Settings')),
            ]),
          const VerticalDivider(width: 1),
          Expanded(child: page),
        ]);
      })),
      bottomNavigationBar: MediaQuery.sizeOf(context).width >= 760 ? null : NavigationBar(
        selectedIndex: _i,
        onDestinationSelected: (i) => setState(() => _i = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.dashboard_outlined), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.monitor_heart_outlined), label: 'Session'),
          NavigationDestination(icon: Icon(Icons.folder_outlined), label: 'Files'),
          NavigationDestination(icon: Icon(Icons.history_rounded), label: 'Recent'),
          NavigationDestination(icon: Icon(Icons.shield_outlined), label: 'Security'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'Settings'),
        ],
      ),
      ),
    );
  }
}

/// Full-screen prompts that must be visible on every tab: incoming connection + pairing SAS.
class Overlays extends StatelessWidget {
  const Overlays({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: state,
        builder: (_, __) {
          final r = state.incoming, p = state.pairPrompt;
          if (r == null && p == null) return const SizedBox.shrink();
          return Positioned.fill(
            child: Material(
              color: Colors.black54,
              child: Center(
                child: Card(
                  margin: const EdgeInsets.all(24),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: r != null ? IncomingCard(state: state, req: r) : PairCard(state: state, p: p!),
                  ),
                ),
              ),
            ),
          );
        },
      );
}

class PairCard extends StatelessWidget {
  const PairCard({super.key, required this.state, required this.p});
  final AppState state;
  final PairPrompt p;
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Pair with ${formatId(p.peerId)}?', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        const Text('Both screens must show the same number:'),
        Text(p.sas, style: const TextStyle(fontSize: 40, letterSpacing: 6, fontWeight: FontWeight.bold)),
        const Text('If the numbers differ, tap "Different" - someone may be intercepting.',
            textAlign: TextAlign.center),
        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(onPressed: () => state.answerPair(false), child: const Text('Different')),
          FilledButton(onPressed: () => state.answerPair(true), child: const Text('Same')),
        ]),
      ]);
}

class IncomingCard extends StatefulWidget {
  const IncomingCard({super.key, required this.state, required this.req});
  final AppState state;
  final IncomingRequest req;
  @override
  State<IncomingCard> createState() => _IncomingCardState();
}

class _IncomingCardState extends State<IncomingCard> {
  late final Set<String> _caps = {
    for (final cap in widget.req.caps)
      if (!(widget.req.caps.contains('camera') && (cap == 'view' || cap == 'control'))) cap,
  };
  late bool _rememberCamera = widget.state.hasCameraConsent(widget.req.fromId, widget.req.fromPub);
  static const _label = {
    'view': 'See my screen',
    'control': 'Control my device',
    'files': 'Transfer files',
    'clipboard': 'Share clipboard',
    'camera': 'Live camera view (screen sharing will be off)',
  };

  @override
  Widget build(BuildContext context) {
    final r = widget.req;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Incoming connection', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      Text('Device ${formatId(r.fromId)}', style: const TextStyle(fontSize: 18)),
      Text(r.trusted ? 'Paired device' : 'Not paired - only accept if you know this device',
          style: TextStyle(color: r.trusted ? Colors.green : Colors.orange)),
      if (r.caps.contains('control') && !widget.state.accessibilityOn)
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text('Remote control needs the RDesk Accessibility service (Security tab). '
              'Without it the viewer can only watch.'),
        ),
      const SizedBox(height: 8),
      if (r.caps.contains('camera'))
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text('Camera use remains visible on this device through Android privacy indicators and the RDesk active-session status. You can stop it at any time.'),
        ),
      for (final c in r.caps)
        CheckboxListTile(
          dense: true,
          value: _caps.contains(c),
          title: Text(_label[c] ?? c),
          onChanged: (v) => setState(() {
            if (v == true) {
              _caps.add(c);
              if (c == 'camera') {
                _caps.remove('view');
                _caps.remove('control');
              }
              if (c == 'view' || c == 'control') _caps.remove('camera');
            } else {
              _caps.remove(c);
            }
          }),
        ),
      if (r.caps.contains('camera') && r.trusted)
        CheckboxListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          value: _rememberCamera,
          title: const Text('Remember camera permission for this paired device'),
          subtitle: const Text('Future camera requests still require tapping Accept. You can revoke this anytime in Security.'),
          onChanged: (v) => setState(() => _rememberCamera = v ?? false),
        ),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        TextButton(onPressed: widget.state.rejectIncoming, child: const Text('Reject')),
        FilledButton(
            onPressed: _caps.isEmpty ? null : () => widget.state.acceptIncoming(_caps.toList(), rememberCamera: _rememberCamera),
            child: const Text('Accept')),
      ]),
    ]);
  }
}
