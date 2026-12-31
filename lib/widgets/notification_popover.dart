import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/notifications.dart';
import '../core/repository.dart';
import '../theme.dart';
import 'common.dart';

/// Shared colour identity for a notification kind, used by the bell popover
/// and the full inbox so an icon never changes colour between the two.
(Color tint, Color foreground) notificationTone(
  BuildContext context,
  NotificationKind kind,
) {
  final dark = context.isDark;
  Color soft(Color light, Color fallbackDark) => dark ? fallbackDark : light;
  switch (kind) {
    case NotificationKind.warning:
    case NotificationKind.request:
    case NotificationKind.application:
    case NotificationKind.report:
      return (
        soft(
          TabangColors.crimsonSoft,
          TabangColors.crimson.withValues(alpha: 0.22),
        ),
        dark ? TabangColors.brandOnDark : TabangColors.crimson,
      );
    case NotificationKind.drive:
      return (
        soft(TabangColors.goldSoft, TabangColors.gold.withValues(alpha: 0.24)),
        dark ? TabangColors.warningOnDark : const Color(0xFF7A5208),
      );
    case NotificationKind.stock:
      return (
        context.warningBg,
        dark ? TabangColors.warningOnDark : TabangColors.warning,
      );
    case NotificationKind.message:
      return (
        context.infoBg,
        dark ? TabangColors.infoOnDark : TabangColors.info,
      );
    case NotificationKind.account:
    case NotificationKind.system:
      return (
        soft(TabangColors.tealSoft, TabangColors.teal.withValues(alpha: 0.28)),
        dark ? const Color(0xFF8FD3C8) : TabangColors.teal,
      );
  }
}

/// Short human label for a notification kind.
String notificationKindLabel(NotificationKind kind) {
  switch (kind) {
    case NotificationKind.warning:
      return 'Account warning';
    case NotificationKind.account:
      return 'Account';
    case NotificationKind.request:
      return 'Blood request';
    case NotificationKind.application:
      return 'Donor registration';
    case NotificationKind.message:
      return 'Messages';
    case NotificationKind.drive:
      return 'Blood drive';
    case NotificationKind.stock:
      return 'Blood stock';
    case NotificationKind.report:
      return 'Moderation';
    case NotificationKind.system:
      return 'System';
  }
}

/// True when [item] matches every whitespace-separated term in [query].
///
/// Title, body, kind label and the popover's group name are searched so
/// "critical stock", "REQ-010" or "important" all find their rows.
bool notificationMatches(AppNotification item, String query) {
  final terms = query
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((term) => term.isNotEmpty)
      .toList(growable: false);
  if (terms.isEmpty) return true;
  final haystack =
      '${item.title} ${item.body} ${notificationKindLabel(item.kind)} '
              '${item.isImportant ? 'important' : 'more notifications'}'
          .toLowerCase();
  return terms.every(haystack.contains);
}

/// Rounded search field shared by the bell popover and the full inbox, so
/// search looks and behaves the same in both places.
class NotificationSearchField extends StatelessWidget {
  const NotificationSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
    this.hintText = 'Search notifications',
    this.fieldKey,
    this.clearKey,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final String hintText;
  final Key? fieldKey;
  final Key? clearKey;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    final accent = dark ? const Color(0xFFFFB4A8) : TabangColors.crimson;
    // Light mode keeps the field solid white with a clear outline so it stands
    // out on tinted cards and page backgrounds. Dark mode uses a raised slate.
    final filled = dark
        ? const Color(0xFF242226).withValues(alpha: 0.92)
        : Colors.white;
    final outline = dark
        ? Colors.white.withValues(alpha: 0.2)
        : const Color(0xFFD3D0CF);
    final radius = BorderRadius.circular(TabangRadius.sm);
    return TextField(
      key: fieldKey,
      controller: controller,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      cursorColor: accent,
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: context.textColor,
      ),
      decoration: InputDecoration(
        hintText: hintText,
        hintStyle: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
          color: context.textMuted,
        ),
        isDense: true,
        filled: true,
        fillColor: filled,
        border: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: outline, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: outline, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: accent, width: 1.6),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 11,
        ),
        prefixIcon: Padding(
          padding: const EdgeInsets.only(left: 2),
          child: Icon(Icons.search_rounded, size: 20, color: accent),
        ),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 38,
          minHeight: 40,
        ),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                key: clearKey,
                tooltip: 'Clear search',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close_rounded, size: 18, color: accent),
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
              ),
        suffixIconConstraints: const BoxConstraints(
          minWidth: 36,
          minHeight: 36,
        ),
      ),
    );
  }
}

