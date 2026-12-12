import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/dock_launcher.dart';
import '../core/theme/tokens.dart';
import '../features/timers/timers_screen.dart';
import '../core/widgets/glass_surface.dart';
import '../features/home/home_screen.dart';
import '../features/library/library_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/standby/standby_screen.dart';
import 'providers.dart';

class ClockPhaseApp extends ConsumerWidget {
  const ClockPhaseApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final effects = ref.watch(effectsLevelProvider);
    Tokens.useAccent(ref.watch(uiAccentProvider));

    // A new theme alone is not enough: most of the app reads `Tokens.accent`
    // directly, and a `const` widget is never rebuilt by its parent. So every
    // element is marked dirty instead — rebuilt in place, not remounted, which
    // keeps the tab, scroll position and open cards of the screen the colour
    // is being dragged on.
    ref.listen(uiAccentProvider, (_, next) {
      Tokens.useAccent(next);
      void rebuild(Element element) {
        element.markNeedsBuild();
        element.visitChildren(rebuild);
      }

      (context as Element).visitChildren(rebuild);
    });

    return MaterialApp(
      title: 'Clock Phase',
      debugShowCheckedModeBanner: false,
      theme: _buildTheme(),
      builder: (context, child) => EffectsScope(
        level: effects,
        // The app's type scale is tuned for one size; honoring a large system
        // font here would break the clock previews rather than help them.
        child: MediaQuery.withClampedTextScaling(
          minScaleFactor: 0.9,
          maxScaleFactor: 1.15,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
      home: const RootShell(),
    );
  }

  ThemeData _buildTheme() {
    final scheme = ColorScheme.dark(
      primary: Tokens.accent,
      onPrimary: Color(0xFF04120F),
      secondary: Tokens.accentWarm,
      surface: Tokens.surface,
      onSurface: Tokens.inkPrimary,
      error: Tokens.danger,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      // Applies to the Material widgets the app still uses (dialogs, snack
      // bars, popup menus) so they match the custom surfaces around them.
      fontFamily: Tokens.fontSans,
      scaffoldBackgroundColor: Tokens.base,
      canvasColor: Tokens.base,
      // The app draws its own press feedback; Material's ripple animates a
      // growing circle for ~400ms on every touch, which this design neither
      // needs nor wants.
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      splashColor: Colors.transparent,
      dividerColor: Tokens.hairline,
      textTheme: const TextTheme(
        displayMedium: Tokens.display,
        titleMedium: Tokens.title,
        bodyMedium: Tokens.body,
        bodySmall: Tokens.secondary,
        labelSmall: Tokens.overline,
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: Tokens.surfaceRaised,
        contentTextStyle: Tokens.body,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

/// Three-tab shell.
///
/// The tabs are a [PageView], so they can be swiped between as well as tapped
/// — three screens sitting side by side is the mental model the tab bar
/// already implies, and dragging between them is how a phone expects to move
/// through a row of pages.
///
/// Each page is kept alive across swipes rather than rebuilt on arrival, which
/// is what the [IndexedStack] this replaced was for: the face grid renders a
/// thumbnail per face, and re-rendering all of them on every swipe would make
/// the gesture stutter exactly while it is being watched.
class RootShell extends StatefulWidget {
  const RootShell({super.key});

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> with WidgetsBindingObserver {
  late final PageController _pages = PageController();
  int _index = 0;

  /// Whether the dock is already on top of this shell.
  ///
  /// Without it a second dock launch — the charger job firing again while the
  /// app is open — would push a second ambient screen onto the first, and
  /// leaving would only reveal the one underneath.
  bool _dockOpen = false;

  static const _tabs = [
    (
      icon: Icons.watch_later_outlined,
      activeIcon: Icons.watch_later,
      label: 'Faces',
    ),
    (
      icon: Icons.grid_view_outlined,
      activeIcon: Icons.grid_view,
      label: 'Library',
    ),
    (icon: Icons.tune_outlined, activeIcon: Icons.tune, label: 'Settings'),
    (icon: Icons.alarm_outlined, activeIcon: Icons.alarm, label: 'Timers'),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Asked once the first frame is up rather than during construction: if the
    // charger receiver started this launch, the dock should open as a normal
    // push onto a shell that already exists, not as the first thing built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // The charging job re-arms itself, but a fresh install or a cleared app
      // data leaves nothing scheduled, so launching is the reliable place to
      // make sure. It also reconciles the schedule with the current power
      // state, which is what releases the once-per-charge latch.
      DockLauncher.syncSchedule();
      _openDockIfLaunched();
    });
  }

  /// A dock launch that arrives at an app already running comes through
  /// `onNewIntent`, not through a cold start, so the flag has to be picked up
  /// on resume as well. Left to the next launch it would sit there and throw
  /// the user into the dock at some unrelated moment hours later.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _openDockIfLaunched();
  }

  Future<void> _openDockIfLaunched() async {
    if (_dockOpen) return;
    if (!await DockLauncher.consumeDockLaunch()) return;
    if (!mounted || _dockOpen) return;

    _dockOpen = true;
    try {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const StandbyScreen()));
    } finally {
      _dockOpen = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pages.dispose();
    super.dispose();
  }

  /// Moves to [index] from a tab tap.
  ///
  /// Animated rather than jumped, so tapping "Settings" from "Faces" travels
  /// the same path a swipe would and the two ways of moving do not feel like
  /// different features.
  void _goTo(int index) {
    if (index == _index) return;
    _pages.animateToPage(
      index,
      duration: Tokens.motionBase,
      curve: Tokens.motionCurve,
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Back from Library or Settings goes to Faces; only Faces itself leaves
      // the app.
      //
      // The tabs are a PageView rather than a navigator stack, so without this
      // there is nothing between "back" and the launcher: opening Settings and
      // pressing back closed the whole app, which on Android reads as a crash
      // rather than as a design. Handing the gesture back to the first tab is
      // what every other tabbed app on the platform does.
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _goTo(0);
      },
      child: Scaffold(
        extendBody: true,
        backgroundColor: Tokens.base,
        body: PageView(
          controller: _pages,
          onPageChanged: (i) => setState(() => _index = i),
          children: const [
            _KeepAlive(child: HomeScreen()),
            _KeepAlive(child: LibraryScreen()),
            _KeepAlive(child: SettingsScreen()),
            TimersScreen(),
          ],
        ),
        bottomNavigationBar: _TabBar(
          index: _index,
          tabs: _tabs,
          onChanged: _goTo,
        ),
      ),
    );
  }
}

/// Holds a page's state while it is swiped off screen.
class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});

  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({
    required this.index,
    required this.tabs,
    required this.onChanged,
  });

  final int index;
  final List<({IconData icon, IconData activeIcon, String label})> tabs;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(999));

    Widget bar = GlassSurface(
      borderRadius: radius,
      elevated: true,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      child: Row(
        children: [
          for (var i = 0; i < tabs.length; i++)
            Expanded(
              child: _TabButton(
                tab: tabs[i],
                selected: i == index,
                onTap: () => onChanged(i),
              ),
            ),
        ],
      ),
    );

    // The one place in the app that earns a real blur.
    //
    // `GlassSurface` fakes its glass everywhere else, and for good reason —
    // a `BackdropFilter` allocates an offscreen buffer and runs a two-pass
    // gaussian over what is behind it, every frame it is on screen. That is
    // ruled out on the ambient display, which stays lit for hours.
    //
    // This bar is different on both counts: it only exists while someone is
    // actively holding the phone, and the scaffold extends the body beneath
    // it, so content genuinely slides under it as the pages swipe. Faking
    // that with a gradient reads as a sticker laid over the content; blurring
    // it reads as the content passing behind glass, which is what it is.
    //
    // Still gated on the effects level, so the app's own power dial governs
    // it like everything else.
    if (EffectsScope.of(context).allowsGlass) {
      bar = ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: bar,
        ),
      );
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Tokens.spaceLg,
          0,
          Tokens.spaceLg,
          Tokens.spaceMd,
        ),
        child: bar,
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.tab,
    required this.selected,
    required this.onTap,
  });

  final ({IconData icon, IconData activeIcon, String label}) tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: Tokens.motionBase,
        curve: Tokens.motionCurve,
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? Tokens.accent.withValues(alpha: 0.12)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              selected ? tab.activeIcon : tab.icon,
              size: 19,
              color: selected ? Tokens.accent : Tokens.inkTertiary,
            ),
            if (selected) ...[
              const SizedBox(width: 8),
              Text(
                tab.label,
                style: Tokens.secondary
                    .weighted(FontWeight.w600)
                    .copyWith(color: Tokens.accent, fontSize: 13),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Backwards-compatible alias for [ClockPhaseApp].
typedef OpenClockApp = ClockPhaseApp;
