import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/repository.dart';
import '../../theme.dart';
import '../../widgets/account_warning.dart';
import '../../widgets/animated_background.dart';
import '../../widgets/common.dart';
import '../../widgets/digos_vector_map.dart';
import '../../widgets/layout.dart';
import '../../widgets/notification_bell.dart';
import '../../widgets/onboarding.dart';
import '../../widgets/rail.dart';
import '../../widgets/shell_navigation.dart';
import '../../widgets/photo.dart';
import '../shared/about_help_page.dart';
import '../shared/profile_page.dart';
import '../shared/settings_page.dart';
import '../shared/user_notifications_page.dart';
import 'blood_bank_page.dart';
import 'chat_page.dart';
import 'discover_page.dart';
import 'donor_hub_page.dart';
import 'find_donor_page.dart';
import 'requests_page.dart';

/// Navigation shell for community users, donors and recipients.
///
/// Layout rules:
///  * phones and small tablets get a Material 3 bottom navigation bar plus a
///    compact identity header;
///  * wider windows get a rail that opens on hover and can be pinned;
///  * mid-size windows can expand the rail with an explicit control, so the
///    navigation never depends on a mouse hovering.
///
/// The previous build used a hover-only sidebar that collapsed to 72 px. That
/// was invisible on touch and awkward on a trackpad. Every destination remains
/// reachable by tap.
class DonorShell extends StatefulWidget {
  const DonorShell({
    super.key,
    required this.user,
    required this.themeMode,
    required this.onThemeModeChanged,
    this.compactNav = false,
    this.onCompactNavChanged,
    this.railPinned = true,
    this.onRailPinnedChanged,
    this.textScale = 1.0,
    this.onTextScaleChanged,
  });

  final AppUser user;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  /// Slim rails: labels hidden on the phone bottom bar, and the side rail
  /// stays at icon width. The sidebar pin exits slim rails and reopens the
  /// full labelled rail, so the pin always works.
  final bool compactNav;
  final ValueChanged<bool>? onCompactNavChanged;

  /// Whether the desktop rail stays pinned open. Owned by the root app so the
  /// preference is shared with Settings and survives role changes.
  final bool railPinned;
  final ValueChanged<bool>? onRailPinnedChanged;

  /// Text size chosen in Settings (1.0 = default). Owned by the root app,
  /// which applies it around the navigator; the shell only passes it through
  /// to the Settings page.
  final double textScale;
  final ValueChanged<double>? onTextScaleChanged;

  @override
  State<DonorShell> createState() => _DonorShellState();
}

