import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/repository.dart';
import '../theme.dart';
import 'layout.dart';
import 'onboarding.dart';

/// Desktop navigation for both portals. Only pinning changes the space reserved
/// by the page; hover and the notification tray lift the rail over that page.
class ShellRailLayout extends StatefulWidget {
  const ShellRailLayout({
    super.key,
    required this.pinned,
    required this.slim,
    required this.collapsedWidth,
    required this.expandedWidth,
    required this.color,
    required this.onSlideEnd,
    required this.railBuilder,
    required this.child,
  });

  final bool pinned;
  final bool slim;
  final double collapsedWidth;
  final double expandedWidth;
  final Color color;
  final VoidCallback onSlideEnd;

  /// Builds the rail for the current width progress: `0` is the slim rail and
  /// `1` is the fully expanded rail. Both states share one tree so the slide
  /// has no end-of-animation swap.
  final Widget Function(double progress, ValueChanged<bool> onTray) railBuilder;
  final Widget child;

  @override
  State<ShellRailLayout> createState() => _ShellRailLayoutState();
}

class _ShellRailLayoutState extends State<ShellRailLayout> {
  bool _hovering = false;
  bool _popoverOpen = false;

  void _onPopoverChanged(bool open) {
    if (!mounted || open == _popoverOpen) return;
    setState(() => _popoverOpen = open);
  }