/// Full text of one notification, shown in a dialog.
///
/// The bell popover and the inbox list only show a title and its meta line so
/// the list stays compact; tapping a row marks it read and opens this dialog
/// with the complete message.
Future<void> showNotificationDetails(
  BuildContext context,
  AppNotification item,
) {
  final (tint, foreground) = notificationTone(context, item.kind);
  final meta = <String>[
    if (item.isImportant) 'Important',
    if (item.createdAt != null) formatRelative(item.createdAt!),
    notificationKindLabel(item.kind),
  ].join(' · ');
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => TabangDialog(
      title: item.title,
      subtitle: meta,
      icon: item.icon,
      iconBackground: tint,
      iconColor: foreground,
      maxWidth: 440,
      actions: TabangDialogActions(
        trailing: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
      child: Text(
        item.body,
        style: TextStyle(
          fontSize: 15,
          height: 1.5,
          color: dialogContext.textColor,
        ),
      ),
    ),
  );
}

/// Opens the compact notification popover anchored to the bell.
///
/// The tray lists **unread** notifications plus pinned ones; opening one marks
/// it read (so it leaves the tray) while keeping the popover open beneath the
/// details dialog. Pinned and Important rows scroll in their own area, sized
/// so five rows are visible before it scrolls. More notifications sits below
/// as a dropdown with its own scroll; Clear dismisses those rows from the tray
/// without marking them read. Mark all read and the other read-state actions
/// live in the full inbox (See all notifications).
Future<void> showNotificationPopover(
  BuildContext context, {
  required AppUser user,
  required Rect anchor,
  required VoidCallback onOpenInbox,
}) async {
  final dark = context.isDark;
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close notifications',
    barrierColor: Colors.black.withValues(alpha: dark ? 0.5 : 0.18),
    transitionDuration: const Duration(milliseconds: 170),
    pageBuilder: (dialogContext, _, _) => _NotificationPopover(
      anchor: anchor,
      user: user,
      onOpenInbox: onOpenInbox,
    ),
    transitionBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      // Slide only. Fading the whole card let the page underneath show
      // through while it opened, which read as a translucent popover.
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, -0.025),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      );
    },
  );
}

class _NotificationPopover extends StatefulWidget {
  const _NotificationPopover({
    required this.anchor,
    required this.user,
    required this.onOpenInbox,
  });

  final Rect anchor;
  final AppUser user;
  final VoidCallback onOpenInbox;

  @override
  State<_NotificationPopover> createState() => _NotificationPopoverState();
}

class _NotificationPopoverState extends State<_NotificationPopover> {
  final TabangRepository _repo = TabangRepository.instance;
  final NotificationReadStore _store = NotificationReadStore.instance;

  /// Important (and pinned) rows scroll in their own area; the More
  /// notifications dropdown below has a second, separate scroll.
  final ScrollController _importantScroll = ScrollController();
  final ScrollController _moreScroll = ScrollController();
  final TextEditingController _search = TextEditingController();
  String _query = '';
  bool _moreExpanded = false;

  /// Budget for five ordinary rows; longer titles grow inside the scrollable
  /// list rather than losing the words that distinguish one update from another.
  static const double _minRowHeight = 58;
  static const double _sectionHeight = 32;
  static const int _visibleRows = 5;

