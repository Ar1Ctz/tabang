import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/notifications.dart';
import '../../core/repository.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../widgets/layout.dart';
import '../../widgets/notification_popover.dart';

enum _InboxFilter { all, unread, seen }

/// Live account notifications. Search and read-state filters change only the
/// view; actions apply to the visible results or an explicit selection.
class UserNotificationsPage extends StatefulWidget {
  const UserNotificationsPage({super.key, required this.user});

  final AppUser user;

  @override
  State<UserNotificationsPage> createState() => _UserNotificationsPageState();
}

class _UserNotificationsPageState extends State<UserNotificationsPage> {
  final TabangRepository _repo = TabangRepository.instance;
  final NotificationReadStore _store = NotificationReadStore.instance;
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  final Set<String> _selected = {};

  _InboxFilter _filter = _InboxFilter.all;

  /// Important and More notifications start as closed dropdowns; search
  /// opens any group that has a match without changing these choices.
  bool _importantOpen = false;
  bool _moreOpen = false;

  void _setFilter(_InboxFilter filter) {
    setState(() {
      _filter = filter;
      _selected.clear();
    });
  }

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
    _searchController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _setQuery(String value) {
    setState(() {
      _query = value;
      _selected.clear();
    });
  }

  void _clearSearch() {
    _searchController.clear();
    _setQuery('');
  }

  AppUser get _user => _repo.userById(widget.user.id) ?? widget.user;

  void _open(AppNotification item) {
    _store.markRead(widget.user.id, item.id);
    showNotificationDetails(context, item);
  }

  void _toggleSelection(String id) {
    setState(() {
      if (!_selected.add(id)) _selected.remove(id);
    });
  }

  void _toggleSelectAll(List<AppNotification> matches) {
    if (matches.isEmpty) return;
    final ids = matches.map((item) => item.id).toSet();
    final allSelected = ids.every(_selected.contains);
    setState(() {
      if (allSelected) {
        _selected.removeAll(ids);
      } else {
        _selected.addAll(ids);
      }
    });
  }

  void _clearSelection() => setState(_selected.clear);

  void _markSelectedRead(Set<String> ids) {
    if (ids.isEmpty) return;
    _store.markManyRead(widget.user.id, ids);
    _clearSelection();
  }

  void _markSelectedUnread(Set<String> ids) {
    if (ids.isEmpty) return;
    _store.markManyUnread(widget.user.id, ids);
    _clearSelection();
  }

  void _toggleSelectedPin(Set<String> ids, bool allPinned) {
    if (ids.isEmpty) return;
    _store.setManyPinned(widget.user.id, ids, !allPinned);
    _clearSelection();
  }

  @override
  Widget build(BuildContext context) {
    final user = _user;
    final allItems = buildNotifications(user, _repo);
    final searching = _query.trim().isNotEmpty;
    final matches = searching
        ? allItems.where((n) => notificationMatches(n, _query)).toList()
        : allItems;
    final visible = switch (_filter) {
      _InboxFilter.all => matches,
      _InboxFilter.unread =>
        matches.where((item) => _store.isUnread(user.id, item)).toList(),
      _InboxFilter.seen =>
        matches.where((item) => !_store.isUnread(user.id, item)).toList(),
    };
    final visibleIds = visible.map((item) => item.id).toSet();
    final selected = _selected.intersection(visibleIds);
    final selecting = selected.isNotEmpty;
    final allSelected =
        visible.isNotEmpty &&
        visible.every((item) => selected.contains(item.id));

    final pinned = visible
        .where((item) => _store.isPinned(user.id, item.id))
        .toList(growable: false);
    final unpinned = visible
        .where((item) => !_store.isPinned(user.id, item.id))
        .toList(growable: false);
    final important = unpinned
        .where((item) => item.isImportant)
        .toList(growable: false);
    final general = unpinned
        .where((item) => !item.isImportant)
        .toList(growable: false);
    final allPinned = allItems
        .where((item) => _store.isPinned(user.id, item.id))
        .length;
    final unread = _store.unreadCount(user.id, allItems);
    final unreadShown = _store.unreadCount(user.id, visible);
    final importantOpen = _importantOpen || searching;
    final moreOpen = _moreOpen || searching;
    final phone = context.isPhone;
    final dark = context.isDark;
    final accent = dark ? TabangColors.brandOnDark : TabangColors.crimson;
    final pinAccent = dark
        ? TabangColors.warningOnDark
        : const Color(0xFF8A5A00);
    final allPinnedSelected =
        selecting && selected.every((id) => _store.isPinned(user.id, id));

    final filters = SegmentedButton<_InboxFilter>(
      showSelectedIcon: false,
      style: SegmentedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        textStyle: Theme.of(context).textTheme.labelMedium,
      ),
      segments: const [
        ButtonSegment(
          value: _InboxFilter.all,
          label: Text('All', key: ValueKey('notificationShowAll')),
        ),
        ButtonSegment(
          value: _InboxFilter.unread,
          label: Text('Unread', key: ValueKey('notificationUnreadOnly')),
        ),
        ButtonSegment(
          value: _InboxFilter.seen,
          label: Text('Seen', key: ValueKey('notificationHideUnread')),
          tooltip: 'Hide all unread notifications',
        ),
      ],
      selected: {_filter},
      onSelectionChanged: (filters) => _setFilter(filters.single),
    );