  @override
  Widget build(BuildContext context) {
    final docked = !widget.slim && widget.pinned;
    final floating = !widget.slim && !docked && (_hovering || _popoverOpen);
    final expanded = docked || floating;
    final shadow = context.isDark ? Colors.black : TabangColors.lightText;
    // The shadow separates the rail without a bright line over dark cards.
    final decoration = BoxDecoration(
      color: widget.color,
      boxShadow: [
        BoxShadow(
          color: shadow.withValues(
            alpha: context.isDark
                ? (floating ? 0.42 : 0.26)
                : (floating ? 0.20 : 0.10),
          ),
          blurRadius: floating ? 18 : 10,
          offset: Offset(floating ? 4 : 2, 0),
        ),
      ],
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        Padding(
          padding: EdgeInsets.only(
            left: docked ? widget.expandedWidth : widget.collapsedWidth,
          ),
          child: widget.child,
        ),
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          child: MouseRegion(
            onEnter: widget.slim
                ? null
                : (_) => setState(() => _hovering = true),
            onExit: (_) => setState(() => _hovering = false),
            child: AnimatedContainer(
              key: const ValueKey('desktopNavigationRail'),
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              width: expanded ? widget.expandedWidth : widget.collapsedWidth,
              onEnd: widget.onSlideEnd,
              decoration: decoration,
              alignment: Alignment.centerLeft,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // A hover, pin or popover can reverse the slide at any point.
                  // Trust this frame's inner width, not a previous onEnd, and
                  // reveal labels in proportion to the space actually open.
                  final progress =
                      ((constraints.maxWidth - widget.collapsedWidth) /
                              (widget.expandedWidth - widget.collapsedWidth))
                          .clamp(0.0, 1.0);
                  return SizedBox(
                    width: constraints.maxWidth,
                    child: widget.railBuilder(progress, _onPopoverChanged),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Identical phone navigation and first-visit behavior on both sides of the app.
mixin ShellNavigation<T extends StatefulWidget> on State<T> {
  int get activeDestination;
  int get messagesDestination;
  AppUser get navigationUser;
  List<int> get phoneIndices;
  List<GlobalKey> get sidebarItemKeys;
  Map<int, String> get tourKeys;

  final navBarKey = GlobalKey();
  final navScroll = ScrollController();
  final _pinned = ValueNotifier(false);
  bool get navPinned => _pinned.value;
  ValueListenable<bool> get navPinnedListenable => _pinned;
  bool navHidden = false;

  /// Which way the current scroll run is going: `1` toward the end of the
  /// page, `-1` toward the start, `0` when no run has been established yet.
  int _navDir = 0;

  /// Signed net finger travel (px) in [_navDir] since the run began.
  ///
  /// Slow drags on a touch screen (and small mouse-wheel or trackpad ticks)
  /// emit a stream of tiny back-and-forth deltas rather than one smooth
  /// signal. Reacting to each delta made the bar flip hide/show repeatedly on
  /// a slow scroll, so the bar follows a confirmed direction instead: a run
  /// has to reverse by more than [_turnSlop] before it counts as going the
  /// other way. The run carries across separate scroll events, so many small
  /// ticks (a wheel, a precision touchpad) add up the same way one long drag
  /// does.
  double _navTravel = 0;
  static const double _hideAfter = 72;
  static const double _revealAfter = 36;
  static const double _turnSlop = 24;
  TabTipHandle? _tip;
  String? _tipKey;
  bool get _tipOpen => _tip != null && !_tip!.isClosed;
  int _selection = 0;
  Size? _size;
  EdgeInsets? _keyboard;

  @override
  void initState() {
    super.initState();
    navScroll.addListener(refreshTipPosition);
  }

  @override
  void dispose() {
    _tip?.dismiss();
    _pinned.dispose();
    navScroll.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context);
    if (_size != size || _keyboard != keyboard) {
      _size = size;
      _keyboard = keyboard;
      resetNavigation();
      refreshTipPosition();
    }
  }

  void toggleNavPin() {
    setState(() {
      _pinned.value = !navPinned;
      resetNavigation();
    });
  }

  void resetNavigation() {
    _navDir = 0;
    _navTravel = 0;
    navHidden = false;
  }

  void revealNavigation() {
    if (!mounted) return;
    if (navHidden) {
      setState(resetNavigation);
    } else {
      resetNavigation();
    }
  }

  /// Watch only the visible tab's own scroll view. Cached lists can still
  /// coast or relayout in IndexedStack after a switch, and nested scrollables
  /// (horizontal strips inside a page) bubble their notifications through
  /// here too. Neither they nor a chat transcript should be able to hide the
  /// exit from an empty inbox.
  ///
  /// Hidden panels need a second guard beyond [index]: a segmented page keeps
  /// its other sections mounted in its own [IndexedStack], and those hidden
  /// lists still lay out. Every time the bar slides away the page grows by
  /// 80 px, so a hidden section sitting at the top of its list reports fresh
  /// metrics with `extentBefore == 0`; without [_isOnScreen] that read as
  /// "the page reached its edge" and popped the bar straight back up.
  Widget watchPage(int index, Widget page) {
    if (index == messagesDestination) return page;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (event) {
        final m = event.metrics;
        if (index == activeDestination &&
            event.depth == 0 &&
            navHidden &&
            m.axis == Axis.vertical &&
            _isOnScreen(event.context) &&
            (m.extentBefore <= 4 || m.extentAfter <= 4)) {
          revealNavigation();
        }
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (event) {
          final origin = event.context;
          if (index == activeDestination &&
              event.depth == 0 &&
              !navPinned &&
              !_tipOpen &&
              event.metrics.axis == Axis.vertical &&
              (origin == null || _isOnScreen(origin))) {
            _onScroll(event);
          }
          return false;
        },
        child: page,
      ),
    );
  }

  /// Whether the scrollable at [context] is part of what the user can see,
  /// rather than a tab or section an [IndexedStack] or [Visibility] keeps
  /// mounted but hidden.
  static bool _isOnScreen(BuildContext context) {
    return context.mounted && Visibility.of(context);
  }

  /// Folds one scroll delta into the current direction run.
  ///
  /// While the bar is shown, travel toward the end counts up and travel
  /// toward the start counts down; a small wobble inside [_turnSlop] is
  /// absorbed without changing direction, and an upward run never earns
  /// credit toward hiding. While the bar is hidden, scrolling further toward
  /// the end no longer accumulates — it only cancels pending upward travel —
  /// so the reader never has to "pay back" a long downward scroll before the
  /// bar can return, and scrolling back up needs [_revealAfter] of travel
  /// before the bar slides in again.
  void _trackNavScroll(double delta) {
    final direction = delta > 0 ? 1 : -1;
    final distance = delta.abs();
    if (navHidden) {
      if (direction > 0) {
        if (_navDir < 0) {
          _navTravel -= distance;
          if (_navTravel <= 0) {
            _navDir = 0;
            _navTravel = 0;
          }
        }
        return;
      }
      if (_navDir == 0) {
        _navDir = -1;
        _navTravel = distance;
      } else {
        _navTravel += distance;
      }
      if (_navTravel >= _revealAfter) revealNavigation();
      return;
    }
    if (_navDir == 0) {
      _navDir = direction;
      _navTravel = distance;
    } else if (direction == _navDir) {
      _navTravel += distance;
    } else {
      _navTravel -= distance;
      if (_navTravel < -_turnSlop) {
        _navDir = direction;
        _navTravel = -_navTravel - _turnSlop;
      }
    }
    // An upward run while the bar is already visible gains nothing. Keeping
    // its travel at zero means a later downward run starts counting right
    // away instead of having to cancel out everything scrolled up before.
    if (_navDir < 0 && _navTravel > 0) _navTravel = 0;
  }

  void _onScroll(ScrollNotification event) {
    final m = event.metrics;
    if (m.extentBefore <= 4 || m.extentAfter <= 4) {
      // Top or bottom of the page: the bar always belongs here.
      revealNavigation();
      return;
    }
    if (event is ScrollUpdateNotification) {
      final delta = event.scrollDelta ?? 0;
      if (delta.abs() <= 0.5) return;
      _trackNavScroll(delta);
      if (!navHidden &&
          _navDir > 0 &&
          _navTravel >= _hideAfter &&
          m.extentAfter > 140) {
        setState(() {
          navHidden = true;
          _navDir = 0;
          _navTravel = 0;
        });
      }
    } else if (event is OverscrollNotification) {
      // Pulling past the end of the page: bring the bar back.
      revealNavigation();
    }
  }

  void maybeTour(int index) {
    final generation = _selection;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          generation != _selection ||
          index != activeDestination ||
          ModalRoute.of(context)?.isCurrent == false) {
        return;
      }
      showDestinationTip(index);
    });
  }

  void showDestinationTip(int index) {
    if (index != activeDestination) return;
    final key = tourKeys[index];
    if (key == null) return;
    final user = navigationUser;
    final seen = TabangRepository.instance.hasSeenTabTour(user.id, 'tab:$key');
    // Also reveal a programmatically selected destination in a scrolled bar.
    final anchor = _anchorFor(index, reveal: true);
    if (seen || _tipOpen) return;
    revealNavigation();
    _tip = showTabTip(context, user: user, key: key, anchor: anchor);
    _tipKey = key;
  }

  void dismissTip() {
    _selection++;
    if (_tipOpen && _tipKey != null) {
      TabangRepository.instance.markTabTourSeen(
        navigationUser.id,
        'tab:$_tipKey',
      );
    }
    _tip?.dismiss();
    _tip = null;
    _tipKey = null;
  }

  void refreshTipPosition() {
    if (!_tipOpen) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _tipOpen) _tip!.moveTo(_anchorFor(activeDestination));
    });
  }

  Rect _anchorFor(int index, {bool reveal = false}) {
    final shell = context.findRenderObject()! as RenderBox;
    final size = shell.size;
    final compact = size.width < TabangBreakpoints.navigationRail;
    final key = compact ? navBarKey : sidebarItemKeys[index];
    final target = key.currentContext;
    final box = target?.findRenderObject() as RenderBox?;
    final padding = MediaQuery.paddingOf(context);
    final barTop =
        size.height -
        padding.bottom -
        MediaQuery.viewInsetsOf(context).bottom -
        80;
    if (box == null || !box.attached || !box.hasSize || box.size.isEmpty) {
      // A lazily built rail item may be absent on a short landscape screen.
      return compact
          ? Rect.fromLTWH(0, barTop, 84, 80)
          : Rect.fromLTWH(padding.left, padding.top + 68, 236, 44);
    }
    // A route may still be sliding back from About. Ignore its transient
    // transform: the root overlay stays put while the entire shell moves.
    if (!compact) {
      if (reveal && target != null) {
        final scrollable = Scrollable.maybeOf(target);
        scrollable?.position.ensureVisible(
          box,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        );
      }
      return box.localToGlobal(Offset.zero, ancestor: shell) & box.size;
    }
    final width = box.size.width / phoneIndices.length;
    final slot = phoneIndices.indexOf(index);
    final start = width * slot;
    var offset = 0.0;
    if (navScroll.hasClients && navScroll.position.hasContentDimensions) {
      final position = navScroll.position;
      offset = position.pixels;
      if (reveal) {
        final desired = offset
            .clamp(start + width - position.viewportDimension, start)
            .clamp(0.0, position.maxScrollExtent);
        if (desired != offset) navScroll.jumpTo(desired);
        offset = desired;
      }
    }
    // Measure from the viewport, not the scrolled child (which already
    // includes the offset). Use the bar's final height during its entrance.
    return Rect.fromLTWH(padding.left + start - offset, barTop, width, 80);
  }
}