class _DonorShellState extends State<DonorShell>
    with ShellNavigation<DonorShell> {
  final TabangRepository _repo = TabangRepository.instance;

  int _index = 0;

  /// Request the community map asked the Requests tab to scroll to.
  String? _requestsFocusId;

  /// Bumped on every hand-off so tapping the same request again still scrolls
  /// back to it after the last highlight cleared.
  int _requestsFocusToken = 0;

  /// Drive the Home feed's "Map view" asked the Community map to select on
  /// its Drives tab, and a counter bumped per hand-off so the same drive can
  /// be selected again after the highlight was cleared.
  String? _driveFocusId;
  int _driveFocusToken = 0;

  /// Chapter facility the Blood Bank's "Map view" asked the Community map to
  /// select on its Facilities tab. Paired with a counter so the same hand-off
  /// can be repeated after the selection was cleared.
  String? _facilityFocusName;
  int _facilityFocusToken = 0;

  /// Mirrors [DonorShell.railPinned] so the control still works when the shell
  /// is embedded without a preference owner (widget tests, previews).
  late bool _pinned = widget.railPinned;

  @override
  int get activeDestination => _index;
  @override
  int get messagesDestination => 4;
  @override
  AppUser get navigationUser => _repo.userById(widget.user.id) ?? widget.user;
  @override
  List<int> get phoneIndices => _phoneIndices;
  @override
  Map<int, String> get tourKeys => _tourKeys;

  final Map<int, Widget> _pages = {};

  @override
  final List<GlobalKey> sidebarItemKeys = List.generate(
    _destinations.length,
    (_) => GlobalKey(),
  );

  // Profile, Settings and About & Help deliberately stay out of the rail:
  // they open from the account menu, so repeating them as destinations only
  // made the sidebar longer without adding a route.
  static const _destinations = <_Destination>[
    _Destination('Home', Icons.home_outlined, Icons.home),
    _Destination('Blood Bank', Icons.inventory_2_outlined, Icons.inventory_2),
    _Destination('Community', Icons.map_outlined, Icons.map),
    _Destination('Requests', Icons.campaign_outlined, Icons.campaign),
    _Destination('Messages', Icons.forum_outlined, Icons.forum),
    _Destination(
      'Donor Hub',
      Icons.volunteer_activism_outlined,
      Icons.volunteer_activism,
    ),
  ];

  /// Destinations shown in the phone bottom bar. Profile, Settings and About
  /// stay in the identity menu so the bar keeps a manageable five-to-six items.
  static const _phoneIndices = <int>[0, 1, 2, 3, 4, 5];

  /// Repository "new activity" surface behind each destination. Messages keep
  /// their own unread counter instead.
  static const Map<int, String> _tabKeys = {
    0: 'home',
    1: 'bloodbank',
    2: 'find_donor',
    3: 'requests',
    5: 'donor_hub',
  };

  /// First-visit tutorial key for each destination.
  static const Map<int, String> _tourKeys = {
    0: 'home',
    1: 'bloodbank',
    2: 'community',
    3: 'requests',
    4: 'messages',
    5: 'donor_hub',
  };

  bool _hasNewFor(int index) {
    final key = _tabKeys[index];
    if (key == null) return false;
    return _repo.tabActivityCount(widget.user.id, key) > 0;
  }

  Set<int> get _newIndices => {
    for (final index in _tabKeys.keys)
      if (_hasNewFor(index)) index,
  };

  /// One icon for the rail and the phone bar: unread count for Messages, a
  /// small dot for surfaces with unseen activity, the plain icon otherwise.
  Widget _destinationIcon(
    int index, {
    required bool active,
    required int unreadMessages,
    required Set<int> newIndices,
  }) {
    final icon = Icon(
      active ? _destinations[index].activeIcon : _destinations[index].icon,
    );
    if (index == 4) {
      return _UnreadBadge(count: unreadMessages, child: icon);
    }
    if (newIndices.contains(index)) return _NewDot(child: icon);
    return icon;
  }

  @override
  void initState() {
    super.initState();
    _repo.addListener(_refresh);
    _pages[0] = _buildPage(0);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      // Home is already on screen at startup, so its dot would never clear.
      _repo.markTabSeen(widget.user.id, 'home');
      var user = _repo.userById(widget.user.id) ?? widget.user;
      await maybeShowWelcomeGuide(context, user);
      if (!mounted) return;
      showDestinationTip(0);
      user = _repo.userById(widget.user.id) ?? user;
      await showSignInWarningReminder(context, user: user);
    });
  }

  @override
  void dispose() {
    _repo.removeListener(_refresh);
    super.dispose();
  }

  /// Keeps the unread badges current while the user stays on another page.
  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(DonorShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (shellUserChanged(oldWidget.user, widget.user)) {
      _pages
        ..clear()
        ..[_index] = _buildPage(_index);
    } else if (oldWidget.themeMode != widget.themeMode ||
        oldWidget.compactNav != widget.compactNav ||
        oldWidget.railPinned != widget.railPinned) {
      if (oldWidget.railPinned != widget.railPinned) {
        _pinned = widget.railPinned;
      }
      // Slim rails force the icon-only rail, so an unpinned state is the only
      // one that can be true while they are on.
      if (oldWidget.compactNav != widget.compactNav && widget.compactNav) {
        _pinned = false;
      }
    }
  }

  void _select(int index) {
    if (index < 0 || index >= _destinations.length) return;
    dismissTip();
    final tabKey = _tabKeys[index];
    if (tabKey != null) _repo.markTabSeen(widget.user.id, tabKey);
    final compact =
        MediaQuery.sizeOf(context).width < TabangBreakpoints.navigationRail;
    if (compact && !_phoneIndices.contains(index)) {
      _pushStandalone(index);
      return;
    }
    setState(() {
      _index = index;
      resetNavigation();
      _pages.putIfAbsent(index, () => _buildPage(index));
    });
    maybeTour(index);
  }

  /// Opens the Requests tab, optionally scrolling to one request. Rebuilds the
  /// cached page so it picks up the new focus target.
  void _openRequests([String? requestId]) {
    setState(() {
      _requestsFocusId = requestId;
      _requestsFocusToken++;
      _pages[3] = _buildPage(3);
    });
    _select(3);
  }

  /// Opens the Community map on its Drives tab with [drive] selected. Rebuilds
  /// the cached map page so it picks up the new focus target, the same way
  /// [_openRequests] hands a request to the Requests tab.
  void _openDriveMap(BloodDrive drive) {
    setState(() {
      _driveFocusId = drive.id;
      _driveFocusToken++;
      _pages[2] = _buildPage(2);
    });
    _select(2);
  }

  /// Opens the Community map on its Facilities tab with the Philippine Red
  /// Cross chapter selected, mirroring [_openDriveMap]. The chapter pin is
  /// read from the shared facility list so the map and the card cannot drift
  /// apart.
  void _openChapterMap() {
    final chapter = digosFacilityPins.firstWhere(
      (pin) => pin.kind == 'chapter',
      orElse: () => digosFacilityPins.first,
    );
    setState(() {
      _facilityFocusName = chapter.name;
      _facilityFocusToken++;
      _pages[2] = _buildPage(2);
    });
    _select(2);
  }

  void _pushStandalone(int index) {
    _pushPage(_destinations[index].label, _buildPage(index));
  }

  /// Pushes a page that is not a rail destination — the account menu's
  /// Profile, Settings and About & Help entries live here.
  void _pushPage(String title, Widget page) {
    dismissTip();
    revealNavigation();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(title), leading: const BackButton()),
          body: TabangAnimatedBackground(intensity: 0.85, child: page),
        ),
      ),
    );
  }

  void _openProfile() => _pushPage('Profile', ProfilePage(user: widget.user));

  void _openSettings() {
    _pushPage(
      'Settings',
      SettingsPage(
        user: widget.user,
        themeMode: widget.themeMode,
        onThemeModeChanged: widget.onThemeModeChanged,
        compactNav: widget.compactNav,
        onCompactNavChanged: widget.onCompactNavChanged,
        railPinned: _pinned,
        onRailPinnedChanged: (value) {
          setState(() => _pinned = value);
          widget.onRailPinnedChanged?.call(value);
        },
        bottomBarPinned: navPinned,
        bottomBarPinnedListenable: navPinnedListenable,
        onBottomBarPinnedChanged: (value) {
          if (value != navPinned) toggleNavPin();
        },
        textScale: widget.textScale,
        onTextScaleChanged: widget.onTextScaleChanged,
      ),
    );
  }

  void _openHelp() {
    _pushPage(
      'About & Help',
      AboutHelpPage(
        onOpenMessages: _openMessagesFromPushedPage,
        onReplayTutorials: _replayTutorialsFromPushedPage,
      ),
    );
  }

  /// Opens the owner-only notification inbox. The bell in the phone header and
  /// the sidebar both call this, so it is reachable from every tab.
  void _openNotifications() {
    _pushPage('Notifications', UserNotificationsPage(user: widget.user));
  }

  /// About & Help is pushed *above* the shell, so re-selecting a rail entry only
  /// swaps the IndexedStack underneath it and the visible page never changes.
  /// Pop back to the shell first, then select Messages.
  void _openMessagesFromPushedPage() {
    final navigator = Navigator.of(context);
    navigator.popUntil((route) => route.isFirst);
    _select(4);
  }

  /// "Open welcome guide" → "Start exploring" in About & Help: pop back to the
  /// shell, turn the tab tips back on and land on Home, where the pointing
  /// tutorial for Home appears straight away. Every other tab shows its tip
  /// again on its next first visit.
  void _replayTutorialsFromPushedPage() {
    Navigator.of(context).popUntil((route) => route.isFirst);
    _replayTutorials();
  }

  void _replayTutorials() {
    final user = _repo.userById(widget.user.id) ?? widget.user;
    _repo.resetTabTours(user.id);
    _select(0);
  }

  Widget _buildPage(int index) {
    switch (index) {
      case 0:
        return DiscoverPage(
          user: widget.user,
          onNavigate: _select,
          onOpenHelp: _openHelp,
          onOpenDriveMap: _openDriveMap,
        );
      case 1:
        return BloodBankPage(
          user: widget.user,
          onOpenMap: () => _select(2),
          onOpenChapterMap: _openChapterMap,
          onOpenRequests: () => _select(3),
        );
      case 2:
        return FindDonorPage(
          user: widget.user,
          onOpenRequests: _openRequests,
          onOpenChat: () => _select(4),
          onOpenDiscover: () => _select(0),
          onOpenBloodBank: () => _select(1),
          focusDriveId: _driveFocusId,
          focusDriveToken: _driveFocusToken,
          focusFacilityName: _facilityFocusName,
          focusFacilityToken: _facilityFocusToken,
        );
      case 3:
        return RequestsPage(
          user: widget.user,
          onOpenDonorHub: () => _select(5),
          focusRequestId: _requestsFocusId,
          focusRequestToken: _requestsFocusToken,
        );
      case 4:
        return ChatPage(user: widget.user);
      case 5:
        return DonorHubPage(
          user: widget.user,
          onOpenRequests: () => _select(3),
          onOpenMessages: () => _select(4),
        );
      default:
        return DiscoverPage(
          user: widget.user,
          onNavigate: _select,
          onOpenHelp: _openHelp,
          onOpenDriveMap: _openDriveMap,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    // Phones, portrait tablets and small laptops get the bottom bar. The rail
    // only appears when there is room for its labels plus a usable content
    // column; hover-open and pinning remain for desktop.
    final compact = width < TabangBreakpoints.navigationRail;
    final unreadMessages = _repoUnreadCount;
    final newIndices = _newIndices;

    final content = IndexedStack(
      index: _index,
      children: List<Widget>.generate(_destinations.length, (i) {
        final page = _pages[i] ?? const SizedBox.shrink();
        return compact ? watchPage(i, page) : page;
      }),
    );

    if (compact) {
      return Scaffold(
        body: TabangAnimatedBackground(
          child: SafeArea(
            child: Column(
              children: [
                _PhoneHeader(
                  user: widget.user,
                  unreadMessages: unreadMessages,
                  navPinned: navPinned,
                  onToggleNavPin: toggleNavPin,
                  onOpenProfile: _openProfile,
                  onOpenSettings: _openSettings,
                  onOpenHelp: _openHelp,
                  onOpenNotifications: _openNotifications,
                  onOpenChat: () => _select(4),
                ),
                Expanded(child: content),
                // The bar slides down while the page scrolls toward its end
                // and returns on scroll up. It scrolls horizontally when the
                // labels need more room than the phone has.
                ClipRect(
                  child: AnimatedContainer(
                    key: const ValueKey('phoneNavigationBar'),
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    height: navHidden && !navPinned ? 0 : 80,
                    child: OverflowBox(
                      alignment: Alignment.topCenter,
                      minHeight: 80,
                      maxHeight: 80,
                      child: AnimatedSlide(
                        offset: navHidden && !navPinned
                            ? const Offset(0, 1)
                            : Offset.zero,
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            // 84 px keeps a full label readable; a narrow phone
                            // scrolls the bar instead of squeezing every name.
                            final minBarWidth = _phoneIndices.length * 84.0;
                            final barWidth = constraints.maxWidth < minBarWidth
                                ? minBarWidth
                                : constraints.maxWidth;
                            final bar = SingleChildScrollView(
                              controller: navScroll,
                              scrollDirection: Axis.horizontal,
                              child: SizedBox(
                                key: navBarKey,
                                width: barWidth,
                                height: 80,
                                child: NavigationBar(
                                  height: 80,
                                  labelBehavior: widget.compactNav
                                      ? NavigationDestinationLabelBehavior
                                            .alwaysHide
                                      : NavigationDestinationLabelBehavior
                                            .alwaysShow,
                                  selectedIndex: _phoneIndices.contains(_index)
                                      ? _phoneIndices.indexOf(_index)
                                      : 0,
                                  onDestinationSelected: (slot) =>
                                      _select(_phoneIndices[slot]),
                                  destinations: [
                                    for (final index in _phoneIndices)
                                      NavigationDestination(
                                        icon: _destinationIcon(
                                          index,
                                          active: false,
                                          unreadMessages: unreadMessages,
                                          newIndices: newIndices,
                                        ),
                                        selectedIcon: _destinationIcon(
                                          index,
                                          active: true,
                                          unreadMessages: unreadMessages,
                                          newIndices: newIndices,
                                        ),
                                        label: _destinations[index].label,
                                        tooltip: _destinations[index].label,
                                      ),
                                  ],
                                ),
                              ),
                            );
                            if (barWidth <= constraints.maxWidth) return bar;
                            return Scrollbar(
                              key: const ValueKey('donorPhoneNavScrollbar'),
                              controller: navScroll,
                              thumbVisibility: true,
                              scrollbarOrientation: ScrollbarOrientation.top,
                              thickness: 3,
                              radius: const Radius.circular(3),
                              child: bar,
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      body: TabangAnimatedBackground(
        child: SafeArea(
          child: ShellRailLayout(
            pinned: _pinned,
            slim: widget.compactNav,
            collapsedWidth: _kRailCollapsedWidth,
            expandedWidth: _kRailExpandedWidth,
            color: context.surface,
            onSlideEnd: refreshTipPosition,
            railBuilder: (progress, onPopoverChanged) => _Sidebar(
              user: widget.user,
              itemKeys: sidebarItemKeys,
              unreadMessages: unreadMessages,
              newIndices: newIndices,
              destinations: _destinations,
              selectedIndex: _index,
              progress: progress,
              pinned: _pinned,
              onSelect: _select,
              onOpenProfile: _openProfile,
              onOpenSettings: _openSettings,
              onOpenHelp: _openHelp,
              onOpenNotifications: _openNotifications,
              onNotificationsPopoverChanged: onPopoverChanged,
              onTogglePin: () {
                setState(() => _pinned = !_pinned);
                widget.onRailPinnedChanged?.call(_pinned);
                if (_pinned && widget.compactNav) {
                  widget.onCompactNavChanged?.call(false);
                }
              },
            ),
            child: content,
          ),
        ),
      ),
    );
  }

  int get _repoUnreadCount =>
      TabangRepository.instance.unreadMessageCountFor(widget.user.id);
}

class _Destination {
  const _Destination(this.label, this.icon, this.activeIcon);

  final String label;
  final IconData icon;
  final IconData activeIcon;
}

/// Small unread counter used by the rail, phone header and bottom bar.
class _UnreadBadge extends StatelessWidget {
  const _UnreadBadge({required this.count, this.child});

  final int count;

  /// Optional icon to badge. Without one it is only a marker the rail reads
  /// while it builds the shared destination row.
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Badge(
      isLabelVisible: count > 0,
      backgroundColor: TabangColors.crimson,
      label: Text(
        count > 99 ? '99+' : '$count',
        style: const TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
      child: child ?? const SizedBox.shrink(),
    );
  }
}

/// A small dot marking a destination with unseen activity.
class _NewDot extends StatelessWidget {
  const _NewDot({this.child});

  /// Optional icon to badge, as with [_UnreadBadge].
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Badge(
      smallSize: 7,
      backgroundColor: TabangColors.crimson,
      child: child ?? const SizedBox.shrink(),
    );
  }
}

/// Compact identity bar shown above the phone layout. It is deliberately not a
/// second page header: pages already own their titles, so this only carries
/// brand, help and account actions.
class _PhoneHeader extends StatelessWidget {
  const _PhoneHeader({
    required this.user,
    required this.unreadMessages,
    required this.navPinned,
    required this.onToggleNavPin,
    required this.onOpenProfile,
    required this.onOpenSettings,
    required this.onOpenHelp,
    required this.onOpenNotifications,
    required this.onOpenChat,
  });

  final AppUser user;
  final int unreadMessages;
  final bool navPinned;
  final VoidCallback onToggleNavPin;
  final VoidCallback onOpenProfile;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenHelp;
  final VoidCallback onOpenNotifications;
  final VoidCallback onOpenChat;

  @override
  Widget build(BuildContext context) {
    return Container(
      // A 58 px baseline, not a hard height: the 52 px mark plus its dark-mode
      // white plate is 60 px tall, so the bar grows by a couple of pixels
      // instead of squashing the plate on the dark surface.
      constraints: const BoxConstraints(minHeight: 58),
      padding: const EdgeInsets.symmetric(horizontal: TabangSpace.md),
      decoration: BoxDecoration(
        color: context.surface,
        border: Border(bottom: BorderSide(color: context.border)),
      ),
      child: Row(
        children: [
          // 52 reads properly beside the wordmark. The mark is transparent, so
          // no plate is drawn; it sits directly on the header surface.
          const TabangLogo(size: 52),
          // Same lockup gap as the login header, so both read identically.
          const SizedBox(width: kTabangWordmarkGap),
          // Matches the staff header: the identity gets the free space and
          // ellipsizes instead of pushing the actions off-screen.
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'TABANG',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                    color: context.textColor,
                  ),
                ),
                // Alias and position share one scaled line, matching the
                // staff header and the rail. The FittedBox shrinks the pair
                // instead of ellipsising, so "Voluntary Donor" always reads in
                // full on a 360 px phone.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '${user.alias} · ${user.role.label}',
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(fontSize: 12.5, color: context.textMuted),
                  ),
                ),
              ],
            ),
          ),
          // The bell sits beside the avatar so notifications are one tap away
          // from every tab, including Home. It carries the unread count; the
          // inbox itself lives on a pushed page so opening it never changes
          // which tab the reader was on.
          NotificationBellButton(user: user, onOpen: onOpenNotifications),
          const SizedBox(width: TabangSpace.md),
          // The account menu holds Profile, Settings, About & Help, the pin
          // and Sign out, so the header stays the identity plus two taps.
          PopupMenuButton<String>(
            key: const ValueKey('accountMenuButton'),
            tooltip: 'Account',
            position: PopupMenuPosition.under,
            onSelected: (value) async {
              switch (value) {
                case 'profile':
                  onOpenProfile();
                case 'settings':
                  onOpenSettings();
                case 'help':
                  onOpenHelp();
                case 'pin':
                  onToggleNavPin();
                case 'signout':
                  if (await confirmAction(
                    context,
                    title: 'Sign out?',
                    message: 'You will need to sign in again to continue.',
                    confirmLabel: 'Sign out',
                    destructive: true,
                  )) {
                    TabangRepository.instance.signOut();
                  }
              }
            },
            itemBuilder: (context) =>
                accountMenuItems(context, user, navPinned: navPinned),
            child: ClipOval(
              child: SizedBox(
                width: 32,
                height: 32,
                child: TabangPhoto(
                  user.photoAsset,
                  semanticLabel: '${user.alias} profile illustration',
                  creditLabel: user.alias,
                  fallbackIcon: Icons.person_outline,
                  fallbackIconSize: 16,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Widths the side rail moves between: the labelled rail and the icon rail.
const double _kRailExpandedWidth = 236;
const double _kRailCollapsedWidth = 74;

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.user,
    required this.itemKeys,
    required this.unreadMessages,
    required this.newIndices,
    required this.destinations,
    required this.selectedIndex,
    required this.progress,
    required this.pinned,
    required this.onSelect,
    required this.onOpenProfile,
    required this.onOpenSettings,
    required this.onOpenHelp,
    required this.onOpenNotifications,
    required this.onNotificationsPopoverChanged,
    required this.onTogglePin,
  });

  final AppUser user;

  /// One anchor key per destination, used to point the first-visit tip at the
  /// matching rail item.
  final List<GlobalKey> itemKeys;
  final int unreadMessages;
  final Set<int> newIndices;
  final List<_Destination> destinations;
  final int selectedIndex;

  /// Account-menu actions, kept out of [destinations] so the rail stays short.
  final VoidCallback onOpenProfile;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenHelp;
  final VoidCallback onOpenNotifications;

  /// Tells the shell when the rail bell's popover opens or closes so an
  /// unpinned rail stays expanded beneath it.
  final ValueChanged<bool> onNotificationsPopoverChanged;

  /// `0` is the slim icon rail, `1` the fully labelled rail. Labels are
  /// revealed from this value, so rows never switch to a smaller layout.
  final double progress;
  final bool pinned;
  final ValueChanged<int> onSelect;
  final VoidCallback onTogglePin;

  static const RailMetrics _metrics = RailMetrics(
    collapsedWidth: _kRailCollapsedWidth,
    expandedWidth: _kRailExpandedWidth,
    iconSize: 21,
    rowVerticalPadding: 11,
    labelGap: TabangSpace.sm,
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _buildBrand(context),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(
              horizontal: RailMetrics.listPadding,
              vertical: TabangSpace.xs,
            ),
            itemCount: destinations.length,
            itemBuilder: (context, i) => _buildItem(context, i),
          ),
        ),
        // Notifications live above the profile card rather than inside the
        // account menu: the bell stays visible with its count in both states.
        Padding(
          padding: const EdgeInsets.only(bottom: TabangSpace.xs),
          child: NotificationBellButton(
            user: user,
            onOpen: onOpenNotifications,
            expanded: progress > 0,
            progress: progress,
            metrics: _metrics,
            onPopoverVisibilityChanged: onNotificationsPopoverChanged,
          ),
        ),
        _buildProfile(context),
      ],
    );
  }

  /// Brand stays one 44 px row in both states. The pin appears only with the
  /// expanded rail (inline beside the wordmark), so the slim rail has no extra
  /// control row and the destinations never move vertically when it opens.
  Widget _buildBrand(BuildContext context) {
    final p = progress.clamp(0.0, 1.0);
    const logoSize = 44.0;
    const pinSize = 32.0;
    const left = _kRailCollapsedWidth / 2 - logoSize / 2;
    const wordWidth =
        _kRailExpandedWidth -
        left -
        logoSize -
        kTabangWordmarkGap -
        pinSize -
        TabangSpace.sm -
        TabangSpace.xs;
    return Padding(
      padding: const EdgeInsets.only(
        top: TabangSpace.md,
        bottom: TabangSpace.sm,
      ),
      child: SizedBox(
        // The two wordmark lines need 40 px; the 44 px mark is centred in the
        // same row in both rail states.
        height: 44,
        child: Stack(
          alignment: Alignment.centerLeft,
          children: [
            const Positioned(left: left, child: TabangLogo(size: 44)),
            if (p > 0)
              Positioned(
                left: left + logoSize + kTabangWordmarkGap,
                top: 0,
                bottom: 0,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: railReveal(
                    progress: p,
                    width: wordWidth,
                    height: logoSize,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'TABANG',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                            color: context.textColor,
                          ),
                        ),
                        Text(
                          'Digos City',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: context.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (p > 0)
              Positioned(
                right: TabangSpace.xs,
                child: Opacity(
                  opacity: railLabelOpacity(p),
                  child: IconButton(
                    tooltip: pinned ? 'Unpin sidebar' : 'Pin sidebar',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: pinSize,
                      height: pinSize,
                    ),
                    icon: Icon(
                      pinned ? Icons.push_pin : Icons.push_pin_outlined,
                      size: 17,
                      color: pinned ? TabangColors.crimson : context.textMuted,
                    ),
                    onPressed: onTogglePin,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildItem(BuildContext context, int index) {
    final destination = destinations[index];
    final selected = index == selectedIndex;
    final primary = Theme.of(context).colorScheme.primary;
    final icon = index == 4
        ? _UnreadBadge(count: unreadMessages)
        : (newIndices.contains(index) ? const _NewDot() : null);
    return RailNavItem(
      anchorKey: itemKeys[index],
      metrics: _metrics,
      progress: progress,
      label: destination.label,
      icon: selected ? destination.activeIcon : destination.icon,
      selected: selected,
      selectedFill: context.isDark
          ? const Color(0xFF4A1C18)
          : TabangColors.crimsonSoft,
      selectedForeground: primary,
      foreground: context.textMuted,
      labelColor: selected ? primary : context.textColor,
      accent: primary,
      labelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
      selectedLabelStyle: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w700,
      ),
      onTap: () => onSelect(index),
      decorateIcon: switch (icon) {
        _UnreadBadge(:final count) => (child) => _UnreadBadge(
          count: count,
          child: child,
        ),
        _NewDot() => (child) => _NewDot(child: child),
        _ => null,
      },
    );
  }

  Widget _buildProfile(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        RailMetrics.listPadding,
        0,
        RailMetrics.listPadding,
        TabangSpace.sm,
      ),
      child: PopupMenuButton<String>(
        tooltip: 'Account',
        position: PopupMenuPosition.under,
        onSelected: (value) async {
          switch (value) {
            case 'profile':
              onOpenProfile();
            case 'settings':
              onOpenSettings();
            case 'help':
              onOpenHelp();
            case 'signout':
              if (await confirmAction(
                context,
                title: 'Sign out?',
                message: 'You will need to sign in again to continue.',
                confirmLabel: 'Sign out',
                destructive: true,
              )) {
                TabangRepository.instance.signOut();
              }
          }
        },
        itemBuilder: (context) => accountMenuItems(context, user),
        child: Material(
          color: context.surfaceAlt,
          borderRadius: BorderRadius.circular(TabangRadius.sm),
          child: RailProfileBody(
            metrics: _metrics,
            progress: progress,
            avatarSize: 32,
            avatar: ClipOval(
              child: TabangPhoto(
                user.photoAsset,
                semanticLabel: '${user.alias} profile illustration',
                creditLabel: user.alias,
                fallbackIcon: Icons.person_outline,
                fallbackIconSize: 16,
              ),
            ),
            title: user.alias,
            subtitle: user.role.label,
            titleStyle: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: context.textColor,
            ),
            subtitleStyle: TextStyle(fontSize: 12, color: context.textMuted),
          ),
        ),
      ),
    );
  }
}

/// Account menu shared by the phone header and the sidebar profile card.
///
/// The old popup was four bare text rows, so it never showed *who* was signed
/// in. This opens with the identity — now itself a clickable row that opens
/// Profile, replacing the separate Profile entry — then keeps one icon + label
/// per action and ends with a destructive sign-out behind a divider.
List<PopupMenuEntry<String>> accountMenuItems(
  BuildContext context,
  AppUser user, {

  /// Phone-only: the bottom bar's pin moved off the header and into this menu.
  bool? navPinned,
}) {
  return [
    PopupMenuItem<String>(
      value: 'profile',
      // Taller than the old 72 so the position line and the email line both
      // fit even when a long role label wraps.
      height: 84,
      child: Row(
        children: [
          ClipOval(
            child: SizedBox(
              width: 42,
              height: 42,
              child: TabangPhoto(
                user.photoAsset,
                semanticLabel: '${user.alias} profile illustration',
                creditLabel: user.alias,
                fallbackIcon: Icons.person_outline,
                fallbackIconSize: 20,
              ),
            ),
          ),
          const SizedBox(width: TabangSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  user.fullName,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
                // The position gets its own line so it is never ellipsised;
                // the email moves below it and may shorten if space is tight.
                Text(
                  user.role.label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: context.textMuted,
                  ),
                ),
                Text(
                  user.email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: context.textMuted),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right, size: 18, color: context.textMuted),
        ],
      ),
    ),
    const PopupMenuDivider(),
    _accountItem(
      context,
      value: 'settings',
      icon: Icons.settings_outlined,
      label: 'Settings',
    ),
    _accountItem(
      context,
      value: 'help',
      icon: Icons.help_outline,
      label: 'About & Help',
    ),
    if (navPinned != null)
      _accountItem(
        context,
        value: 'pin',
        icon: navPinned ? Icons.push_pin : Icons.push_pin_outlined,
        label: navPinned ? 'Unpin bottom bar' : 'Pin bottom bar',
      ),
    const PopupMenuDivider(),
    _accountItem(
      context,
      value: 'signout',
      icon: Icons.logout,
      label: 'Sign out',
      danger: true,
    ),
  ];
}

PopupMenuItem<String> _accountItem(
  BuildContext context, {
  required String value,
  required IconData icon,
  required String label,
  bool danger = false,
}) {
  final color = danger ? TabangColors.danger : context.textColor;
  return PopupMenuItem<String>(
    value: value,
    height: 44,
    child: Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 12),
        Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    ),
  );
}
