import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/repository.dart';
import '../../theme.dart';
import '../../widgets/account_warning.dart';
import '../../widgets/animated_background.dart';
import '../../widgets/common.dart';
import '../../widgets/layout.dart';
import '../../widgets/notification_bell.dart';
import '../../widgets/onboarding.dart';
import '../../widgets/rail.dart';
import '../../widgets/shell_navigation.dart';
import '../../widgets/photo.dart';
import '../donor/donor_shell.dart' show accountMenuItems;
import '../shared/about_help_page.dart';
import '../shared/profile_page.dart';
import '../shared/settings_page.dart';
import '../shared/user_notifications_page.dart';
import '../donor/chat_page.dart';
import 'admin_overview.dart';
import 'operations_workspace_page.dart';
import 'user_management_page.dart';

/// Navigation shell for clinical staff and administrators.
class AdminShell extends StatefulWidget {
  const AdminShell({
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

  /// Whether the desktop rail stays pinned open. Owned by the root app.
  final bool railPinned;
  final ValueChanged<bool>? onRailPinnedChanged;

  /// Text size chosen in Settings (1.0 = default). Owned by the root app,
  /// which applies it around the navigator; the shell only passes it through
  /// to the Settings page.
  final double textScale;
  final ValueChanged<double>? onTextScaleChanged;

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell>
    with ShellNavigation<AdminShell> {
  final TabangRepository _repo = TabangRepository.instance;

  int _index = 0;

  /// Mirrors [AdminShell.railPinned] when the shell is embedded without a
  /// preference owner.
  late bool _pinned = widget.railPinned;

  OperationSection _operationsSection = OperationSection.map;

  /// Bumped when Overview asks Operations -> Inventory to show one request.
  int _requestFocusToken = 0;
  String? _requestFocusId;
  final _operationKeys = List.generate(
    OperationSection.values.length,
    (_) => GlobalKey(),
  );

  @override
  int get activeDestination => _index;
  @override
  int get messagesDestination => 2;
  @override
  AppUser get navigationUser => _repo.userById(widget.user.id) ?? widget.user;
  @override
  List<int> get phoneIndices => _phoneIndices;
  @override
  Map<int, String> get tourKeys => _tourKeys;

  /// Opens an account-menu page that is deliberately not a rail destination.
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

  /// Opens the owner-only notification inbox for the signed-in staff member.
  void _openNotifications() {
    _pushPage('Notifications', UserNotificationsPage(user: widget.user));
  }

  /// About & Help is pushed *above* the shell, so re-selecting a rail entry only
  /// swaps the IndexedStack underneath it and the visible page never changes.
  /// Pop back to the shell first, then select Messages.
  void _openMessagesFromPushedPage() {
    final navigator = Navigator.of(context);
    navigator.popUntil((route) => route.isFirst);
    _openMessages();
  }

  /// "Open welcome guide" → "Start exploring" in About & Help: pop back to the
  /// shell, turn the first-visit tab tips back on and land on Overview (the
  /// staff shell's first tab), where its pointing tutorial shows straight
  /// away. Every other tab shows its tip again on its next first visit.
  void _replayTutorialsFromPushedPage() {
    Navigator.of(context).popUntil((route) => route.isFirst);
    _replayTutorials();
  }

  void _replayTutorials() {
    final user = _repo.userById(widget.user.id) ?? widget.user;
    _repo.resetTabTours(user.id);
    _select(0);
  }

  /// Switches to the Messages tab, optionally opening one conversation. The
  /// Users page sends staff here instead of pushing its own chat screen, so the
  /// Messages tab and the User row share a single UI.
  void _openMessages({String? threadId}) {
    dismissTip();
    _repo.markTabSeen(widget.user.id, 'messages');
    setState(() {
      _index = 2;
      resetNavigation();
      // A fresh key forces a new ChatPage state, so the deep link reliably
      // selects the thread even if the tab was already open.
      _chatKey = UniqueKey();
      _pages[2] = ChatPage(
        key: _chatKey,
        user: widget.user,
        allowNewConversation: true,
        initialThreadId: threadId,
      );
    });
    maybeTour(2);
  }

  /// Opens Messages on the conversation with [otherUserId], starting one if
  /// there is none yet. Used by the staff donor list and the Users page.
  void _openMessagesWith(String otherUserId) {
    final thread = _repo.startConversation(
      initiatorId: widget.user.id,
      otherId: otherUserId,
    );
    if (thread == null) return;
    _openMessages(threadId: thread.id);
  }

  /// Key of the live Messages page; replaced on every deep link.
  Key _chatKey = UniqueKey();

  /// Pages created so far, kept alive across tab switches so filters, scroll
  /// positions and form state survive navigation.
  final Map<int, Widget> _pages = {};

  @override
  List<GlobalKey> get sidebarItemKeys => [
    _mainKeys[0],
    _operationKeys[_operationsSection.index],
    _mainKeys[2],
    _mainKeys[3],
  ];
  final _mainKeys = List.generate(_destinations.length, (_) => GlobalKey());

  @override
  void initState() {
    super.initState();
    _repo.addListener(_refresh);
    _pages[0] = _buildPage(0);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      // Overview is already on screen at startup, so its dot would never
      // clear otherwise.
      _repo.markTabSeen(widget.user.id, 'overview');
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
  void didUpdateWidget(AdminShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (shellUserChanged(oldWidget.user, widget.user)) {
      _pages
        ..clear()
        ..[_index] = _buildPage(_index);
    } else {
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

  void _select(int index, {OperationSection? section}) {
    dismissTip();
    final tabKey = _tabKeys[index];
    if (tabKey != null) _repo.markTabSeen(widget.user.id, tabKey);
    setState(() {
      _index = index;
      resetNavigation();
      if (section != null && _operationsSection != section) {
        _operationsSection = section;
        _pages.remove(1);
      }
      _pages.putIfAbsent(index, () => _buildPage(index));
    });
    maybeTour(index);
  }

  /// First-visit tutorial key for each destination.
  static const Map<int, String> _tourKeys = {
    0: 'overview',
    1: 'operations',
    2: 'messages',
    3: 'users',
  };

  void _openSection(OperationSection section) => _select(1, section: section);

  /// Opens Operations -> Inventory on its Requests tab. A non-null
  /// [requestId] scrolls to and highlights that request; null just opens the
  /// queue on the Requests tab rather than the Blood units tab.
  void _openRequests(String? requestId) {
    _requestFocusId = requestId;
    _requestFocusToken++;
    _select(1, section: OperationSection.inventory);
  }

  Future<void> _selectPhone(int index) async {
    if (index != 1) return _select(index);
    dismissTip();
    final choice = await showModalBottomSheet<OperationSection>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(left: 16, bottom: 8),
                child: Text(
                  'Operations',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ),
              for (final section in OperationSection.values)
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(TabangRadius.md),
                  ),
                  selectedTileColor: sheet.surfaceAlt,
                  selected: _index == 1 && _operationsSection == section,
                  leading: Icon(section.icon),
                  title: Text(section.label),
                  trailing: _index == 1 && _operationsSection == section
                      ? const Icon(Icons.check_rounded)
                      : null,
                  onTap: () => Navigator.pop(sheet, section),
                ),
            ],
          ),
        ),
      ),
    );
    if (mounted && choice != null) _openSection(choice);
  }

  static const _destinations = <_Destination>[
    _Destination('Overview', Icons.dashboard_outlined, Icons.dashboard),
    _Destination(
      'Operations',
      Icons.grid_view_outlined,
      Icons.grid_view_rounded,
    ),
    _Destination('Messages', Icons.forum_outlined, Icons.forum),
    // Moderation is a tab inside Users, so staff warn or suspend an account
    // where they see it instead of in a second sidebar destination.
    _Destination('Users', Icons.people_outline, Icons.people),
  ];

  /// Bottom-bar slots on phones and small tablets.
  static const _phoneIndices = <int>[0, 1, 2, 3];

  /// Repository "new activity" surface behind each destination. Messages keep
  /// their own unread counter instead.
  static const Map<int, String> _tabKeys = {
    0: 'overview',
    1: 'operations',
    3: 'users',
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

  Widget _destinationIcon(
    int index, {
    required bool active,
    required int unreadMessages,
    required Set<int> newIndices,
  }) {
    final icon = Icon(
      active ? _destinations[index].activeIcon : _destinations[index].icon,
    );
    if (index == 2) {
      return _UnreadBadge(count: unreadMessages, child: icon);
    }
    if (newIndices.contains(index)) return _NewDot(child: icon);
    return icon;
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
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

    // Staff and admins on a phone get the same bottom-bar shell as community
    // users; the 68 px icon rail was unusable on a 390 px screen.
    if (compact) {
      return Scaffold(
        body: TabangAnimatedBackground(
          child: SafeArea(
            child: Column(
              children: [
                _AdminPhoneHeader(
                  user: widget.user,
                  navPinned: navPinned,
                  onToggleNavPin: toggleNavPin,
                  onOpenProfile: _openProfile,
                  onOpenSettings: _openSettings,
                  onOpenHelp: _openHelp,
                  onOpenNotifications: _openNotifications,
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
                                      _selectPhone(_phoneIndices[slot]),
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
                              key: const ValueKey('adminPhoneNavScrollbar'),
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
        child: ShellRailLayout(
          pinned: _pinned,
          slim: widget.compactNav,
          collapsedWidth: _kAdminRailCollapsedWidth,
          expandedWidth: _kAdminRailExpandedWidth,
          color: context.isDark
              ? TabangColors.darkSurface
              : TabangColors.crimsonDark,
          onSlideEnd: refreshTipPosition,
          railBuilder: (progress, onPopoverChanged) => _AdminSidebar(
            user: widget.user,
            itemKeys: sidebarItemKeys,
            operationKeys: _operationKeys,
            section: _operationsSection,
            onOpenSection: _openSection,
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
    );
  }

  int get _repoUnreadCount =>
      TabangRepository.instance.unreadMessageCountFor(widget.user.id);

  Widget _buildPage(int index) {
    switch (index) {
      case 0:
        return AdminOverviewPage(
          user: widget.user,
          onOpenInventory: () => _openSection(OperationSection.inventory),
          onOpenRequest: _openRequests,
        );
      case 1:
        return OperationsWorkspacePage(
          user: widget.user,
          initialSection: _operationsSection,
          onSectionChanged: _openSection,
          onOpenUsers: () => _select(3),
          onOpenMessages: _openMessagesWith,
          requestFocusToken: _requestFocusToken,
          requestFocusId: _requestFocusId,
        );
      case 2:
        return ChatPage(
          key: _chatKey,
          user: widget.user,
          allowNewConversation: true,
        );
      case 3:
        return UserManagementPage(
          currentUser: widget.user,
          onOpenMessages: (threadId) => _openMessages(threadId: threadId),
        );
      default:
        return AdminOverviewPage(
          user: widget.user,
          onOpenInventory: () => _openSection(OperationSection.inventory),
          onOpenRequest: _openRequests,
        );
    }
  }
}

class _Destination {
  const _Destination(this.label, this.icon, this.activeIcon);
  final String label;
  final IconData icon;
  final IconData activeIcon;
}

/// Small unread counter shared by the staff rail and bottom bar.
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

/// Compact identity bar for staff on phones: brand, identity and the account
/// menu, matching the community shell's header.
class _AdminPhoneHeader extends StatelessWidget {
  const _AdminPhoneHeader({
    required this.user,
    required this.navPinned,
    required this.onToggleNavPin,
    required this.onOpenProfile,
    required this.onOpenSettings,
    required this.onOpenHelp,
    required this.onOpenNotifications,
  });

  final AppUser user;
  final bool navPinned;
  final VoidCallback onToggleNavPin;
  final VoidCallback onOpenProfile;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenHelp;
  final VoidCallback onOpenNotifications;

  @override
  Widget build(BuildContext context) {
    return Container(
      // A 58 px baseline, not a hard height: the identity is one scaled line
      // now, and the 52 px mark plus its dark-mode white plate is 60 px tall,
      // so the bar grows by a couple of pixels instead of clipping the plate.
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
          // The identity never widens the row: the alias and position share a
          // single scaled line, so the role stays readable in full on a phone.
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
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
                    letterSpacing: -0.2,
                    color: context.textColor,
                  ),
                ),
                // The alias and the position share one line. A scale-down
                // FittedBox shrinks the pair on a 360 px phone instead of
                // ellipsising it or wrapping to a second line, so the full
                // position ("System Administrator") still reads.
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
          NotificationBellButton(user: user, onOpen: onOpenNotifications),
          const SizedBox(width: TabangSpace.md),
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
const double _kAdminRailExpandedWidth = 232;
const double _kAdminRailCollapsedWidth = 68;

class _AdminSidebar extends StatelessWidget {
  const _AdminSidebar({
    required this.user,
    required this.itemKeys,
    required this.operationKeys,
    required this.section,
    required this.onOpenSection,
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
  final List<GlobalKey> itemKeys, operationKeys;
  final OperationSection section;
  final ValueChanged<OperationSection> onOpenSection;
  final int unreadMessages;
  final Set<int> newIndices;
  final List<_Destination> destinations;
  final int selectedIndex;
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
    collapsedWidth: _kAdminRailCollapsedWidth,
    expandedWidth: _kAdminRailExpandedWidth,
    iconSize: 19,
    rowVerticalPadding: 10,
    labelGap: TabangSpace.md,
  );

  @override
  Widget build(BuildContext context) {
    final p = progress.clamp(0.0, 1.0);
    const markSize = 34.0;
    const left = _kAdminRailCollapsedWidth / 2 - markSize / 2;
    const pinSize = 32.0;
    const wordWidth =
        _kAdminRailExpandedWidth -
        left -
        markSize -
        TabangSpace.md -
        pinSize -
        TabangSpace.sm -
        TabangSpace.xs;
    return Column(
      children: [
        // Brand stays one 34 px row in both states. The pin appears only with
        // the expanded rail (inline beside the wordmark), so the slim rail has
        // no extra control row and the destinations never move vertically when
        // it opens.
        Padding(
          padding: const EdgeInsets.only(
            top: TabangSpace.md,
            bottom: TabangSpace.sm,
          ),
          child: SizedBox(
            // Two lines of wordmark need 41 px; the 34 px mark stays centred
            // in the same row in both rail states.
            height: 42,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Positioned(
                  left: left,
                  child: Container(
                    width: markSize,
                    height: markSize,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(TabangRadius.xs),
                    ),
                    child: const Icon(
                      Icons.health_and_safety,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                ),
                if (p > 0)
                  Positioned(
                    left: left + markSize + TabangSpace.md,
                    top: 0,
                    bottom: 0,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: railReveal(
                        progress: p,
                        width: wordWidth,
                        height: 42,
                        child: const Column(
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
                                color: Colors.white,
                              ),
                            ),
                            Text(
                              'Chapter console',
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.white70,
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
                          width: 32,
                          height: 32,
                        ),
                        icon: Icon(
                          pinned ? Icons.push_pin : Icons.push_pin_outlined,
                          size: 17,
                          color: Colors.white70,
                        ),
                        onPressed: onTogglePin,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(
              horizontal: RailMetrics.listPadding,
              vertical: TabangSpace.xs,
            ),
            itemCount: destinations.length,
            itemBuilder: (context, i) => i != 1
                ? _buildItem(i)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // The hairline between Overview and Operations stays in
                      // both rail states; only the group heading is hidden in
                      // the slim rail. Keeping one 36 px box means the items
                      // below do not move while the rail expands.
                      SizedBox(
                        height: 36,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Divider(height: 1, color: Colors.white24),
                            if (p > 0) ...[
                              const SizedBox(height: 6),
                              Padding(
                                padding: EdgeInsets.only(
                                  left: _metrics.leading,
                                ),
                                child: railReveal(
                                  progress: p,
                                  width:
                                      _metrics.contentWidth +
                                      _metrics.iconSize +
                                      _metrics.labelGap,
                                  height: 20,
                                  child: const Text(
                                    'Operations',
                                    maxLines: 1,
                                    softWrap: false,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: .6,
                                      color: Colors.white70,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      for (final page in OperationSection.values)
                        _buildItem(i, page),
                      const Divider(height: 24, color: Colors.white24),
                    ],
                  ),
          ),
        ),
        // Bell above the identity card: always visible on the console, with a
        // light badge that reads against the deep crimson rail.
        Padding(
          padding: const EdgeInsets.only(bottom: TabangSpace.xs),
          child: NotificationBellButton(
            user: user,
            onOpen: onOpenNotifications,
            expanded: p > 0,
            progress: p,
            metrics: _metrics,
            onDarkSurface: true,
            onPopoverVisibilityChanged: onNotificationsPopoverChanged,
          ),
        ),
        Padding(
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
              color: Colors.white.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(TabangRadius.sm),
              child: RailProfileBody(
                metrics: _metrics,
                progress: p,
                avatarSize: 30,
                avatar: ClipOval(
                  child: TabangPhoto(
                    user.photoAsset,
                    semanticLabel: '${user.alias} profile photo',
                    creditLabel: user.alias,
                    fallbackIcon: Icons.person_outline,
                    fallbackIconSize: 15,
                  ),
                ),
                title: user.alias,
                subtitle: user.role.label,
                titleStyle: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
                subtitleStyle: const TextStyle(
                  fontSize: 12,
                  color: Colors.white70,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildItem(int index, [OperationSection? page]) {
    final destination = page == null
        ? destinations[index]
        : _Destination(page.label, page.icon, page.activeIcon);
    final selected =
        index == selectedIndex && (page == null || page == section);
    final icon = index == 2
        ? _UnreadBadge(count: unreadMessages)
        : (newIndices.contains(index) &&
                  (page == null || page == OperationSection.map)
              ? const _NewDot()
              : null);
    return RailNavItem(
      anchorKey: page == null ? itemKeys[index] : operationKeys[page.index],
      metrics: _metrics,
      progress: progress,
      label: destination.label,
      icon: selected ? destination.activeIcon : destination.icon,
      selected: selected,
      selectedFill: Colors.white.withValues(alpha: 0.16),
      selectedForeground: Colors.white,
      foreground: Colors.white70,
      labelColor: selected ? Colors.white : Colors.white70,
      accent: Colors.white,
      labelStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
      selectedLabelStyle: const TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w700,
      ),
      onTap: page == null ? () => onSelect(index) : () => onOpenSection(page),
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
}
