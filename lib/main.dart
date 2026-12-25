import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'app_state.dart';
import 'app_update_gate.dart';
import 'protocol.dart';
import 'push_service.dart';
import 'ui/files.dart';
import 'ui/home.dart';
import 'ui/active_session.dart';
import 'ui/devices.dart';
import 'ui/more.dart';
import 'ui/onboarding.dart';
import 'ui/rdesk_ui.dart';

ThemeData _rdeskTheme(Brightness brightness) {
  const mint = RDeskTokens.accent;
  const ink = Color(0xFF07140F);
  final dark = brightness == Brightness.dark;
  final base = ThemeData(brightness: brightness, useMaterial3: true);
  final seeded = ColorScheme.fromSeed(
    seedColor: mint,
    brightness: brightness,
    surface: dark ? const Color(0xFF121B19) : const Color(0xFFFFFFFF),
  );
  final scheme = seeded.copyWith(
    primary: dark ? mint : const Color(0xFF176B4F),
    onPrimary: dark ? ink : Colors.white,
    secondary: dark ? const Color(0xFF9BBEB0) : const Color(0xFF426C5C),
    onSecondary: dark ? ink : Colors.white,
    surface: dark ? const Color(0xFF121B19) : const Color(0xFFFFFFFF),
    onSurface: dark ? const Color(0xFFF1F6F3) : const Color(0xFF17211D),
    onSurfaceVariant: dark ? const Color(0xFFAFBDB6) : const Color(0xFF53635B),
    outline: dark ? const Color(0xFF35443D) : const Color(0xFFC8D4CD),
    outlineVariant: dark ? const Color(0xFF2A3933) : const Color(0xFFDFE7E2),
    error: dark ? const Color(0xFFE17878) : const Color(0xFFB4232F),
    primaryContainer: dark ? const Color(0xFF173B2F) : const Color(0xFFDDF5E9),
    onPrimaryContainer:
        dark ? const Color(0xFFC7F7E2) : const Color(0xFF0C402C),
    surfaceContainerLowest:
        dark ? const Color(0xFF0D1412) : const Color(0xFFFFFFFF),
    surfaceContainerLow:
        dark ? const Color(0xFF121B19) : const Color(0xFFF7FAF8),
    surfaceContainer: dark ? const Color(0xFF17211E) : const Color(0xFFEFF4F1),
    surfaceContainerHigh:
        dark ? const Color(0xFF1D2924) : const Color(0xFFE7EFEB),
    surfaceContainerHighest:
        dark ? const Color(0xFF26332D) : const Color(0xFFDFE8E3),
  );
  final outline = scheme.outlineVariant;
  final textTheme = base.textTheme
      .apply(
        bodyColor: scheme.onSurface,
        displayColor: scheme.onSurface,
        fontFamily: 'Roboto',
      )
      .copyWith(
        displayLarge: base.textTheme.displayLarge
            ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -1.5),
        headlineLarge: base.textTheme.headlineLarge
            ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -1.1),
        headlineMedium: base.textTheme.headlineMedium
            ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -.8),
        headlineSmall: base.textTheme.headlineSmall
            ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -.6),
        titleLarge: base.textTheme.titleLarge
            ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -.25),
        titleMedium:
            base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        bodyLarge: base.textTheme.bodyLarge?.copyWith(height: 1.45),
        bodyMedium: base.textTheme.bodyMedium?.copyWith(height: 1.45),
        labelLarge:
            base.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
      );

  return base.copyWith(
    colorScheme: scheme,
    textTheme: textTheme,
    scaffoldBackgroundColor:
        dark ? RDeskTokens.background : const Color(0xFFF3F7F5),
    canvasColor: dark ? RDeskTokens.background : const Color(0xFFF3F7F5),
    visualDensity: VisualDensity.standard,
    appBarTheme: AppBarTheme(
      backgroundColor: dark ? RDeskTokens.background : const Color(0xFFF3F7F5),
      foregroundColor: scheme.onSurface,
      elevation: 0,
      centerTitle: false,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: textTheme.titleLarge,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHigh,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      labelStyle: TextStyle(color: scheme.onSurfaceVariant),
      hintStyle:
          TextStyle(color: scheme.onSurfaceVariant.withValues(alpha: .82)),
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: outline)),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: outline)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.primary, width: 1.6)),
      errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.error)),
      focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.error, width: 1.6)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 12),
        side: BorderSide(color: outline),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: scheme.onSurfaceVariant,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 72,
      backgroundColor: scheme.surface,
      indicatorColor: scheme.primary.withValues(alpha: dark ? .17 : .13),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: states.contains(WidgetState.selected)
                ? scheme.primary
                : scheme.onSurfaceVariant,
          )),
      iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
            size: 22,
            color: states.contains(WidgetState.selected)
                ? scheme.primary
                : scheme.onSurfaceVariant,
          )),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: scheme.surface,
      indicatorColor: scheme.primary.withValues(alpha: dark ? .17 : .13),
      minWidth: 80,
      groupAlignment: -.82,
      selectedIconTheme: IconThemeData(color: scheme.primary, size: 23),
      unselectedIconTheme:
          IconThemeData(color: scheme.onSurfaceVariant, size: 22),
      selectedLabelTextStyle: TextStyle(
          color: scheme.primary, fontSize: 11, fontWeight: FontWeight.w700),
      unselectedLabelTextStyle: TextStyle(
          color: scheme.onSurfaceVariant,
          fontSize: 11,
          fontWeight: FontWeight.w500),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: scheme.onSurfaceVariant,
      textColor: scheme.onSurface,
      minVerticalPadding: 8,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    dividerTheme: DividerThemeData(color: outline, thickness: 1, space: 1),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: scheme.surfaceContainerHigh,
      contentTextStyle:
          TextStyle(color: scheme.onSurface, fontWeight: FontWeight.w500),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainer,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titleTextStyle: textTheme.titleLarge,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainer,
      modalBackgroundColor: scheme.surfaceContainer,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    ),
  );
}

