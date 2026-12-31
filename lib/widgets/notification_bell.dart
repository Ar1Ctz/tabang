import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/notifications.dart';
import '../core/repository.dart';
import '../theme.dart';
import 'common.dart';
import 'notification_popover.dart';
import 'rail.dart';

/// The notification bell shown in every shell.
///
/// One widget for the community phone header, the community sidebar, the staff
/// phone header and the staff sidebar, so the count, the icon and the tooltip
/// can never drift between roles. The badge counts unread notifications from
/// [buildNotifications]; tapping the bell opens the compact popover anchored
/// to it, and the popover's "See all notifications" opens the owner-only inbox.
///
/// Two layouts:
///  * [expanded] = false — a compact icon button for headers and collapsed
///    rails;
///  * [expanded] = true — a full-width row with a label and count, matching the
///    navigation items it sits beside.
class NotificationBellButton extends StatefulWidget {
  const NotificationBellButton({
    super.key,
    required this.user,
    required this.onOpen,
    this.expanded = false,
    this.onDarkSurface = false,
    this.onPopoverVisibilityChanged,
    this.progress,
    this.metrics,
  });

  final AppUser user;
  final VoidCallback onOpen;
  final bool expanded;

  /// Staff rails sit on the deep crimson console background, so the icon and
  /// badge switch to light-on-dark colours there.
  final bool onDarkSurface;

  /// Called with true when this bell opens the notification popover and false
  /// once it closes. Shells use it to keep an unpinned rail expanded while the
  /// card is open, so the popover stays beside the rail instead of floating
  /// away from it when the rail collapses under the pointer.
  final ValueChanged<bool>? onPopoverVisibilityChanged;

  /// Sidebar rails pass their open amount (0 slim, 1 expanded) and shared
  /// geometry so the bell keeps one row, icon size and column while the rail
  /// slides. Standalone bells (phone headers, tests) leave this null.
  final double? progress;
  final RailMetrics? metrics;

  @override
  State<NotificationBellButton> createState() => _NotificationBellButtonState();
}

class _NotificationBellButtonState extends State<NotificationBellButton> {
  final TabangRepository _repo = TabangRepository.instance;
  final NotificationReadStore _store = NotificationReadStore.instance;

  @override
  void initState() {
    super.initState();
    _repo.addListener(_refresh);
    _store.addListener(_refresh);
  }