    final searchField = NotificationSearchField(
      controller: _searchController,
      onChanged: _setQuery,
      hintText: 'Search by title, message or type',
      fieldKey: const ValueKey('notificationInboxSearch'),
      clearKey: const ValueKey('notificationInboxClearSearch'),
    );

    Widget bulkAction({
      required Key key,
      required IconData icon,
      required String label,
      required VoidCallback? onPressed,
    }) => OutlinedButton.icon(
      key: key,
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: Theme.of(context).textTheme.labelMedium,
      ),
      icon: Icon(icon, size: 16),
      label: Text(label),
    );

    final actions = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: TabangSpace.sm,
      runSpacing: TabangSpace.sm,
      children: [
        SelectionToggle(
          checkboxKey: const ValueKey('notificationSelectAll'),
          label: 'Select all shown (${visible.length})',
          value: allSelected ? true : (selecting ? null : false),
          onToggle: () => _toggleSelectAll(visible),
        ),
        if (selecting) ...[
          Text(
            '${selected.length} selected',
            style: TextStyle(color: accent, fontSize: 14),
          ),
          TextButton(
            key: const ValueKey('notificationBulkClear'),
            onPressed: _clearSelection,
            child: const Text('Clear selection'),
          ),
          bulkAction(
            key: const ValueKey('notificationBulkMarkRead'),
            icon: Icons.mark_email_read_outlined,
            label: 'Mark read',
            onPressed: () => _markSelectedRead(selected),
          ),
          bulkAction(
            key: const ValueKey('notificationBulkMarkUnread'),
            icon: Icons.mark_email_unread_outlined,
            label: 'Mark unread',
            onPressed: () => _markSelectedUnread(selected),
          ),
          bulkAction(
            key: const ValueKey('notificationBulkPin'),
            icon: allPinnedSelected
                ? Icons.star_border_rounded
                : Icons.star_rounded,
            label: allPinnedSelected ? 'Unpin' : 'Pin',
            onPressed: () => _toggleSelectedPin(selected, allPinnedSelected),
          ),
        ] else ...[
          if (_filter != _InboxFilter.seen)
            bulkAction(
              key: const ValueKey('markAllNotificationsRead'),
              icon: Icons.done_all_rounded,
              label: searching ? 'Mark shown read' : 'Mark all read',
              onPressed: unreadShown == 0
                  ? null
                  : () => _store.markAllRead(user.id, visible),
            ),
          if (unreadShown < visible.length)
            bulkAction(
              key: const ValueKey('markAllNotificationsUnread'),
              icon: Icons.mark_email_unread_outlined,
              label: searching ? 'Mark shown unread' : 'Mark all unread',
              onPressed: () => _store.markAllUnread(
                user.id,
                visible,
                includeStartsRead: true,
              ),
            ),
        ],
      ],
    );

    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Notifications',
              style: TextStyle(
                fontSize: phone ? 22 : 24,
                fontWeight: FontWeight.w600,
                height: 1.35,
                color: context.textColor,
              ),
            ),
            const HelpTip(
              key: ValueKey('notificationInboxHelp'),
              title: 'Notifications',
              size: 19,
              message:
                  'Unread — Open a notification to read it. Tap Seen to mark it unread again.\n\n'
                  'Seen — Hides unread items without changing their status.\n\n'
                  'Select — Actions apply only to the rows shown or selected.\n\n'
                  'Pinned — The star keeps a notification at the top and in the bell tray.\n\n'
                  'Groups — Tap Important or More notifications to open or close the list. Searching opens any group with a match.',
            ),
            if (unread > 0)
              _HeaderPill(
                label: '$unread unread',
                icon: Icons.fiber_manual_record_rounded,
                foreground: accent,
                background: accent.withValues(alpha: dark ? 0.22 : 0.1),
              )
            else if (allItems.isNotEmpty)
              _HeaderPill(
                label: 'All caught up',
                icon: Icons.check_rounded,
                foreground: dark ? const Color(0xFF8FD3C8) : TabangColors.teal,
                background: dark
                    ? TabangColors.teal.withValues(alpha: 0.24)
                    : TabangColors.tealSoft,
              ),
            if (allPinned > 0)
              _HeaderPill(
                label: '$allPinned pinned',
                icon: Icons.star_rounded,
                foreground: pinAccent,
                background: dark
                    ? TabangColors.gold.withValues(alpha: 0.2)
                    : TabangColors.goldSoft,
              ),
          ],
        ),
      ],
    );

    return SingleChildScrollView(
      padding: context.pagePadding,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              heading,
              const SizedBox(height: TabangSpace.md),
              LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth >= 660 &&
                      MediaQuery.textScalerOf(context).scale(14) <= 18) {
                    return Row(
                      children: [
                        Expanded(child: searchField),
                        const SizedBox(width: TabangSpace.md),
                        filters,
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      searchField,
                      const SizedBox(height: TabangSpace.sm),
                      filters,
                    ],
                  );
                },
              ),
              if (visible.isNotEmpty) ...[
                const SizedBox(height: TabangSpace.sm),
                actions,
              ],
              const SizedBox(height: TabangSpace.lg),
              if (allItems.isEmpty)
                const EmptyState(
                  icon: Icons.notifications_none_rounded,
                  title: 'No notifications yet',
                  message:
                      'Updates about your requests, donor registration, '
                      'messages and chapter drives will appear here.',
                )
              else if (visible.isEmpty && matches.isNotEmpty)
                EmptyState(
                  icon: Icons.filter_alt_off_outlined,
                  title: _filter == _InboxFilter.unread
                      ? 'No unread notifications'
                      : 'No seen notifications',
                  action: OutlinedButton(
                    key: const ValueKey('notificationResetFilter'),
                    onPressed: () => _setFilter(_InboxFilter.all),
                    child: Text(
                      searching ? 'Show all matches' : 'Show all notifications',
                    ),
                  ),
                )
              else if (matches.isEmpty)
                EmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'No matching notifications',
                  message:
                      'Nothing matches “${_query.trim()}”. Try a different '
                      'word or clear the search.',
                  action: OutlinedButton.icon(
                    key: const ValueKey('notificationInboxClearSearchEmpty'),
                    onPressed: _clearSearch,
                    icon: const Icon(Icons.close_rounded, size: 17),
                    label: const Text('Clear search'),
                  ),
                )
              else ...[
                if (pinned.isNotEmpty)
                  _buildSection(
                    context,
                    title: 'Pinned',
                    icon: Icons.push_pin_rounded,
                    accent: pinAccent,
                    items: pinned,
                    selected: selected,
                  ),
                if (pinned.isNotEmpty &&
                    (important.isNotEmpty || general.isNotEmpty))
                  const SizedBox(height: TabangSpace.xl),
                if (important.isNotEmpty)
                  _buildSection(
                    context,
                    title: 'Important',
                    icon: Icons.priority_high_rounded,
                    accent: accent,
                    items: important,
                    selected: selected,
                    toggleKey: const ValueKey(
                      'notificationInboxImportantToggle',
                    ),
                    listKey: const ValueKey('notificationInboxImportantList'),
                    expanded: importantOpen,
                    onToggle: () => setState(() {
                      _importantOpen = !importantOpen;
                    }),
                  ),
                if (important.isNotEmpty && general.isNotEmpty)
                  const SizedBox(height: TabangSpace.xl),
                if (pinned.isNotEmpty &&
                    important.isEmpty &&
                    general.isNotEmpty)
                  const SizedBox(height: TabangSpace.xl),
                if (general.isNotEmpty)
                  _buildSection(
                    context,
                    title: 'More notifications',
                    icon: Icons.notifications_none_rounded,
                    accent: context.textMuted,
                    items: general,
                    selected: selected,
                    toggleKey: const ValueKey('notificationInboxMoreToggle'),
                    listKey: const ValueKey('notificationInboxMoreList'),
                    expanded: moreOpen,
                    onToggle: () => setState(() {
                      _moreOpen = !moreOpen;
                    }),
                  ),
              ],
              const SizedBox(height: TabangSpace.xl),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSection(
    BuildContext context, {
    required String title,
    required IconData icon,
    required Color accent,
    required List<AppNotification> items,
    required Set<String> selected,
    Key? toggleKey,
    Key? listKey,
    bool expanded = true,
    VoidCallback? onToggle,
  }) {
    final userId = widget.user.id;
    final unreadCount = items
        .where((item) => _store.isUnread(userId, item))
        .length;
    final dark = context.isDark;
    final collapsible = onToggle != null;
    final header = Row(
      children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: dark ? 0.2 : 0.09),
            borderRadius: BorderRadius.circular(TabangRadius.sm),
          ),
          child: Icon(icon, size: 16, color: accent),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                    color: context.textColor,
                  ),
                ),
              ),
              const SizedBox(width: TabangSpace.sm),
              CountBadge(
                items.length,
                semanticLabel: '${items.length} $title notifications',
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          unreadCount == 0 ? 'All seen' : '$unreadCount unread',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: unreadCount == 0
                ? context.textMuted
                : (dark ? const Color(0xFFFFB4A8) : TabangColors.crimson),
          ),
        ),
        if (collapsible) ...[
          const SizedBox(width: 6),
          AnimatedRotation(
            turns: expanded ? 0.5 : 0,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            child: Icon(
              Icons.expand_more_rounded,
              size: 22,
              color: context.textMuted,
            ),
          ),
        ],
      ],
    );
    final headerBand = collapsible
        ? Semantics(
            button: true,
            expanded: expanded,
            child: InkWell(
              key: toggleKey,
              borderRadius: BorderRadius.circular(TabangRadius.sm),
              onTap: onToggle,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: header,
                ),
              ),
            ),
          )
        : header;
    final body = Padding(
      padding: const EdgeInsets.only(top: TabangSpace.md),
      child: SurfaceCard(
        key: listKey,
        padding: EdgeInsets.zero,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(TabangRadius.md),
          child: Column(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    thickness: 1,
                    indent: 56,
                    color: context.border,
                  ),
                _NotificationRow(
                  item: items[i],
                  unread: _store.isUnread(userId, items[i]),
                  pinned: _store.isPinned(userId, items[i].id),
                  selected: selected.contains(items[i].id),
                  onTap: () => _open(items[i]),
                  onMarkUnread: () => _store.markUnread(userId, items[i].id),
                  onToggleSelect: () => _toggleSelection(items[i].id),
                  onTogglePin: () => _store.setPinned(
                    userId,
                    items[i].id,
                    !_store.isPinned(userId, items[i].id),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        headerBand,
        if (collapsible)
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: expanded ? body : const SizedBox(width: double.infinity),
          )
        else
          body,
      ],
    );
  }
}