Future<void> main() async {
  AppState? state;
  await runZonedGuarded<Future<void>>(() async {
    WidgetsFlutterBinding.ensureInitialized();
    PushService.registerBackgroundHandler();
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
      unawaited(
          appState.recordCrash(error, stack, source: 'Platform dispatcher'));
      return true;
    };

    runApp(RDeskBoot(state: appState));
  }, (error, stack) {
    final current = state;
    if (current != null) {
      unawaited(
          current.recordCrash(error, stack, source: 'Uncaught async zone'));
    }
  });
}

class RDeskBoot extends StatefulWidget {
  const RDeskBoot({super.key, required this.state});

  final AppState state;

  @override
  State<RDeskBoot> createState() => _RDeskBootState();
}

class _RDeskBootState extends State<RDeskBoot> with WidgetsBindingObserver {
  Object? _startupError;
  AppUpdateInfo? _blockedUpdate;
  bool _checkingUpdate = false;
  bool _initialized = false;
  bool _showTutorial = false;
  bool _permissionsQueued = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_initialize());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_checkVersionGate());
    }
  }

  Future<bool> _checkVersionGate() async {
    if (_checkingUpdate) return _blockedUpdate != null;
    if (mounted) {
      setState(() => _checkingUpdate = true);
    }
    try {
      final info = await AppUpdateGate.check();
      if (!mounted) return false;
      if (info != null && info.isBlocked) {
        setState(() {
          _blockedUpdate = info;
          _checkingUpdate = false;
        });
        unawaited(widget.state.disconnect());
        return true;
      }
      setState(() {
        _blockedUpdate = null;
        _checkingUpdate = false;
      });
      return false;
    } catch (_) {
      if (mounted) setState(() => _checkingUpdate = false);
      return false;
    }
  }

  void _queueInitialPermissions() {
    if (_permissionsQueued) return;
    _permissionsQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(
        Future<void>.delayed(const Duration(milliseconds: 500)).then(
          (_) => widget.state.requestInitialPermissionsOnce(),
        ),
      );
    });
  }

  Future<void> _initialize() async {
    try {
      final results = await Future.wait<dynamic>([
        AppUpdateGate.check(),
        Future<void>.delayed(const Duration(milliseconds: 650)),
      ]);
      if (!mounted) return;
      final updateInfo = results[0] as AppUpdateInfo?;
      if (updateInfo != null && updateInfo.isBlocked) {
        setState(() => _blockedUpdate = updateInfo);
        return;
      }
      await widget.state.init().timeout(const Duration(seconds: 60));
      if (!mounted) return;
      final needsTutorial = !widget.state.onboardingDone;
      setState(() {
        _initialized = true;
        _showTutorial = needsTutorial;
      });
      if (!needsTutorial) {
        _queueInitialPermissions();
      }
    } catch (error, stack) {
      unawaited(widget.state.recordCrash(
        error,
        stack,
        source: 'Startup initialization',
      ));
      if (!mounted) return;
      setState(() => _startupError = error);
    }
  }

  void _finishTutorial() {
    unawaited(widget.state.completeOnboarding());
    if (!mounted) return;
    setState(() => _showTutorial = false);
    _queueInitialPermissions();
  }

  @override
  Widget build(BuildContext context) {
    if (_blockedUpdate != null) {
      final theme = _rdeskTheme(Brightness.dark);
      return MaterialApp(
        title: 'RDesk',
        theme: theme,
        darkTheme: theme,
        themeMode: ThemeMode.dark,
        home: RDeskForceUpdateScreen(
          info: _blockedUpdate!,
          checking: _checkingUpdate,
          onRetry: () async {
            final stillBlocked = await _checkVersionGate();
            if (!stillBlocked && !_initialized && mounted) {
              unawaited(_initialize());
            }
          },
        ),
      );
    }
    if (_startupError != null) {
      return RDeskStartupFailure(error: _startupError.toString());
    }
    if (_initialized && !_showTutorial) {
      return RdeskApp(state: widget.state);
    }

    final theme = _rdeskTheme(Brightness.dark);
    return MaterialApp(
      title: 'RDesk',
      theme: theme,
      darkTheme: theme,
      themeMode: ThemeMode.dark,
      home: _initialized
          ? RDeskTutorialPage(onFinish: _finishTutorial)
          : const RDeskSplashScreen(),
    );
  }
}