  @override
  void dispose() {
    _repo.removeListener(_refresh);
    _store.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  /// Opens the compact notification popover anchored to this bell.
  Future<void> _openPopover() async {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) {
      widget.onOpen();
      return;
    }
    final anchor = box.localToGlobal(Offset.zero) & box.size;
    widget.onPopoverVisibilityChanged?.call(true);
    try {
      await showNotificationPopover(
        context,
        user: widget.user,
        anchor: anchor,
        onOpenInbox: widget.onOpen,
      );
    } finally {
      widget.onPopoverVisibilityChanged?.call(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = _repo.userById(widget.user.id) ?? widget.user;
    final items = buildNotifications(user, _repo);
    final unread = _store.unreadCount(user.id, items);
    final hasImportant = items.any(
      (n) => n.isImportant && _store.isUnread(user.id, n),
    );

    final dark = widget.onDarkSurface;
    final tooltip = unread > 0
        ? 'Notifications · $unread unread'
        : 'Notifications';
    if (widget.progress != null && widget.metrics != null) {
      return _buildRail(
        context,
        unread: unread,
        hasImportant: hasImportant,
        dark: dark,
        tooltip: tooltip,
      );
    }
    final iconColor = dark
        ? Colors.white70
        : (unread > 0 ? context.textColor : context.textMuted);

    // The expanded sidebar row already ends with a count pill, so the bell
    // beside it stays unbadged there: two "5"s on one row read as a duplicate.
    // Compact bells (phone header, collapsed rail) keep the corner badge.
    final bell = _BadgedBell(
      count: widget.expanded ? 0 : unread,
      onDarkSurface: dark,
      hasImportant: hasImportant,
      child: Icon(
        unread > 0 ? Icons.notifications_rounded : Icons.notifications_outlined,
        size: widget.expanded ? 20 : 23,
        color: unread > 0 && !dark
            ? (context.isDark ? TabangColors.brandOnDark : TabangColors.crimson)
            : iconColor,
      ),
    );

    if (!widget.expanded) {
      return IconButton(
        key: const ValueKey('notificationBell'),
        tooltip: tooltip,
        onPressed: _openPopover,
        visualDensity: VisualDensity.compact,
        icon: bell,
      );
    }

    final labelColor = dark
        ? (unread > 0 ? Colors.white : Colors.white70)
        : (unread > 0 ? context.textColor : context.textMuted);
    final highlighted = unread > 0;
    final rowFill = !highlighted
        ? Colors.transparent
        : dark
        ? Colors.white.withValues(alpha: 0.13)
        : TabangColors.crimsonSoft.withValues(alpha: 0.7);
    final rowSide = highlighted
        ? BorderSide(
            color: dark
                ? Colors.white.withValues(alpha: 0.24)
                : TabangColors.crimson.withValues(alpha: 0.22),
          )
        : BorderSide.none;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: TabangSpace.sm),
      child: Tooltip(
        message: tooltip,
        child: Material(
          key: const ValueKey('notificationBellRow'),
          color: rowFill,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(TabangRadius.sm),
            side: rowSide,
          ),
          child: InkWell(
            key: const ValueKey('notificationBell'),
            borderRadius: BorderRadius.circular(TabangRadius.sm),
            onTap: _openPopover,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: TabangSpace.sm,
                vertical: 10,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  bell,
                  const SizedBox(width: TabangSpace.sm),
                  Expanded(
                    child: Text(
                      'Notifications',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: unread > 0
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: labelColor,
                      ),
                    ),
                  ),
                  if (unread > 0)
                    _CountPill(count: unread, onDarkSurface: dark)
                  else if (hasImportant)
                    Icon(
                      Icons.priority_high_rounded,
                      size: 15,
                      color: dark ? Colors.white70 : TabangColors.crimson,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Rail version: the same icon, column and row height as the navigation
  /// items. The label and count pill are revealed inside the expanding rail.
  Widget _buildRail(
    BuildContext context, {
    required int unread,
    required bool hasImportant,
    required bool dark,
    required String tooltip,
  }) {
    final metrics = widget.metrics!;
    final p = widget.progress!.clamp(0.0, 1.0);
    final iconColor = dark
        ? Colors.white70
        : (unread > 0 ? context.textColor : context.textMuted);
    final highlighted = unread > 0;
    final baseFill = !highlighted
        ? Colors.transparent
        : dark
        ? Colors.white.withValues(alpha: 0.13)
        : TabangColors.crimsonSoft.withValues(alpha: 0.7);
    final fill = baseFill.withValues(alpha: baseFill.a * p);
    final side = highlighted && p > 0
        ? BorderSide(
            color:
                (dark
                        ? Colors.white.withValues(alpha: 0.24)
                        : TabangColors.crimson.withValues(alpha: 0.22))
                    .withValues(alpha: 0.24 * p),
          )
        : BorderSide.none;
    final labelColor = dark
        ? (unread > 0 ? Colors.white : Colors.white70)
        : (unread > 0 ? context.textColor : context.textMuted);
    final bell = _BadgedBell(
      count: p > 0 ? 0 : unread,
      onDarkSurface: dark,
      hasImportant: hasImportant,
      child: Icon(
        unread > 0 ? Icons.notifications_rounded : Icons.notifications_outlined,
        size: metrics.iconSize,
        color: unread > 0 && !dark
            ? (context.isDark ? TabangColors.brandOnDark : TabangColors.crimson)
            : iconColor,
      ),
    );
    final trailing = unread > 0
        ? _CountPill(count: unread, onDarkSurface: dark)
        : (hasImportant
              ? Icon(
                  Icons.priority_high_rounded,
                  size: 15,
                  color: dark ? Colors.white70 : TabangColors.crimson,
                )
              : null);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: TabangSpace.sm),
      child: Tooltip(
        message: tooltip,
        child: Material(
          key: const ValueKey('notificationBellRow'),
          color: fill,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(TabangRadius.sm),
            side: side,
          ),
          child: InkWell(
            key: const ValueKey('notificationBell'),
            borderRadius: BorderRadius.circular(TabangRadius.sm),
            onTap: _openPopover,
            child: SizedBox(
              height: metrics.rowHeight,
              child: Padding(
                padding: EdgeInsets.only(left: metrics.leading),
                child: Row(
                  children: [
                    bell,
                    SizedBox(width: metrics.labelGap),
                    railReveal(
                      progress: p,
                      width: metrics.contentWidth,
                      height: metrics.iconSize,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Notifications',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: unread > 0
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: labelColor,
                              ),
                            ),
                          ),
                          if (trailing != null) ...[
                            const SizedBox(width: TabangSpace.xs),
                            trailing,
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bell with an unread counter in the corner.
class _BadgedBell extends StatelessWidget {
  const _BadgedBell({
    required this.count,
    required this.onDarkSurface,
    required this.hasImportant,
    required this.child,
  });

  final int count;
  final bool onDarkSurface;
  final bool hasImportant;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Badge(
      isLabelVisible: count > 0,
      backgroundColor: onDarkSurface
          ? Colors.white
          : (hasImportant && !context.isDark
                ? TabangColors.crimson
                : context.isDark
                ? TabangColors.crimson
                : TabangColors.crimsonDark),
      textColor: onDarkSurface ? TabangColors.crimsonDark : Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      label: Text(
        count > 99 ? '99+' : '$count',
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          color: onDarkSurface ? TabangColors.crimsonDark : Colors.white,
        ),
      ),
      child: child,
    );
  }
}

/// Small count pill for the expanded sidebar row, matching [CountBadge] but
/// readable on the staff console's dark background.
class _CountPill extends StatelessWidget {
  const _CountPill({required this.count, required this.onDarkSurface});

  final int count;
  final bool onDarkSurface;

  @override
  Widget build(BuildContext context) {
    if (!onDarkSurface) {
      return CountBadge(count, semanticLabel: '$count unread notifications');
    }
    return Container(
      constraints: const BoxConstraints(minWidth: 22),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: TabangColors.filterYellow,
        borderRadius: BorderRadius.circular(TabangRadius.pill),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          height: 1.1,
          color: TabangColors.filterYellowOn,
        ),
      ),
    );
  }
}