/// Small tinted count/status pill beside the inbox title.
class _HeaderPill extends StatelessWidget {
  const _HeaderPill({
    required this.label,
    required this.icon,
    required this.foreground,
    required this.background,
  });

  final String label;
  final IconData icon;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(7, 3, 9, 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(TabangRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 9, color: foreground),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              height: 1.2,
              color: foreground,
            ),
          ),
        ],
      ),
    );
  }
}

/// One mail-style inbox row: selection checkbox, icon, title, meta line,
/// pin star and unread dot or Seen chip.
class _NotificationRow extends StatelessWidget {
  const _NotificationRow({
    required this.item,
    required this.unread,
    required this.pinned,
    required this.selected,
    required this.onTap,
    required this.onToggleSelect,
    required this.onMarkUnread,
    required this.onTogglePin,
  });

  final AppNotification item;
  final bool unread;
  final bool pinned;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onToggleSelect;
  final VoidCallback onMarkUnread;
  final VoidCallback onTogglePin;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    final accent = dark ? const Color(0xFFFFB4A8) : TabangColors.crimson;
    final pinColor = dark
        ? TabangColors.warningOnDark
        : const Color(0xFF8A5A00);
    final (tint, foreground) = notificationTone(context, item.kind);
    final meta = item.createdAt == null
        ? notificationKindLabel(item.kind)
        : '${formatRelative(item.createdAt!)} · ${notificationKindLabel(item.kind)}';
    final railColor = selected
        ? accent
        : pinned
        ? (dark ? TabangColors.warningOnDark : TabangColors.gold)
        : unread
        ? accent
        : Colors.transparent;
    final background = selected
        ? accent.withValues(alpha: dark ? 0.16 : 0.075)
        : pinned
        ? (dark
              ? TabangColors.gold.withValues(alpha: 0.12)
              : TabangColors.goldSoft.withValues(alpha: 0.42))
        : unread
        ? accent.withValues(alpha: dark ? 0.1 : 0.045)
        : Colors.transparent;
    final state = pinned ? 'Pinned' : (unread ? 'Unread' : 'Seen');
    return Semantics(
      label: '$state notification: ${item.title}.',
      child: Material(
        color: background,
        child: InkWell(
          key: ValueKey('notification-${item.id}'),
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: railColor, width: 4)),
            ),
            padding: const EdgeInsets.fromLTRB(2, 12, 2, 12),
            child: Row(
              children: [
                Checkbox(
                  key: ValueKey('notificationSelect-${item.id}'),
                  value: selected,
                  onChanged: (_) => onToggleSelect(),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4),
                  ),
                  side: BorderSide(
                    color: selected
                        ? accent
                        : context.textMuted.withValues(alpha: 0.6),
                    width: 1.5,
                  ),
                  fillColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.selected)) return accent;
                    return Colors.transparent;
                  }),
                  checkColor: dark ? const Color(0xFF3A0B07) : Colors.white,
                ),
                const SizedBox(width: 2),
                Opacity(
                  opacity: unread || pinned || selected ? 1 : 0.72,
                  child: Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: tint,
                      borderRadius: BorderRadius.circular(TabangRadius.sm),
                    ),
                    child: Icon(item.icon, size: 18, color: foreground),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          height: 1.4,
                          fontWeight: unread
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: unread
                              ? context.textColor
                              : context.textColor.withValues(alpha: 0.82),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w400,
                          height: 1.4,
                          color: context.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 2),
                IconButton(
                  key: ValueKey('notificationPin-${item.id}'),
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
                if (unread)
                  Container(
                    width: 8,
                    height: 8,
                    margin: const EdgeInsets.only(right: 6),
                    decoration: BoxDecoration(
                      color: accent,
                      shape: BoxShape.circle,
                    ),
                  )
                else
                  Tooltip(
                    message: 'Mark unread',
                    excludeFromSemantics: true,
                    child: TextButton.icon(
                      key: ValueKey('notificationMarkUnread-${item.id}'),
                      onPressed: onMarkUnread,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        foregroundColor: context.textMuted,
                        textStyle: Theme.of(context).textTheme.labelMedium,
                      ),
                      icon: const Icon(Icons.check_rounded, size: 15),
                      label: const Text(
                        'Seen',
                        semanticsLabel: 'Seen. Mark unread',
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