class RDeskStartupFailure extends StatelessWidget {
  const RDeskStartupFailure({super.key, required this.error});
  final String error;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'RDesk startup error',
        theme: ThemeData.dark(useMaterial3: true),
        home: Scaffold(
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(Icons.error_outline_rounded, size: 48),
                      const SizedBox(height: 16),
                      Text('RDesk could not finish starting',
                          style: Theme.of(context).textTheme.headlineSmall),
                      const SizedBox(height: 8),
                      const Text(
                        'Your device identity was not changed. Check Android '
                        'storage permissions and reopen the app. The startup '
                        'error is recorded for diagnostics.',
                      ),
                      const SizedBox(height: 16),
                      SelectableText(error),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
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
        builder: (context, child) =>
            Stack(children: [child!, Overlays(state: state)]),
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
  String? _lastNotice;
  StreamSubscription<String>? _noticeSubscription;

  void _showNotice(String n) {
    if (!mounted) return;
    if (n == _lastNotice) return;
    _lastNotice = n;
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(n),
          duration: const Duration(seconds: 3),
        ),
      );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _noticeSubscription = widget.state.notices.listen(_showNotice);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) widget.state.refreshAccessibility();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _noticeSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final pages = [
      HomePage(state: s),
      DevicesPage(state: s),
      ActiveSessionPage(state: s),
      const FilesPage(),
      MorePage(state: s),
    ];

    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final wide = MediaQuery.sizeOf(context).width >= 768;
        final reduceMotion = MediaQuery.of(context).disableAnimations;
        final page = AnimatedSwitcher(
          duration: reduceMotion ? Duration.zero : RDeskTokens.motionStandard,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position:
                  Tween<Offset>(begin: const Offset(0, .012), end: Offset.zero)
                      .animate(animation),
              child: child,
            ),
          ),
          child: KeyedSubtree(key: ValueKey(_i), child: pages[_i]),
        );

        return Scaffold(
          body: SafeArea(
            child: wide
                ? Row(
                    children: [
                      SizedBox(
                        width: 88,
                        child: Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 18),
                              child: Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .primary
                                      .withValues(alpha: .13),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Icon(Icons.desktop_windows_rounded,
                                    color:
                                        Theme.of(context).colorScheme.primary,
                                    size: 23),
                              ),
                            ),
                            Expanded(
                              child: NavigationRail(
                                selectedIndex: _i,
                                onDestinationSelected: (index) =>
                                    setState(() => _i = index),
                                labelType: NavigationRailLabelType.all,
                                destinations: const [
                                  NavigationRailDestination(
                                      icon: Icon(Icons.dashboard_outlined),
                                      selectedIcon:
                                          Icon(Icons.dashboard_rounded),
                                      label: Text('Home')),
                                  NavigationRailDestination(
                                      icon: Icon(Icons.devices_outlined),
                                      selectedIcon: Icon(Icons.devices_rounded),
                                      label: Text('Devices')),
                                  NavigationRailDestination(
                                      icon: Icon(Icons.monitor_heart_outlined),
                                      selectedIcon:
                                          Icon(Icons.monitor_heart_rounded),
                                      label: Text('Session')),
                                  NavigationRailDestination(
                                      icon: Icon(Icons.folder_outlined),
                                      selectedIcon: Icon(Icons.folder_rounded),
                                      label: Text('Files')),
                                  NavigationRailDestination(
                                      icon: Icon(Icons.grid_view_rounded),
                                      selectedIcon:
                                          Icon(Icons.grid_view_rounded),
                                      label: Text('More')),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                        ),
                      ),
                      VerticalDivider(
                          width: 1,
                          color: Theme.of(context).colorScheme.outlineVariant),
                      Expanded(child: page),
                    ],
                  )
                : page,
          ),
          bottomNavigationBar: wide
              ? null
              : NavigationBar(
                  selectedIndex: _i,
                  onDestinationSelected: (index) => setState(() => _i = index),
                  destinations: const [
                    NavigationDestination(
                        icon: Icon(Icons.dashboard_outlined),
                        selectedIcon: Icon(Icons.dashboard_rounded),
                        label: 'Home'),
                    NavigationDestination(
                        icon: Icon(Icons.devices_outlined),
                        selectedIcon: Icon(Icons.devices_rounded),
                        label: 'Devices'),
                    NavigationDestination(
                        icon: Icon(Icons.monitor_heart_outlined),
                        selectedIcon: Icon(Icons.monitor_heart_rounded),
                        label: 'Session'),
                    NavigationDestination(
                        icon: Icon(Icons.folder_outlined),
                        selectedIcon: Icon(Icons.folder_rounded),
                        label: 'Files'),
                    NavigationDestination(
                        icon: Icon(Icons.grid_view_rounded),
                        selectedIcon: Icon(Icons.grid_view_rounded),
                        label: 'More'),
                  ],
                ),
        );
      },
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
          if (r == null && p == null) {
            return const SizedBox.shrink();
          }
          return Stack(
            children: [
              if (r != null || p != null)
                Positioned.fill(
                  child: Material(
                    color: Colors.black54,
                    child: Center(
                      child: Card(
                        margin: const EdgeInsets.all(24),
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: r != null
                              ? IncomingCard(state: state, req: r)
                              : PairCard(state: state, p: p!),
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

class PairCard extends StatelessWidget {
  const PairCard({super.key, required this.state, required this.p});
  final AppState state;
  final PairPrompt p;
  @override
  Widget build(BuildContext context) =>
      Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Pair with ${formatId(p.peerId)}?',
            style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        const Text('Both screens must show the same number:'),
        Text(p.sas,
            style: const TextStyle(
                fontSize: 40, letterSpacing: 6, fontWeight: FontWeight.bold)),
        const Text(
            'If the numbers differ, tap "Different" - someone may be intercepting.',
            textAlign: TextAlign.center),
        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(
              onPressed: () => state.answerPair(false),
              child: const Text('Different')),
          FilledButton(
              onPressed: () => state.answerPair(true),
              child: const Text('Same')),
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
  late final Set<String> _caps = {...widget.req.caps};
  late bool _rememberCamera =
      widget.state.hasCameraConsent(widget.req.fromId, widget.req.fromPub);
  static const _label = {
    'view': 'Screen Watch: see my screen',
    'control': 'Screen Control: touch my phone',
    'files': 'Transfer files',
    'camera': 'Live camera',
    'location': 'My live location',
    'audio': 'Two-way voice',
  };

  @override
  Widget build(BuildContext context) {
    final r = widget.req;
    return SingleChildScrollView(
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
          Text('Incoming connection',
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text('Device ${formatId(r.fromId)}',
              style: const TextStyle(fontSize: 18)),
          Text(
              r.trusted
                  ? 'Paired device'
                  : 'Not paired - only accept if you know this device',
              style:
                  TextStyle(color: r.trusted ? Colors.green : Colors.orange)),
          if (r.caps.contains('control') && !widget.state.accessibilityOn)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                  'Remote control needs the RDesk Accessibility service (Security tab). '
                  'Without it the viewer can only watch.'),
            ),
          const SizedBox(height: 8),
          if (r.caps.contains('camera'))
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                  'Camera use remains visible on this device through Android privacy indicators and the RDesk active-session status. You can stop it at any time.'),
            ),
          for (final c in r.caps)
            CheckboxListTile(
              dense: true,
              value: _caps.contains(c),
              title: Text(_label[c] ?? c),
              onChanged: (v) => setState(() {
                if (v == true) {
                  _caps.add(c);
                  // Control cannot run without the screen picture.
                  if (c == 'control') _caps.add('view');
                } else {
                  _caps.remove(c);
                  if (c == 'view') _caps.remove('control');
                }
              }),
            ),
          if (r.caps.contains('camera') && r.trusted)
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: _rememberCamera,
              title: const Text(
                  'Remember camera permission for this paired device'),
              subtitle: const Text(
                  'Future camera requests still require tapping Accept. You can revoke this anytime in Security.'),
              onChanged: (v) => setState(() => _rememberCamera = v ?? false),
            ),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(
                onPressed: widget.state.rejectIncoming,
                child: const Text('Reject')),
            FilledButton(
                onPressed: _caps.isEmpty
                    ? null
                    : () => widget.state.acceptIncoming(_caps.toList(),
                        rememberCamera: _rememberCamera),
                child: const Text('Accept')),
          ]),
        ]));
  }
}
