import 'dart:async' show unawaited;

import 'core/account_api.dart';
import 'screens/auth/account_setup.dart';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemNavigator;

import 'core/auth.dart';
import 'core/models.dart';
import 'core/repository.dart';
import 'core/text_scale.dart';
import 'screens/auth/login_screen.dart';
import 'screens/donor/donor_shell.dart';
import 'screens/admin/admin_shell.dart';
import 'theme.dart';
import 'widgets/animated_background.dart';
import 'widgets/common.dart';
import 'widgets/layout.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AuthService.instance.bootstrap();
  runApp(TabangApp(initialTextSize: await TextSizeOption.load()));
  await AccountApi.instance.initialize();
}

/// Root widget.
///
/// Routing is driven by the repository's session state, not by a dropdown.
/// When [TabangRepository.currentUser] is null the login screen is shown; when
/// it is set, the correct dashboard is chosen from the user's role. Signing out
/// clears the session and the router falls back to login automatically.
class TabangApp extends StatefulWidget {
  const TabangApp({super.key, this.initialTextSize = TextSizeOption.standard});
  final TextSizeOption initialTextSize;

  @override
  State<TabangApp> createState() => _TabangAppState();
}

class _TabangAppState extends State<TabangApp> {
  final TabangRepository _repo = TabangRepository.instance;

  /// Light is the default. Dark remains an explicit choice in Settings; the
  /// operating-system theme is deliberately not followed so the community
  /// surfaces keep their warm, high-contrast presentation.
  ThemeMode _themeMode = ThemeMode.light;

  /// Slim rails: hide the bottom-bar labels and keep the side rail at icon
  /// width. Chosen in Settings; off by default so the first run shows the
  /// labelled navigation, and the sidebar pin stays in charge of the rail.
  bool _compactNav = false;

  /// Whether desktop sidebars stay pinned open. Chosen in Settings and shared
  /// by both shells so the preference survives role changes.
  bool _railPinned = true;

  /// Text size chosen in Settings. Applied once around the whole navigator so
  /// every route, dialog and popover scales together.
  late TextSizeOption _textSize = widget.initialTextSize;

  /// What the root router actually depends on: who is signed in, which side
  /// of the app their role belongs to, and whether onboarding is finished.
  /// Every other repository change (ticks, messages, saves) is handled by the
  /// shell or page that shows it, so the whole MaterialApp is not rebuilt on
  /// each edit.
  String _sessionSignature() {
    final u = _repo.currentUser;
    if (u == null) return '';
    return '${u.id}|${u.role.isAdminSide}|${u.onboardingCompleted}';
  }

  late String _lastSession;

  @override
  void initState() {
    super.initState();
    _lastSession = _sessionSignature();
    _repo.addListener(_onRepoChanged);
  }

  @override
  void dispose() {
    _repo.removeListener(_onRepoChanged);
    super.dispose();
  }

  void _onRepoChanged() {
    final next = _sessionSignature();
    if (next == _lastSession) return;
    _lastSession = next;
    if (mounted) setState(() {});
  }

  void _setThemeMode(ThemeMode mode) {
    setState(() => _themeMode = mode);
  }

  void _setCompactNav(bool value) {
    setState(() => _compactNav = value);
  }

  void _setRailPinned(bool value) {
    setState(() => _railPinned = value);
  }

  void _setTextScale(double value) {
    final option = TextSizeOption.nearest(value);
    if (option == _textSize) return;
    setState(() => _textSize = option);
    unawaited(option.save());
  }