  @override
  void initState() {
    super.initState();
    _repo.addListener(_refresh);
    _store.addListener(_refresh);
    // With pinned or important rows above, More notifications starts closed
    // so the tray leads with what needs attention. When the general updates
    // are the only rows, open the dropdown so the tray is never just a header.
    _moreExpanded = !_hasTopItems();
  }

  @override
  void dispose() {
    _repo.removeListener(_refresh);
    _store.removeListener(_refresh);
    _importantScroll.dispose();
    _moreScroll.dispose();
    _search.dispose();
    super.dispose();
  }

  bool _hasTopItems() {
    final user = _repo.userById(widget.user.id) ?? widget.user;
    final items = buildNotifications(user, _repo);
    return items.any(
      (item) =>
          _store.isPinned(user.id, item.id) ||
          (item.isImportant &&
              _store.isUnread(user.id, item) &&
              !_store.isClearedFromTray(user.id, item.id)),
    );
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _setQuery(String value) {
    setState(() => _query = value);
    if (_importantScroll.hasClients) _importantScroll.jumpTo(0);
    if (_moreScroll.hasClients) _moreScroll.jumpTo(0);
  }

  void _clearSearch() {
    _search.clear();
    _setQuery('');
  }

  /// Marks the row read (removing it from the unread tray) and opens its
  /// details above the still-open popover.
  Future<void> _openItem(AppNotification item) async {
    FocusScope.of(context).unfocus();
    _store.markRead(widget.user.id, item.id);
    await showNotificationDetails(context, item);
  }

  /// Dismisses the general updates from this tray only. They stay unread, so
  /// the full inbox still lists them and Mark all read there still applies.
  void _clearMore(AppUser user, List<AppNotification> general) {
    FocusScope.of(context).unfocus();
    _store.clearFromTray(user.id, general.map((item) => item.id));
    if (_moreExpanded) setState(() => _moreExpanded = false);
  }

  void _openInbox() {
    Navigator.of(context).pop();
    widget.onOpenInbox();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final usableHeight = math.max(280.0, size.height - keyboard);
    const margin = 12.0;
    final width = math.min(392.0, size.width - margin * 2);
    // A bell on the left (the staff console sidebar) opens its card to the
    // right; a bell in a top header opens it below, right-aligned to the bell.
    final beside = widget.anchor.center.dx < size.width * 0.35;
    var left = beside ? widget.anchor.right + 12 : widget.anchor.right - width;
    left = left.clamp(margin, math.max(margin, size.width - width - margin));
    final maxHeight = math.min(556.0, usableHeight - margin * 2);
    var top = beside ? widget.anchor.top - 8 : widget.anchor.bottom + 10;
    top = top.clamp(
      margin,
      math.max(margin, usableHeight - maxHeight - margin),
    );

    final user = _repo.userById(widget.user.id) ?? widget.user;
    final items = buildNotifications(user, _repo);
    final unreadItems = items
        .where((item) => _store.isUnread(user.id, item))
        .toList(growable: false);
    // The tray keeps unread notifications plus anything the reader pinned, so
    // a starred update stays within reach even after it has been read. Unread
    // rows cleared with Clear stay unread in the inbox and only return here
    // when pinned or explicitly marked unread again.
    final trayItems = items
        .where(
          (item) =>
              _store.isPinned(user.id, item.id) ||
              (_store.isUnread(user.id, item) &&
                  !_store.isClearedFromTray(user.id, item.id)),
        )
        .toList(growable: false);
    final clearedAny = items.any(
      (item) => _store.isClearedFromTray(user.id, item.id),
    );
    final matching = trayItems
        .where((item) => notificationMatches(item, _query))
        .toList(growable: false);
    final pinned = matching
        .where((item) => _store.isPinned(user.id, item.id))
        .toList(growable: false);
    final unpinned = matching
        .where((item) => !_store.isPinned(user.id, item.id))
        .toList(growable: false);
    final important = unpinned
        .where((item) => item.isImportant)
        .toList(growable: false);
    final general = unpinned
        .where((item) => !item.isImportant)
        .toList(growable: false);
    final unread = unreadItems.length;
    final accent = context.isDark
        ? const Color(0xFFFFB4A8)
        : TabangColors.crimson;
    final searching = _query.trim().isNotEmpty;
    // A search opens the dropdown so every matching row is visible.
    final showMore = _moreExpanded || searching;
    final textScale = (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(
      1.0,
      1.6,
    );
    final rowHeight = _minRowHeight * textScale;
    final topSections =
        (pinned.isNotEmpty ? 1 : 0) + (important.isNotEmpty ? 1 : 0);
    final topMaxHeight =
        _sectionHeight * topSections + rowHeight * _visibleRows;
    final moreMaxHeight = rowHeight * _visibleRows;
    final hasTop = pinned.isNotEmpty || important.isNotEmpty;
    final compactHeader = width < 380;

    // Selection wraps the scroll view from the outside: a SelectionArea inside
    // it would win the mouse drag and select text where the user meant to
    // scroll. Up here a vertical drag scrolls the list, while a sideways drag
    // (mouse) or a long press (touch) selects text to copy.
    Widget scrollingList({
      required Key key,
      required ScrollController controller,
      required Widget child,
    }) => SelectionArea(
      child: Scrollbar(
        controller: controller,
        radius: const Radius.circular(8),
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(
            scrollbars: false,
            dragDevices: const {
              PointerDeviceKind.touch,
              PointerDeviceKind.mouse,
              PointerDeviceKind.trackpad,
              PointerDeviceKind.stylus,
              PointerDeviceKind.invertedStylus,
            },
          ),
          // A Column inside a bounded SingleChildScrollView rather than a lazy
          // ListView: the tray is short (unread + pinned), and building every
          // row keeps a search result below the fold in the tree so finders
          // and focus traversal still reach it.
          child: SingleChildScrollView(
            key: key,
            controller: controller,
            primary: false,
            padding: EdgeInsets.zero,
            physics: const AlwaysScrollableScrollPhysics(
              parent: ClampingScrollPhysics(),
            ),
            child: child,
          ),
        ),
      ),
    );

    return Stack(
      children: [
        Positioned(
          left: left,
          top: top,
          width: width,
          child: _PopoverCard(
            key: const ValueKey('notificationPopover'),
            maxHeight: maxHeight,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Tray controls only. Read-state actions (Mark all read, Mark
                // read, Mark unread) live in See all notifications, so this
                // header keeps one compact row with no empty slack to its left.
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
                  child: Row(
                    children: [
                      if (width >= 310 * textScale) ...[
                        Icon(
                          Icons.notifications_rounded,
                          size: 21,
                          color: accent,
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'Notifications',
                              style: TextStyle(
                                fontSize: compactHeader ? 16 : 17.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.25,
                                color: context.textColor,
                              ),
                            ),
                            if (unread > 0)
                              StatusPill(
                                '$unread new',
                                tone: Tone.brand,
                                dense: true,
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      HelpTip(
                        key: const ValueKey('notificationPopoverHelp'),
                        title: 'Notifications',
                        size: compactHeader ? 17 : 18,
                        message:
                            'This tray keeps your unread updates and any notifications you pinned (starred).\n\n'
                            'Pinned — Starred notifications stay at the top, even after they are seen.\n\n'
                            'Important — Updates that need attention scroll in their own list above More notifications.\n\n'
                            'More notifications — Open the dropdown to see general updates. Clear dismisses them from this tray only; they stay unread in See all notifications.\n\n'
                            'Unread — Tapping a row opens it and moves it to Seen in the full inbox.\n\n'
                            'Search — Filters the pinned and unread rows shown in this tray.',
                      ),
                      const SizedBox(width: 16),
                      IconButton(
                        key: const ValueKey('notificationPopoverClose'),
                        tooltip: 'Close notifications',
                        onPressed: () => Navigator.of(context).pop(),
                        constraints: const BoxConstraints.tightFor(
                          width: 36,
                          height: 36,
                        ),
                        padding: EdgeInsets.zero,
                        style: IconButton.styleFrom(
                          backgroundColor: context.surfaceAlt,
                          foregroundColor: context.textColor,
                          side: BorderSide(color: context.border),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          minimumSize: const Size(36, 36),
                        ),
                        icon: const Icon(Icons.close_rounded, size: 19),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                if (trayItems.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                    child: NotificationSearchField(
                      controller: _search,
                      onChanged: _setQuery,
                      hintText: 'Search pinned and unread notifications',
                      fieldKey: const ValueKey('notificationPopoverSearch'),
                      clearKey: const ValueKey(
                        'notificationPopoverClearSearch',
                      ),
                    ),
                  ),
                ],
                if (trayItems.isEmpty)
                  _PopoverEmptyState(
                    icon: clearedAny
                        ? Icons.notifications_off_outlined
                        : Icons.check_circle_outline_rounded,
                    title: clearedAny
                        ? 'Tray cleared'
                        : 'You are all caught up',
                    message: clearedAny
                        ? 'Cleared notifications stay unread in See all '
                              'notifications. New updates will show up here.'
                        : 'New updates will show up here. Seen notifications '
                              'are kept in See all notifications.',
                  )
                else if (matching.isEmpty)
                  _PopoverEmptyState(
                    icon: Icons.search_off_rounded,
                    title: 'No matching notifications',
                    message: searching
                        ? 'Nothing pinned or unread matches “${_query.trim()}”.'
                        : 'Try a different word.',
                    action: searching
                        ? TextButton(
                            key: const ValueKey(
                              'notificationPopoverClearSearchEmpty',
                            ),
                            onPressed: _clearSearch,
                            child: const Text('Clear search'),
                          )
                        : null,
                  )
                else ...[
                  if (hasTop)
                    Flexible(
                      flex: 3,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: topMaxHeight),
                        child: scrollingList(
                          key: const ValueKey('notificationPopoverList'),
                          controller: _importantScroll,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (pinned.isNotEmpty) ...[
                                _sectionLabel(
                                  context,
                                  'Pinned',
                                  Icons.push_pin_rounded,
                                  context.isDark
                                      ? TabangColors.warningOnDark
                                      : const Color(0xFF8A5A00),
                                  pinned.length,
                                  first: true,
                                ),
                                for (var i = 0; i < pinned.length; i++)
                                  _PopoverRow(
                                    key: ValueKey('popover-${pinned[i].id}'),
                                    item: pinned[i],
                                    pinned: true,
                                    unread: _store.isUnread(user.id, pinned[i]),
                                    showDivider: i < pinned.length - 1,
                                    onTap: () => _openItem(pinned[i]),
                                    onTogglePin: () =>
                                        _store.unpin(user.id, pinned[i].id),
                                  ),
                              ],
                              if (important.isNotEmpty) ...[
                                _sectionLabel(
                                  context,
                                  'Important',
                                  Icons.priority_high_rounded,
                                  accent,
                                  important.length,
                                  first: pinned.isEmpty,
                                ),
                                for (var i = 0; i < important.length; i++)
                                  _PopoverRow(
                                    key: ValueKey('popover-${important[i].id}'),
                                    item: important[i],
                                    pinned: false,
                                    unread: _store.isUnread(
                                      user.id,
                                      important[i],
                                    ),
                                    showDivider: i < important.length - 1,
                                    onTap: () => _openItem(important[i]),
                                    onTogglePin: () =>
                                        _store.pin(user.id, important[i].id),
                                  ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (general.isNotEmpty) ...[
                    _buildMoreHeader(
                      context,
                      user: user,
                      general: general,
                      expanded: showMore,
                    ),
                    if (showMore)
                      Flexible(
                        flex: 2,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxHeight: moreMaxHeight),
                          child: scrollingList(
                            key: const ValueKey('notificationPopoverMoreList'),
                            controller: _moreScroll,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (var i = 0; i < general.length; i++)
                                  _PopoverRow(
                                    key: ValueKey('popover-${general[i].id}'),
                                    item: general[i],
                                    pinned: false,
                                    unread: _store.isUnread(
                                      user.id,
                                      general[i],
                                    ),
                                    showDivider: i < general.length - 1,
                                    onTap: () => _openItem(general[i]),
                                    onTogglePin: () =>
                                        _store.pin(user.id, general[i].id),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ],
                const Divider(height: 1),
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    key: const ValueKey('notificationPopoverSeeAll'),
                    onTap: _openInbox,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 46),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Text(
                              'See all notifications',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: accent,
                              ),
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 20,
                            color: accent,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Dropdown band for the general updates, with Clear beside the toggle.
  ///
  /// Tapping the chevron, label or count opens and closes the list. Clear
  /// dismisses these rows from the tray only; nothing is marked read, and the
  /// full inbox keeps them unread for Mark all read or opening one by one.
  Widget _buildMoreHeader(
    BuildContext context, {
    required AppUser user,
    required List<AppNotification> general,
    required bool expanded,
  }) {
    final muted = context.textMuted;
    return Container(
      constraints: const BoxConstraints(minHeight: 40),
      padding: const EdgeInsets.only(left: 4, right: 6),
      decoration: BoxDecoration(
        color: context.surfaceAlt.withValues(alpha: 0.75),
        border: Border(
          top: BorderSide(color: context.border),
          bottom: BorderSide(color: context.border),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              expanded: expanded,
              label: 'More notifications, ${general.length}',
              child: InkWell(
                key: const ValueKey('notificationMoreToggle'),
                borderRadius: BorderRadius.circular(TabangRadius.sm),
                onTap: () => setState(() => _moreExpanded = !expanded),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 38),
                  child: Row(
                    children: [
                      const SizedBox(width: 4),
                      AnimatedRotation(
                        turns: expanded ? 0.5 : 0,
                        duration: const Duration(milliseconds: 160),
                        curve: Curves.easeOutCubic,
                        child: Icon(
                          Icons.expand_more_rounded,
                          size: 20,
                          color: muted,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.notifications_none_rounded,
                        size: 14,
                        color: muted,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'MORE NOTIFICATIONS',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            color: muted,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        constraints: const BoxConstraints(minWidth: 22),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: context.surface,
                          borderRadius: BorderRadius.circular(
                            TabangRadius.pill,
                          ),
                          border: Border.all(color: context.border),
                        ),
                        child: Text(
                          '${general.length}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Tooltip(
            message: 'Clear from this tray. Stays unread in the inbox.',
            child: TextButton.icon(
              key: const ValueKey('notificationPopoverClearMore'),
              onPressed: general.isEmpty
                  ? null
                  : () => _clearMore(user, general),
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 36),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              icon: const Icon(Icons.clear_all_rounded, size: 16),
              label: const Text('Clear'),
            ),
          ),
        ],
      ),
    );
  }

  /// A tinted band that opens each group, with its item count at the far end.
  Widget _sectionLabel(
    BuildContext context,
    String label,
    IconData icon,
    Color iconColor,
    int count, {
    bool first = false,
  }) {
    return Container(
      height: _sectionHeight,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: context.surfaceAlt.withValues(alpha: 0.75),
        border: Border(
          top: BorderSide(color: first ? Colors.transparent : context.border),
          bottom: BorderSide(color: context.border),
        ),
      ),
      child: Row(
        children: [
          Icon(icon, size: 14, color: iconColor),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              label.toUpperCase(),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
                color: context.textMuted,
              ),
            ),
          ),
          Container(
            constraints: const BoxConstraints(minWidth: 22),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: context.surface,
              borderRadius: BorderRadius.circular(TabangRadius.pill),
              border: Border.all(color: context.border),
            ),
            child: Text(
              '$count',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: context.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Friendly empty / no-search-result state inside the popover.
class _PopoverEmptyState extends StatelessWidget {
  const _PopoverEmptyState({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final accent = context.isDark
        ? const Color(0xFFFFB4A8)
        : TabangColors.crimson;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: context.isDark ? 0.2 : 0.09),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 24, color: accent),
          ),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: context.textColor,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: context.textMuted,
            ),
          ),
          if (action != null) ...[const SizedBox(height: 4), action!],
        ],
      ),
    );
  }
}

/// Floating card shell with a soft shadow, rounded clip and themed surface.
class _PopoverCard extends StatelessWidget {
  const _PopoverCard({super.key, required this.maxHeight, required this.child});

  final double maxHeight;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(TabangRadius.lg);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: context.isDark ? 0.5 : 0.18),
            blurRadius: 30,
            offset: const Offset(0, 14),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: context.isDark ? 0.3 : 0.06),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Material(
          color: context.surface,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: context.border),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// One row inside the popover: icon tile, title, meta line, pin star and an
/// unread dot. Pinned rows get a warm tint so they read differently from
/// unread-only rows; a fixed height keeps the five-row viewport consistent.
class _PopoverRow extends StatelessWidget {
  const _PopoverRow({
    super.key,
    required this.item,
    required this.pinned,
    required this.unread,
    required this.showDivider,
    required this.onTap,
    required this.onTogglePin,
  });

  final AppNotification item;
  final bool pinned;
  final bool unread;
  final bool showDivider;
  final VoidCallback onTap;
  final VoidCallback onTogglePin;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    final (tint, foreground) = notificationTone(context, item.kind);
    final accent = dark ? const Color(0xFFFFB4A8) : TabangColors.crimson;
    final pinColor = dark
        ? TabangColors.warningOnDark
        : const Color(0xFF8A5A00);
    final meta = item.createdAt == null
        ? notificationKindLabel(item.kind)
        : '${formatRelative(item.createdAt!)} · ${notificationKindLabel(item.kind)}';
    final background = pinned
        ? (dark
              ? TabangColors.gold.withValues(alpha: 0.16)
              : TabangColors.goldSoft.withValues(alpha: 0.55))
        : (unread
              ? accent.withValues(alpha: dark ? 0.13 : 0.045)
              : Colors.transparent);
    final state = pinned ? 'Pinned' : (unread ? 'Unread' : 'Seen');
    return Semantics(
      button: true,
      label: '$state notification: ${item.title}. Tap for details.',
      child: Material(
        color: background,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(
              minHeight: _NotificationPopoverState._minRowHeight,
            ),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: showDivider ? context.border : Colors.transparent,
                ),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
            child: Row(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: tint,
                        borderRadius: BorderRadius.circular(TabangRadius.sm),
                      ),
                      child: Icon(item.icon, size: 18, color: foreground),
                    ),
                    if (unread)
                      Positioned(
                        top: -3,
                        right: -3,
                        child: Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: accent,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: context.surface,
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.25,
                          fontWeight: unread || pinned
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: context.textColor,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: context.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  key: ValueKey('popoverPin-${item.id}'),
                  tooltip: pinned ? 'Unpin notification' : 'Pin notification',
                  onPressed: onTogglePin,
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(
                    minWidth: 34,
                    minHeight: 34,
                  ),
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    pinned ? Icons.star_rounded : Icons.star_border_rounded,
                    size: 21,
                    color: pinned ? pinColor : context.textMuted,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: context.textMuted.withValues(alpha: 0.75),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