  @override
  Widget build(BuildContext context) {
    final user = _repo.currentUser;

    return MaterialApp(
      key: ValueKey(user?.id),
      title: 'TABANG',
      debugShowCheckedModeBanner: false,
      theme: TabangTheme.light,
      darkTheme: TabangTheme.dark,
      themeMode: _themeMode,
      // Flutter's default web scroll behaviour only accepts touch drags. That
      // left every horizontal rail impossible to move with a mouse, which is
      // the "can't scroll" failure users hit on desktop.
      scrollBehavior: const TabangScrollBehavior(),
      // Non-edge-to-edge by design: reserve the system status and gesture/nav
      // insets around the whole navigator. Text never sits under the clock,
      // and the bottom bar never collides with gesture navigation.
      builder: (context, child) {
        // Text size from Settings multiplies whatever scale the device
        // already reports, and wraps every route below the navigator.
        final media = MediaQuery.of(context);
        final scaler = _textSize.applyTo(media.textScaler);
        return MediaQuery(
          data: media.copyWith(textScaler: scaler),
          child: TabangAnimatedBackground(
            // A plain theme-coloured sheet behind every route. Shells draw
            // their own copy above this one so pushed pages and the login
            // screen match.
            child: SafeArea(
              child: Column(
                children: [
                  ValueListenableBuilder<String?>(
                    valueListenable: AccountApi.instance.notice,
                    builder: (context, message, _) => message == null
                        ? const SizedBox.shrink()
                        : Material(
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest,
                            child: ListTile(
                              leading: const Icon(Icons.info_outline),
                              title: Text(message),
                              trailing: IconButton(
                                tooltip: 'Dismiss',
                                icon: const Icon(Icons.close),
                                onPressed: () =>
                                    AccountApi.instance.notice.value = null,
                              ),
                            ),
                          ),
                  ),
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        child ?? const SizedBox.shrink(),
                        Align(
                          alignment: Alignment.topCenter,
                          child: ValueListenableBuilder<bool>(
                            valueListenable: AccountApi.instance.saving,
                            builder: (context, saving, _) => saving
                                ? const LinearProgressIndicator(
                                    minHeight: 3,
                                    semanticsLabel: 'Saving changes',
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
      home: ValueListenableBuilder<bool>(
        valueListenable: AccountApi.instance.loading,
        builder: (context, loading, _) =>
            loading ? const _LoadingScreen() : _buildHome(user),
      ),
    );
  }

  Widget _buildHome(AppUser? user) {
    if (user == null) {
      return LoginScreen(
        themeMode: _themeMode,
        onThemeModeChanged: _setThemeMode,
      );
    }

    // Staff and admins share the administrative shell; donors and recipients
    // share the community shell. This is the only place role routing happens.
    if (user.role.isAdminSide) {
      return _guardExit(
        AdminShell(
          user: user,
          themeMode: _themeMode,
          onThemeModeChanged: _setThemeMode,
          compactNav: _compactNav,
          onCompactNavChanged: _setCompactNav,
          railPinned: _railPinned,
          onRailPinnedChanged: _setRailPinned,
          textScale: _textSize.scale,
          onTextScaleChanged: _setTextScale,
        ),
      );
    }

    if (!user.onboardingCompleted) {
      return AccountSetup(key: ValueKey(user.id), user: user);
    }
    return _guardExit(
      DonorShell(
        user: user,
        themeMode: _themeMode,
        onThemeModeChanged: _setThemeMode,
        compactNav: _compactNav,
        onCompactNavChanged: _setCompactNav,
        railPinned: _railPinned,
        onRailPinnedChanged: _setRailPinned,
        textScale: _textSize.scale,
        onTextScaleChanged: _setTextScale,
      ),
    );
  }

  /// On a phone the system back gesture would otherwise drop the user straight
  /// out of the app, so ask first. Web and desktop keep the default behaviour:
  /// the browser back button has to keep working on the web build.
  Widget _guardExit(Widget shell) {
    if (kIsWeb ||
        MediaQuery.sizeOf(context).width >= TabangBreakpoints.navigationRail) {
      return shell;
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await confirmAction(
          context,
          title: 'Exit app?',
          message:
              'You are about to close the app. You stay signed in on this '
              'device and can pick up where you left off.',
          confirmLabel: 'Leave',
        );
        if (leave) await SystemNavigator.pop();
      },
      child: shell,
    );
  }
}

/// Allows click-and-drag scrolling with a mouse or trackpad on every
/// scrollable, including the horizontal Discover rails. Flutter only enables
/// touch drags by default on web.
class TabangScrollBehavior extends MaterialScrollBehavior {
  const TabangScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
  };
}

/// Match the browser loader until the session is ready.
class _LoadingScreen extends StatefulWidget {
  const _LoadingScreen();

  @override
  State<_LoadingScreen> createState() => _LoadingScreenState();
}

class _LoadingScreenState extends State<_LoadingScreen>
    with SingleTickerProviderStateMixin {
  late final _cycle = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  );

  // The two beats and the rest match the browser's heartbeat keyframes.
  static TweenSequenceItem<double> _beat(
    double from,
    double to,
    double weight,
  ) => TweenSequenceItem(
    tween: Tween(
      begin: from,
      end: to,
    ).chain(CurveTween(curve: Curves.easeInOut)),
    weight: weight,
  );
  late final _pulse = TweenSequence<double>([
    _beat(1, 1.07, 20),
    _beat(1.07, 1, 18),
    _beat(1, 1.035, 14),
    _beat(1.035, 1, 24),
    TweenSequenceItem(tween: ConstantTween(1.0), weight: 24),
  ]).animate(_cycle);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _cycle.reset();
    } else if (!_cycle.isAnimating) {
      _cycle.repeat();
    }
  }

  @override
  void dispose() {
    _cycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = context.isDark
        ? TabangColors.brandOnDark
        : TabangColors.crimson;
    return Semantics(
      label: 'Loading TABANG',
      excludeSemantics: true,
      child: ColoredBox(
        color: context.surface,
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Stack(
              alignment: Alignment.center,
              children: [
                RotationTransition(
                  turns: _cycle,
                  child: SizedBox.square(
                    dimension: 104,
                    child: CircularProgressIndicator(
                      value: 0.25,
                      strokeWidth: 2,
                      padding: EdgeInsets.zero,
                      color: accent,
                      backgroundColor: accent.withValues(alpha: 0.14),
                    ),
                  ),
                ),
                ScaleTransition(
                  scale: _pulse,
                  child: const TabangLogo(size: 76),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
