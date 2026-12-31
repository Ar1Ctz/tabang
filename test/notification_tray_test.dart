import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabang/core/digos_geodata.dart';
import 'package:tabang/core/models.dart';
import 'package:tabang/core/notifications.dart';
import 'package:tabang/core/repository.dart';
import 'package:tabang/screens/admin/operations_map_page.dart';
import 'package:tabang/screens/donor/blood_bank_page.dart';
import 'package:tabang/screens/donor/find_donor_page.dart';
import 'package:tabang/screens/donor/requests_page.dart';
import 'package:tabang/screens/shared/user_notifications_page.dart';
import 'package:tabang/theme.dart';
import 'package:tabang/widgets/common.dart';
import 'package:tabang/widgets/digos_map_pane.dart';
import 'package:tabang/widgets/digos_vector_map.dart';
import 'package:tabang/widgets/notification_bell.dart';
import 'package:tabang/widgets/notification_popover.dart';

/// Round 6 UI coverage:
///  * the bell popover keeps unread items only, stays open under a details
///    dialog, removes seen rows, shows five Important rows before scrolling,
///    and supports search;
///  * the full inbox keeps seen items with a Seen chip, searches, and marks all
///    read without hiding anything;
///  * the Blood Bank chapter card has Map view for every community role and
///    explains holds in plain language;
///  * blood-type map chips tone down types with no matches in the active layer;
///  * every "?" HelpTip dialog renders headings, colour-coded entries and
///    dividers.
void main() {
  final repo = TabangRepository.instance;
  final store = NotificationReadStore.instance;

  setUp(() {
    repo.resetForTesting();
    store.resetForTesting();
  });

  void size(WidgetTester tester, Size value) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = value;
    addTearDown(tester.view.reset);
  }

  List<AppNotification> unreadFor(AppUser user) => buildNotifications(
    user,
    repo,
  ).where((item) => store.isUnread(user.id, item)).toList();

  AppUser busiestUser() => repo.users.reduce((a, b) {
    final ua = unreadFor(a).length;
    final ub = unreadFor(b).length;
    return ua >= ub ? a : b;
  });

  String partialQuery(List<AppNotification> items) {
    for (final item in items) {
      final text =
          '${item.title} ${item.body} ${notificationKindLabel(item.kind)}';
      for (final token in text.split(RegExp(r'[^A-Za-z0-9-]+'))) {
        if (token.length < 4) continue;
        final query = token.toLowerCase();
        final count = items
            .where((candidate) => notificationMatches(candidate, query))
            .length;
        if (count > 0 && count < items.length) return query;
      }
    }
    fail('No token narrows ${items.length} notifications to a partial match.');
  }

  Finder popoverRow(String id) =>
      find.byKey(ValueKey('popover-$id'), skipOffstage: false);

  /// Opens the More notifications dropdown when it starts collapsed and is
  /// not already showing its rows.
  Future<void> openMoreNotifications(WidgetTester tester) async {
    final toggle = find.byKey(const ValueKey('notificationMoreToggle'));
    if (toggle.evaluate().isEmpty) return;
    if (find
        .byKey(const ValueKey('notificationPopoverMoreList'))
        .evaluate()
        .isNotEmpty) {
      return;
    }
    await tester.tap(toggle);
    await tester.pumpAndSettle();
  }

  /// Opens an inbox dropdown section (Important or More) that starts closed.
  Future<void> openInboxSection(WidgetTester tester, String name) async {
    final toggle = find.byKey(ValueKey('notificationInbox${name}Toggle'));
    if (toggle.evaluate().isEmpty) return;
    if (find
        .byKey(ValueKey('notificationInbox${name}List'))
        .evaluate()
        .isNotEmpty) {
      return;
    }
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
  }

  /// Opens every closed inbox dropdown (Important, then More notifications).
  Future<void> openInboxSections(WidgetTester tester) async {
    await openInboxSection(tester, 'Important');
    await openInboxSection(tester, 'More');
  }

  Widget bellHarness(AppUser user, VoidCallback onOpenInbox) => MaterialApp(
    theme: TabangTheme.light,
    home: Scaffold(
      body: SafeArea(
        child: Align(
          alignment: Alignment.topRight,
          child: NotificationBellButton(user: user, onOpen: onOpenInbox),
        ),
      ),
    ),
  );

  test(
    'notificationMatches checks every term against title, body and kind',
    () {
      const item = AppNotification(
        id: 'sample',
        kind: NotificationKind.stock,
        title: 'Critical shortage: O-',
        body: 'No O- units in stock · review donors',
        icon: Icons.water_drop_outlined,
        isImportant: true,
      );
      expect(notificationMatches(item, 'critical'), isTrue);
      expect(notificationMatches(item, 'blood stock'), isTrue);
      expect(notificationMatches(item, 'important'), isTrue);
      expect(notificationMatches(item, 'shortage units'), isTrue);
      expect(notificationMatches(item, 'shortage oPos'), isFalse);
      expect(notificationMatches(item, 'more notifications'), isFalse);
      expect(notificationMatches(item, '   '), isTrue);
    },
  );

  testWidgets(
    'bell popover stays open after opening a notification, removes the seen '
    'row, and keeps it in the full inbox with a Seen chip',
    (tester) async {
      size(tester, const Size(412, 880));
      final user = busiestUser();
      final before = unreadFor(user);
      expect(before.length, greaterThanOrEqualTo(3));
      // Important rows sit in the always-visible part of the tray.
      final item = before.firstWhere((n) => n.isImportant);
      final nextVisible = before.firstWhere(
        (n) => n.id != item.id && n.isImportant,
      );

      var openedInbox = 0;
      await tester.pumpWidget(bellHarness(user, () => openedInbox++));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('notificationBell')));
      await tester.pumpAndSettle();

      final card = find.byKey(const ValueKey('notificationPopover'));
      expect(card, findsOneWidget);
      expect(find.text('${before.length} new'), findsOneWidget);
      final title = find.descendant(
        of: find.byKey(const ValueKey('notificationPopover')),
        matching: find.text('Notifications'),
      );
      final badge = tester.getRect(find.text('${before.length} new'));
      final heading = tester.getRect(title);
      // The wide test font can wrap the badge under its own heading.
      expect(
        badge.center.dy,
        anyOf(
          closeTo(heading.center.dy, 1),
          closeTo(heading.bottom + 4 + 3.5 + badge.height / 2, 1),
        ),
      );
      // The header keeps only tray controls: no bulk read action and no
      // empty slack where it used to sit.
      expect(find.byKey(const ValueKey('popoverMarkAllRead')), findsNothing);
      expect(
        badge.bottom,
        lessThan(
          tester
              .getTopLeft(
                find.byKey(const ValueKey('notificationPopoverSearch')),
              )
              .dy,
        ),
      );

      await tester.tap(popoverRow(item.id));
      await tester.pumpAndSettle();

      final dialog = find.byType(Dialog);
      expect(dialog, findsOneWidget);
      expect(
        find.descendant(of: dialog, matching: find.text(item.title)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.text(item.body)),
        findsOneWidget,
      );
      // The popover stays open under the details dialog, and the opened row
      // has already left the unread tray.
      expect(card, findsOneWidget);
      expect(popoverRow(item.id), findsNothing);
      expect(find.text('${before.length - 1} new'), findsOneWidget);
      expect(store.isRead(user.id, item.id), isTrue);
      expect(store.isUnread(user.id, item), isFalse);

      // Closing details returns to the still-open popover.
      await tester.tap(
        find.descendant(of: dialog, matching: find.text('Close')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(card, findsOneWidget);
      expect(find.text('Notifications'), findsOneWidget);
      expect(popoverRow(item.id), findsNothing);
      expect(find.text('${before.length - 1} new'), findsOneWidget);
      expect(popoverRow(nextVisible.id), findsOneWidget);

      // The pinned footer still opens the full inbox.
      await tester.tap(find.byKey(const ValueKey('notificationPopoverSeeAll')));
      await tester.pumpAndSettle();
      expect(card, findsNothing);
      expect(openedInbox, 1);
      expect(tester.takeException(), isNull);

      // The full inbox keeps every notification; the seen one now carries a
      // Seen chip while the others are still unread.
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: UserNotificationsPage(user: user)),
        ),
      );
      await tester.pumpAndSettle();
      // Inbox groups start as closed dropdowns; open them to see the rows.
      expect(find.byKey(ValueKey('notification-${item.id}')), findsNothing);
      expect(
        find.byKey(const ValueKey('notificationInboxImportantToggle')),
        findsOneWidget,
      );
      await openInboxSections(tester);
      final seenRow = find.byKey(ValueKey('notification-${item.id}'));
      expect(seenRow, findsOneWidget);
      expect(
        find.descendant(of: seenRow, matching: find.text('Seen')),
        findsOneWidget,
      );
      expect(find.text('${before.length - 1} unread'), findsWidgets);
      final stillUnreadRow = find.byKey(
        ValueKey('notification-${nextVisible.id}'),
      );
      expect(stillUnreadRow, findsOneWidget);
      expect(
        find.descendant(of: stillUnreadRow, matching: find.text('Seen')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'bell popover search filters unread rows, shows a no-match state and '
    'resets the field from both clear controls',
    (tester) async {
      size(tester, const Size(412, 880));
      final user = busiestUser();
      final unread = unreadFor(user);
      final query = partialQuery(unread);
      final expected = unread
          .where((item) => notificationMatches(item, query))
          .toList();
      expect(expected.length, lessThan(unread.length));

      await tester.pumpWidget(bellHarness(user, () {}));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('notificationBell')));
      await tester.pumpAndSettle();

      final field = find.byKey(const ValueKey('notificationPopoverSearch'));
      expect(field, findsOneWidget);
      await tester.enterText(field, query);
      await tester.pumpAndSettle();
      for (final item in unread) {
        expect(
          popoverRow(item.id),
          notificationMatches(item, query) ? findsOneWidget : findsNothing,
          reason: '${item.title} should follow the "$query" filter',
        );
      }
      // The suffix clear button restores every unread row.
      final suffixClear = find.byKey(
        const ValueKey('notificationPopoverClearSearch'),
      );
      expect(suffixClear, findsOneWidget);
      await tester.tap(suffixClear);
      await tester.pumpAndSettle();
      // Clearing the search returns More notifications to its dropdown
      // state; open it to see every unread row again.
      await openMoreNotifications(tester);
      for (final item in unread) {
        expect(popoverRow(item.id), findsOneWidget);
      }
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);

      // A query with no matches offers its own Clear search action.
      await tester.enterText(field, 'zzzz-no-such-notification');
      await tester.pumpAndSettle();
      expect(find.text('No matching notifications'), findsOneWidget);
      for (final item in unread) {
        expect(popoverRow(item.id), findsNothing);
      }
      final emptyClear = find.byKey(
        const ValueKey('notificationPopoverClearSearchEmpty'),
      );
      expect(emptyClear, findsOneWidget);
      await tester.tap(emptyClear);
      await tester.pumpAndSettle();
      expect(find.text('No matching notifications'), findsNothing);
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      expect(
        find.byKey(const ValueKey('notificationPopoverClearSearch')),
        findsNothing,
      );
      for (final item in unread) {
        expect(popoverRow(item.id), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'bell popover More notifications clears from the tray without marking '
    'read, and the inbox keeps every row and Mark all read',
    (tester) async {
      size(tester, const Size(412, 880));
      final user = busiestUser();
      final unread = unreadFor(user);
      final allItems = buildNotifications(user, repo);
      final general = unread.where((n) => !n.isImportant).toList();
      expect(unread, isNotEmpty);
      expect(general, isNotEmpty, reason: 'needs More notifications rows');

      await tester.pumpWidget(bellHarness(user, () {}));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('notificationBell')));
      await tester.pumpAndSettle();

      final card = find.byKey(const ValueKey('notificationPopover'));
      expect(card, findsOneWidget);
      // The read-state bulk action moved to See all notifications.
      expect(find.byKey(const ValueKey('popoverMarkAllRead')), findsNothing);
      expect(
        find.descendant(of: card, matching: find.text('Mark all read')),
        findsNothing,
      );
      // The More notifications dropdown toggle sits beside Clear.
      final toggle = find.byKey(const ValueKey('notificationMoreToggle'));
      final clear = find.byKey(const ValueKey('notificationPopoverClearMore'));
      expect(toggle, findsOneWidget);
      expect(clear, findsOneWidget);
      expect(
        tester.getRect(toggle).right,
        lessThanOrEqualTo(tester.getRect(clear).left + 0.5),
      );

      await openMoreNotifications(tester);
      for (final item in general) {
        expect(popoverRow(item.id), findsOneWidget);
      }

      await tester.tap(clear);
      await tester.pumpAndSettle();

      // Cleared rows leave the tray only; nothing was marked read.
      expect(card, findsOneWidget);
      for (final item in general) {
        expect(popoverRow(item.id), findsNothing);
        expect(store.isUnread(user.id, item), isTrue);
        expect(store.isRead(user.id, item.id), isFalse);
      }
      final important = unread.where((n) => n.isImportant).toList();
      for (final item in important) {
        expect(popoverRow(item.id), findsOneWidget);
      }
      expect(store.unreadCount(user.id, allItems), unread.length);
      expect(find.text('${unread.length} new'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Close the tray sheet before opening the full inbox page.
      await tester.tap(find.byKey(const ValueKey('notificationPopoverClose')));
      await tester.pumpAndSettle();
      expect(card, findsNothing);

      // The full inbox still lists every row as unread and its Mark all read
      // action works on all of them, cleared ones included.
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: UserNotificationsPage(user: user)),
        ),
      );
      await tester.pumpAndSettle();
      // Both groups start closed; opening them shows every row.
      for (final item in allItems) {
        expect(
          find.byKey(ValueKey('notification-${item.id}')),
          findsNothing,
          reason: '${item.title} waits inside its closed group',
        );
      }
      await openInboxSections(tester);
      for (final item in allItems) {
        final row = find.byKey(ValueKey('notification-${item.id}'));
        expect(row, findsOneWidget, reason: '${item.title} stays in inbox');
      }
      for (final item in general) {
        final row = find.byKey(ValueKey('notification-${item.id}'));
        expect(
          find.descendant(of: row, matching: find.text('Seen')),
          findsNothing,
          reason: '${item.title} stays unread after Clear',
        );
      }
      final markAll = find.byKey(const ValueKey('markAllNotificationsRead'));
      expect(tester.widget<OutlinedButton>(markAll).onPressed, isNotNull);
      await tester.ensureVisible(markAll);
      await tester.pumpAndSettle();
      await tester.tap(markAll);
      await tester.pumpAndSettle();
      expect(store.unreadCount(user.id, allItems), 0);
      expect(find.text('All caught up'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'full inbox searches every notification, marks one read on tap, and keeps '
    'seen rows when Mark all read runs',
    (tester) async {
      size(tester, const Size(412, 880));
      final user = busiestUser();
      final allItems = buildNotifications(user, repo);
      final unread = unreadFor(user);
      expect(allItems.length, greaterThanOrEqualTo(3));
      expect(unread, isNotEmpty);

      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: UserNotificationsPage(user: user)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Notifications'), findsOneWidget);
      await openInboxSections(tester);
      for (final item in allItems) {
        expect(find.byKey(ValueKey('notification-${item.id}')), findsOneWidget);
      }
      if (allItems.any((n) => n.isImportant)) {
        expect(find.text('Important'), findsOneWidget);
      }
      if (allItems.any((n) => !n.isImportant)) {
        expect(find.text('More notifications'), findsOneWidget);
      }

      final field = find.byKey(const ValueKey('notificationInboxSearch'));
      expect(field, findsOneWidget);
      final query = partialQuery(allItems);
      await tester.enterText(field, query);
      await tester.pumpAndSettle();
      for (final item in allItems) {
        expect(
          find.byKey(ValueKey('notification-${item.id}')),
          notificationMatches(item, query) ? findsOneWidget : findsNothing,
          reason: '${item.title} should follow the "$query" filter',
        );
      }
      expect(
        find.byKey(const ValueKey('notificationInboxClearSearch')),
        findsOneWidget,
      );

      await tester.enterText(field, 'zzzz-no-such-notification');
      await tester.pumpAndSettle();
      expect(find.text('No matching notifications'), findsOneWidget);
      final emptyClear = find.byKey(
        const ValueKey('notificationInboxClearSearchEmpty'),
      );
      expect(emptyClear, findsOneWidget);
      await tester.ensureVisible(emptyClear);
      await tester.tap(emptyClear);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      for (final item in allItems) {
        expect(find.byKey(ValueKey('notification-${item.id}')), findsOneWidget);
      }

      // Opening a row marks it read and adds the Seen chip without removing it.
      final opened = unread.first;
      final row = find.byKey(ValueKey('notification-${opened.id}'));
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      final dialog = find.byType(Dialog);
      expect(dialog, findsOneWidget);
      expect(
        find.descendant(of: dialog, matching: find.text(opened.title)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.text(opened.body)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(ValueKey('notification-${opened.id}')),
          matching: find.text('Seen'),
        ),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(of: dialog, matching: find.text('Close')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('${unread.length - 1} unread'), findsWidgets);
      expect(
        find.descendant(
          of: find.byKey(ValueKey('notification-${opened.id}')),
          matching: find.text('Seen'),
        ),
        findsOneWidget,
      );

      // Mark all read keeps every row and shows "All caught up".
      final markAll = find.byKey(const ValueKey('markAllNotificationsRead'));
      await tester.ensureVisible(markAll);
      await tester.pumpAndSettle();
      await tester.tap(markAll);
      await tester.pumpAndSettle();
      expect(store.unreadCount(user.id, allItems), 0);
      expect(find.text('All caught up'), findsOneWidget);
      for (final item in allItems) {
        final each = find.byKey(ValueKey('notification-${item.id}'));
        expect(each, findsOneWidget);
        expect(
          find.descendant(of: each, matching: find.text('Seen')),
          findsOneWidget,
        );
      }
      expect(tester.widget<OutlinedButton>(markAll).onPressed, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'inbox Important and More notifications are dropdowns; search opens any '
    'group with a match and clearing closes them again',
    (tester) async {
      size(tester, const Size(412, 880));
      final user = busiestUser();
      final allItems = buildNotifications(user, repo);
      final important = allItems.where((n) => n.isImportant).toList();
      final general = allItems.where((n) => !n.isImportant).toList();
      expect(important, isNotEmpty, reason: 'needs Important rows');
      expect(general, isNotEmpty, reason: 'needs More notifications rows');

      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: UserNotificationsPage(user: user)),
        ),
      );
      await tester.pumpAndSettle();

      final importantToggle = find.byKey(
        const ValueKey('notificationInboxImportantToggle'),
      );
      final moreToggle = find.byKey(
        const ValueKey('notificationInboxMoreToggle'),
      );
      Finder row(AppNotification item) =>
          find.byKey(ValueKey('notification-${item.id}'));
      // Null when the section has no rows to show at all (nothing matches).
      bool? isExpanded(Finder toggle) {
        if (toggle.evaluate().isEmpty) return null;
        final semantics = tester.widget<Semantics>(
          find.ancestor(of: toggle, matching: find.byType(Semantics)).first,
        );
        return semantics.properties.expanded ?? false;
      }

      // Both headers show with their counts while every list starts closed.
      expect(importantToggle, findsOneWidget);
      expect(moreToggle, findsOneWidget);
      expect(find.text('Important'), findsOneWidget);
      expect(find.text('More notifications'), findsOneWidget);
      expect(isExpanded(importantToggle), isFalse);
      expect(isExpanded(moreToggle), isFalse);
      for (final item in allItems) {
        expect(row(item), findsNothing);
      }

      // Opening Important reveals only its own rows.
      await tester.ensureVisible(importantToggle);
      await tester.pumpAndSettle();
      await tester.tap(importantToggle);
      await tester.pumpAndSettle();
      expect(isExpanded(importantToggle), isTrue);
      expect(isExpanded(moreToggle), isFalse);
      for (final item in important) {
        expect(row(item), findsOneWidget);
      }
      for (final item in general) {
        expect(row(item), findsNothing);
      }

      // Opening More notifications reveals the rest.
      await openInboxSection(tester, 'More');
      expect(isExpanded(moreToggle), isTrue);
      for (final item in general) {
        expect(row(item), findsOneWidget);
      }

      // Closing both hides every row again without changing read state.
      final unreadBefore = unreadFor(user).map((n) => n.id).toSet();
      await tester.ensureVisible(importantToggle);
      await tester.pumpAndSettle();
      await tester.tap(importantToggle);
      await tester.pumpAndSettle();
      await tester.ensureVisible(moreToggle);
      await tester.pumpAndSettle();
      await tester.tap(moreToggle);
      await tester.pumpAndSettle();
      expect(isExpanded(importantToggle), isFalse);
      expect(isExpanded(moreToggle), isFalse);
      for (final item in allItems) {
        expect(row(item), findsNothing);
      }
      expect(unreadFor(user).map((n) => n.id).toSet(), unreadBefore);
      expect(find.text('Important'), findsOneWidget);
      expect(find.text('More notifications'), findsOneWidget);

      // Search opens whichever group holds a match.
      final field = find.byKey(const ValueKey('notificationInboxSearch'));
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      final query = partialQuery(allItems);
      final importantMatches = important.any(
        (n) => notificationMatches(n, query),
      );
      final generalMatches = general.any((n) => notificationMatches(n, query));
      expect(importantMatches || generalMatches, isTrue);
      await tester.enterText(field, query);
      await tester.pumpAndSettle();
      expect(isExpanded(importantToggle), importantMatches ? isTrue : isNull);
      expect(isExpanded(moreToggle), generalMatches ? isTrue : isNull);
      for (final item in allItems) {
        expect(
          row(item),
          notificationMatches(item, query) ? findsOneWidget : findsNothing,
          reason: '${item.title} should follow the "$query" filter',
        );
      }

      // Clearing the search returns both groups to their closed state.
      final clear = find.byKey(const ValueKey('notificationInboxClearSearch'));
      await tester.ensureVisible(clear);
      await tester.pumpAndSettle();
      await tester.tap(clear);
      await tester.pumpAndSettle();
      expect(isExpanded(importantToggle), isFalse);
      expect(isExpanded(moreToggle), isFalse);
      for (final item in allItems) {
        expect(row(item), findsNothing);
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('inbox filters hide rows without changing read or pin state', (
    tester,
  ) async {
    size(tester, const Size(375, 812));
    final user = busiestUser();
    final unread = unreadFor(user);
    final seen = unread.first;
    final pinned = unread.last;
    store.markRead(user.id, seen.id);
    store.pin(user.id, pinned.id);
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: UserNotificationsPage(user: user)),
      ),
    );
    await tester.pumpAndSettle();
    await openInboxSections(tester);
    Future<void> tap(String key) async {
      final target = find.byKey(ValueKey(key));
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Finder row(AppNotification item) =>
        find.byKey(ValueKey('notification-${item.id}'));
    await tap('notificationHideUnread');
    expect(row(seen), findsOneWidget);
    expect(row(pinned), findsNothing);
    expect(store.isUnread(user.id, pinned), isTrue);
    await tap('notificationSelectAll');
    await tap('notificationUnreadOnly');
    expect(find.byKey(const ValueKey('notificationBulkClear')), findsNothing);
    expect(row(pinned), findsOneWidget);
    expect(row(seen), findsNothing);
    expect(store.isPinned(user.id, pinned.id), isTrue);
    await tap('notificationShowAll');
    await tap('notificationMarkUnread-${seen.id}');
    expect(store.isUnread(user.id, seen), isTrue);
    expect(find.byType(Dialog), findsNothing);
    await tap('markAllNotificationsRead');
    await tap('notificationUnreadOnly');
    expect(find.text('No unread notifications'), findsOneWidget);
    await tap('notificationResetFilter');
    await tap('markAllNotificationsUnread');
    expect(unreadFor(user).length, buildNotifications(user, repo).length);
    expect(store.isPinned(user.id, pinned.id), isTrue);
    expect(tester.takeException(), isNull);
  });

  test('bulk pins and explicit unread survive a repository reload', () {
    final user = busiestUser();
    const acknowledged = AppNotification(
      id: 'already-seen',
      kind: NotificationKind.system,
      title: 'Acknowledged update',
      body: 'Test notice',
      icon: Icons.info_outline,
      startsRead: true,
    );
    final events = [acknowledged, ...unreadFor(user).take(2)];
    final ids = events.map((event) => event.id).toSet();
    expect(ids, hasLength(3));
    expect(store.isUnread(user.id, acknowledged), isFalse);
    store.setManyPinned(user.id, ids, true);
    store.markAllUnread(user.id, events, includeStartsRead: true);
    final snapshot = repo.exportState();
    store.resetForTesting();
    repo.loadState(snapshot);
    expect(repo.notificationPinnedFor(user.id), ids);
    expect(repo.notificationUnreadFor(user.id), ids);
    expect(store.isUnread(user.id, acknowledged), isTrue);
    store.setManyPinned(user.id, ids, false);
    expect(repo.notificationPinnedFor(user.id), isEmpty);
    expect(repo.notificationUnreadFor(user.id), ids);
    store.markAllRead(user.id, events);
    expect(store.isUnread(user.id, acknowledged), isFalse);
  });

  testWidgets('search and read filters scope all inbox bulk actions', (
    tester,
  ) async {
    size(tester, const Size(1100, 950));
    final user = busiestUser();
    final items = buildNotifications(user, repo);
    store.markAllRead(user.id, items);
    final query = partialQuery(items);
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.dark,
        home: Scaffold(body: UserNotificationsPage(user: user)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('notificationInboxSearch')),
      query,
    );
    await tester.pumpAndSettle();
    Future<void> tap(String key) async {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
    }

    await tap('notificationHideUnread');
    await tap('notificationSelectAll');
    await tap('notificationBulkMarkUnread');
    for (final item in items) {
      expect(store.isUnread(user.id, item), notificationMatches(item, query));
    }
    await tap('notificationUnreadOnly');
    await tap('notificationSelectAll');
    await tap('notificationBulkPin');
    for (final item in items) {
      expect(
        store.isPinned(user.id, item.id),
        notificationMatches(item, query),
      );
    }
    await tap('markAllNotificationsRead');
    expect(unreadFor(user), isEmpty);
    await tap('notificationShowAll');
    await tap('markAllNotificationsUnread');
    for (final item in items) {
      expect(store.isUnread(user.id, item), notificationMatches(item, query));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Blood Bank chapter card offers Map view for a community account and the '
    'hold note uses plain language',
    (tester) async {
      size(tester, const Size(412, 980));
      final user = repo.userById('USR-038')!;
      expect(user.role, UserRole.user);
      var openedMap = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(
            body: BloodBankPage(user: user, onOpenMap: () => openedMap++),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final mapButton = find.byKey(const ValueKey('chapterMapView'));
      expect(mapButton, findsOneWidget);
      expect(
        find.descendant(of: mapButton, matching: find.text('Map view')),
        findsOneWidget,
      );
      await tester.ensureVisible(mapButton);
      await tester.pumpAndSettle();
      await tester.tap(mapButton);
      expect(openedMap, 1);

      expect(find.text('How holds work'), findsOneWidget);
      expect(
        find.textContaining('Selecting a unit does not order blood.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('A hold ends when the unit expires.'),
        findsOneWidget,
      );
      expect(find.textContaining('Holds expire with the unit'), findsNothing);
      expect(find.textContaining('cross-matching'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  Color chipColor(WidgetTester tester, String chipKey) {
    final chip = find.byKey(ValueKey('mapTypeChip-$chipKey'));
    final container = find
        .descendant(of: chip, matching: find.byType(Container))
        .first;
    final decoration = tester.widget<Container>(container).decoration;
    return (decoration! as BoxDecoration).color!;
  }

  Future<void> tapChip(WidgetTester tester, String chipKey) async {
    final chip = find.byKey(ValueKey('mapTypeChip-$chipKey'));
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pumpAndSettle();
  }

  Finder chipCheck(String chipKey) => find.descendant(
    of: find.byKey(ValueKey('mapTypeChip-$chipKey')),
    matching: find.byIcon(Icons.check_rounded),
  );

  testWidgets(
    'community map tones down blood-type chips with no matches in the '
    'selected request or donor layer',
    (tester) async {
      size(tester, const Size(1600, 900));
      final tiles = DigosVectorMap.tilesEnabled;
      DigosVectorMap.tilesEnabled = false;
      addTearDown(() => DigosVectorMap.tilesEnabled = tiles);

      final user = repo.userById('USR-038')!;
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: FindDonorPage(user: user)),
        ),
      );
      await tester.pumpAndSettle();

      // Requests layer: community requests cover only some blood types.
      await tester.tap(find.byKey(const ValueKey('findDonorHeatRequests')));
      await tester.pumpAndSettle();
      final requestTypes = repo.communityRequests
          .map((request) => request.bloodType)
          .toSet();
      expect(requestTypes, isNotEmpty);
      expect(requestTypes.length, lessThan(BloodType.values.length));
      final emptyRequestType = BloodType.values.firstWhere(
        (type) => !requestTypes.contains(type),
      );
      final presentRequestType = BloodType.values.firstWhere(
        requestTypes.contains,
      );
      final emptyKey = emptyRequestType.name;
      final presentKey = presentRequestType.name;

      // ALL is selected by default, so it carries the active layer colour.
      expect(chipColor(tester, 'all'), TabangColors.requestOrange);
      expect(chipColor(tester, emptyKey), TabangColors.lightSurfaceAlt);
      expect(chipColor(tester, presentKey), TabangColors.lightSurface);

      await tapChip(tester, emptyKey);
      final selectedEmpty = chipColor(tester, emptyKey);
      final expectedEmpty = Color.lerp(
        TabangColors.requestOrange,
        TabangColors.lightTextMuted,
        0.46,
      )!;
      expect(selectedEmpty, expectedEmpty);
      expect(selectedEmpty, isNot(TabangColors.requestOrange));
      expect(
        selectedEmpty.computeLuminance(),
        lessThan(TabangColors.requestOrange.computeLuminance()),
      );
      expect(chipCheck(emptyKey), findsOneWidget);

      await tapChip(tester, presentKey);
      expect(chipColor(tester, presentKey), TabangColors.requestOrange);
      expect(
        chipColor(tester, presentKey).computeLuminance(),
        greaterThan(selectedEmpty.computeLuminance()),
      );

      // Donor layer: pick a barangay that has donors for only some types.
      await tester.tap(find.byKey(const ValueKey('findDonorHeatDonors')));
      await tester.pumpAndSettle();
      String? barangay;
      var typesHere = <BloodType>{};
      final candidates =
          repo.users.map((account) => account.barangay).toSet().toList()
            ..sort();
      for (final place in candidates) {
        final present = BloodType.values
            .where(
              (type) => repo
                  .findDonors(bloodType: type, barangay: place)
                  .any((donor) => donor.id != user.id),
            )
            .toSet();
        if (present.isNotEmpty && present.length < BloodType.values.length) {
          barangay = place;
          typesHere = present;
          break;
        }
      }
      expect(barangay, isNotNull, reason: 'seed needs a mixed donor barangay');
      final pane = tester.widget<DigosMapPane>(find.byType(DigosMapPane));
      pane.onSelectBarangay(barangay);
      await tester.pumpAndSettle();

      await tapChip(tester, 'all');
      final emptyDonorType = BloodType.values.firstWhere(
        (type) => !typesHere.contains(type),
      );
      final presentDonorType = typesHere.first;
      final emptyDonorKey = emptyDonorType.name;
      final presentDonorKey = presentDonorType.name;
      expect(chipColor(tester, emptyDonorKey), TabangColors.lightSurfaceAlt);
      expect(chipColor(tester, presentDonorKey), TabangColors.lightSurface);

      await tapChip(tester, emptyDonorKey);
      final selectedEmptyDonor = chipColor(tester, emptyDonorKey);
      final expectedEmptyDonor = Color.lerp(
        TabangColors.donorRed,
        TabangColors.lightTextMuted,
        0.46,
      )!;
      expect(selectedEmptyDonor, expectedEmptyDonor);
      expect(selectedEmptyDonor, isNot(TabangColors.donorRed));
      expect(
        selectedEmptyDonor.computeLuminance(),
        lessThan(TabangColors.donorRed.computeLuminance()),
      );
      expect(chipCheck(emptyDonorKey), findsOneWidget);

      await tapChip(tester, presentDonorKey);
      expect(chipColor(tester, presentDonorKey), TabangColors.donorRed);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'staff operations map tones down blood-type chips with no requests or '
    'donors in the selected area',
    (tester) async {
      size(tester, const Size(1600, 900));
      final tiles = DigosVectorMap.tilesEnabled;
      DigosVectorMap.tilesEnabled = false;
      addTearDown(() => DigosVectorMap.tilesEnabled = tiles);

      final staff = repo.userById('USR-010')!;
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: OperationsMapPage(user: staff)),
        ),
      );
      await tester.pumpAndSettle();

      // Default requests layer counts pending, open and matched requests.
      final activeTypes = repo.requests
          .where(
            (request) =>
                request.status == RequestStatus.pendingReview ||
                request.status == RequestStatus.open ||
                request.status == RequestStatus.matched,
          )
          .map((request) => request.bloodType)
          .toSet();
      expect(activeTypes, isNotEmpty);
      expect(activeTypes.length, lessThan(BloodType.values.length));
      final emptyRequestType = BloodType.values.firstWhere(
        (type) => !activeTypes.contains(type),
      );
      final presentRequestType = BloodType.values.firstWhere(
        activeTypes.contains,
      );
      final emptyKey = emptyRequestType.name;
      final presentKey = presentRequestType.name;

      // ALL starts selected and carries the request layer colour.
      expect(chipColor(tester, 'all'), TabangColors.requestOrange);
      expect(chipColor(tester, emptyKey), TabangColors.lightSurfaceAlt);
      expect(chipColor(tester, presentKey), TabangColors.lightSurface);

      await tapChip(tester, emptyKey);
      final selectedEmpty = chipColor(tester, emptyKey);
      expect(
        selectedEmpty,
        Color.lerp(
          TabangColors.requestOrange,
          TabangColors.lightTextMuted,
          0.46,
        ),
      );
      expect(
        selectedEmpty.computeLuminance(),
        lessThan(TabangColors.requestOrange.computeLuminance()),
      );
      expect(chipCheck(emptyKey), findsOneWidget);

      await tapChip(tester, presentKey);
      expect(chipColor(tester, presentKey), TabangColors.requestOrange);

      // Donor layer in a barangay with no donors: every type is toned down.
      await tester.tap(find.byKey(const ValueKey('operationsHeatDonors')));
      await tester.pumpAndSettle();
      final pane = tester.widget<DigosMapPane>(find.byType(DigosMapPane));
      pane.onSelectBarangay('Dawis');
      await tester.pumpAndSettle();
      expect(
        repo.findDonors(barangay: 'Dawis').any((d) => d.id != staff.id),
        isFalse,
      );
      await tapChip(tester, 'all');
      final donorKey = BloodType.oPos.name;
      expect(chipColor(tester, donorKey), TabangColors.lightSurfaceAlt);
      await tapChip(tester, donorKey);
      final selectedDonor = chipColor(tester, donorKey);
      expect(
        selectedDonor,
        Color.lerp(TabangColors.donorRed, TabangColors.lightTextMuted, 0.46),
      );
      expect(
        selectedDonor.computeLuminance(),
        lessThan(TabangColors.donorRed.computeLuminance()),
      );
      expect(chipCheck(donorKey), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'community map visibly narrows to the selected blood type instead of '
    'showing every barangay the same',
    (tester) async {
      size(tester, const Size(1600, 900));
      final tiles = DigosVectorMap.tilesEnabled;
      DigosVectorMap.tilesEnabled = false;
      addTearDown(() => DigosVectorMap.tilesEnabled = tiles);

      final user = repo.userById('USR-038')!;
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: FindDonorPage(user: user)),
        ),
      );
      await tester.pumpAndSettle();

      // Every zone is drawn alike until a blood type is picked.
      final mapFinder = find.byType(DigosVectorMap);
      expect(tester.widget<DigosVectorMap>(mapFinder).heatFilterLabel, isNull);
      final zones = [
        for (final feature in DigosGeoData.buildBarangays())
          DigosBarangays.canonical(feature.name) ?? feature.name,
      ];
      expect(zones.length, 26);

      // Pick the type with the fewest zones so the map must drop from 26
      // painted zones to a handful.
      BloodType? sparse;
      var sparseCounts = <String, int>{};
      for (final type in BloodType.values) {
        final counts = repo.donorCountsByBarangay(bloodType: type);
        if (counts.isEmpty) continue;
        if (sparse == null || counts.length < sparseCounts.length) {
          sparse = type;
          sparseCounts = counts;
        }
      }
      expect(sparse, isNotNull);
      expect(sparseCounts.length, lessThan(zones.length));

      await tapChip(tester, sparse!.name);
      expect(
        tester.widget<DigosVectorMap>(mapFinder).heatFilterLabel,
        sparse.label,
      );
      expect(
        tester.widget<DigosMapPane>(find.byType(DigosMapPane)).heatFilterLabel,
        sparse.label,
      );

      // Matching zones carry their count on the label; the rest are muted.
      final matched = sparseCounts.entries.first;
      expect(
        find.descendant(
          of: mapFinder,
          matching: find.text('${matched.key} · ${matched.value}'),
        ),
        findsWidgets,
      );
      // Pick an unmatched zone whose label is on screen right now (the map
      // culls markers outside the camera).
      final emptyZone = zones.firstWhere(
        (zone) =>
            !sparseCounts.containsKey(zone) &&
            find
                .descendant(of: mapFinder, matching: find.text(zone))
                .evaluate()
                .isNotEmpty,
      );
      final dimmed = tester
          .widgetList<Text>(
            find.descendant(of: mapFinder, matching: find.text(emptyZone)),
          )
          .map((text) => text.style?.color)
          .whereType<Color>()
          .single;
      expect(dimmed.a, lessThan(0.6));

      // The legend names the active filter.
      expect(find.text('No ${sparse.label} donors'), findsOneWidget);

      // Clearing the filter restores the full-city view.
      await tapChip(tester, 'all');
      expect(tester.widget<DigosVectorMap>(mapFinder).heatFilterLabel, isNull);
      expect(
        find.descendant(
          of: mapFinder,
          matching: find.text('${matched.key} · ${matched.value}'),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'HelpTip dialogs render headings, colour-coded entries and dividers on a '
    'phone',
    (tester) async {
      size(tester, const Size(360, 640));
      final donor = repo.userById('USR-001')!;
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: RequestsPage(user: donor)),
        ),
      );
      await tester.pumpAndSettle();
      final otherTab = find.text('Other requests');
      await tester.ensureVisible(otherTab);
      await tester.pumpAndSettle();
      await tester.tap(otherTab);
      await tester.pumpAndSettle();

      final help = find.byIcon(Icons.help_outline);
      expect(help, findsOneWidget);
      await tester.ensureVisible(help);
      await tester.pumpAndSettle();
      await tester.tap(help);
      await tester.pumpAndSettle();

      final dialog = find.byType(Dialog);
      expect(dialog, findsOneWidget);
      for (final heading in ['Urgency', 'Request states']) {
        final headingFinder = find.descendant(
          of: dialog,
          matching: find.text(heading),
        );
        expect(headingFinder, findsOneWidget);
        final style = tester.widget<Text>(headingFinder).style!;
        expect(style.fontWeight, FontWeight.w800);
        expect(style.color, TabangColors.crimson);
      }
      // Urgency and Request states are two separate bordered groups.
      final urgencyGroup = find.byKey(const ValueKey('helpTipGroup-Urgency'));
      final statesGroup = find.byKey(
        const ValueKey('helpTipGroup-Request states'),
      );
      expect(urgencyGroup, findsOneWidget);
      expect(statesGroup, findsOneWidget);
      expect(
        tester.getRect(urgencyGroup).bottom,
        lessThanOrEqualTo(tester.getRect(statesGroup).top),
      );

      // Entry labels are the same colour-coded pills used on request cards.
      const urgencyTones = <String, Tone>{
        'Critical': Tone.danger,
        'Urgent': Tone.warning,
        'Routine': Tone.info,
      };
      const stateTones = <String, Tone>{
        'Awaiting verification': Tone.warning,
        'Open': Tone.info,
        'Matched': Tone.brand,
        'Fulfilled': Tone.success,
        'Rejected': Tone.danger,
        'Cancelled': Tone.neutral,
      };
      void expectPills(
        Finder group,
        Map<String, Tone> tones, {
        required Map<String, Tone> others,
      }) {
        for (final entry in tones.entries) {
          final pill = find.descendant(
            of: group,
            matching: find.widgetWithText(StatusPill, entry.key),
          );
          expect(
            pill,
            findsOneWidget,
            reason: '${entry.key} should be a pill in its own group',
          );
          expect(
            tester.widget<StatusPill>(pill).tone,
            entry.value,
            reason: '${entry.key} pill tone',
          );
          final labelText = find.descendant(
            of: pill,
            matching: find.text(entry.key),
          );
          expect(labelText, findsOneWidget);
          expect(
            tester.widget<Text>(labelText).style!.fontWeight,
            FontWeight.w700,
          );
        }
        for (final other in others.keys) {
          expect(
            find.descendant(
              of: group,
              matching: find.widgetWithText(StatusPill, other),
            ),
            findsNothing,
            reason: '$other belongs to the other group',
          );
        }
      }

      expectPills(urgencyGroup, urgencyTones, others: stateTones);
      expectPills(statesGroup, stateTones, others: urgencyTones);
      expect(
        find.descendant(
          of: urgencyGroup,
          matching: find.textContaining('the patient needs units now'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: dialog,
          matching: find.text(
            'Urgency is chosen when the request is posted and chapter staff '
            'can adjust it.',
          ),
        ),
        findsOneWidget,
      );
      // Hairline dividers separate entries inside each group only.
      expect(
        find.descendant(of: urgencyGroup, matching: find.byType(Divider)),
        findsNWidgets(2),
      );
      expect(
        find.descendant(of: statesGroup, matching: find.byType(Divider)),
        findsNWidgets(5),
      );

      final scrollable = find
          .descendant(of: dialog, matching: find.byType(Scrollable))
          .first;
      final position = tester.state<ScrollableState>(scrollable).position;
      expect(position.maxScrollExtent, greaterThan(0));
      await tester.drag(scrollable, const Offset(0, -260));
      await tester.pumpAndSettle();
      expect(position.pixels, greaterThan(0));
      expect(tester.takeException(), isNull);

      await tester.tap(
        find.descendant(of: dialog, matching: find.text('Got it')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'HelpTip highlights plain-hyphen status entries such as unit statuses',
    (tester) async {
      size(tester, const Size(412, 880));
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: HelpTip(
              title: 'Unit statuses',
              message:
                  'Available - ready for allocation.\n\n'
                  'Reserved - held for a patient or a verified request.\n\n'
                  'Quarantined - kept out of allocation for screening.\n\n'
                  'Expired - past the component shelf life and never usable.',
            ),
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.help_outline));
      await tester.pumpAndSettle();

      final dialog = find.byType(Dialog);
      expect(dialog, findsOneWidget);
      const expected = <String, Color>{
        'Available': TabangColors.success,
        'Reserved': TabangColors.warning,
        'Quarantined': TabangColors.warning,
        'Expired': TabangColors.danger,
      };
      // A single heading-less group still gets its own bordered box.
      final group = find.byKey(const ValueKey('helpTipGroup-entries'));
      expect(group, findsOneWidget);
      expect(
        find.descendant(
          of: group,
          matching: find.widgetWithText(StatusPill, 'Available'),
        ),
        findsOneWidget,
      );
      for (final entry in expected.entries) {
        final pill = find.descendant(
          of: group,
          matching: find.widgetWithText(StatusPill, entry.key),
        );
        expect(pill, findsOneWidget);
        final labelFinder = find.descendant(
          of: pill,
          matching: find.text(entry.key),
        );
        expect(labelFinder, findsOneWidget);
        final style = tester.widget<Text>(labelFinder).style!;
        expect(style.color, entry.value);
        expect(style.fontWeight, FontWeight.w700);
      }
      expect(
        find.descendant(
          of: dialog,
          matching: find.text('ready for allocation.'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.byType(Divider)),
        findsNWidgets(3),
      );
      await tester.tap(
        find.descendant(of: dialog, matching: find.text('Got it')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
    },
  );

  testWidgets(
    'popover has a visible close button that dismisses it and fits a narrow '
    'phone',
    (tester) async {
      size(tester, const Size(360, 720));
      final user = busiestUser();
      expect(unreadFor(user), isNotEmpty);

      await tester.pumpWidget(bellHarness(user, () {}));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('notificationBell')));
      await tester.pumpAndSettle();

      final cardFinder = find.byKey(const ValueKey('notificationPopover'));
      expect(cardFinder, findsOneWidget);
      final closeFinder = find.byKey(
        const ValueKey('notificationPopoverClose'),
      );
      expect(closeFinder, findsOneWidget);
      expect(find.byTooltip('Close notifications'), findsOneWidget);
      final cardRect = tester.getRect(cardFinder);
      final closeRect = tester.getRect(closeFinder);
      expect(closeRect.width, greaterThanOrEqualTo(36));
      expect(closeRect.height, greaterThanOrEqualTo(36));
      expect(closeRect.left, greaterThanOrEqualTo(cardRect.left));
      expect(closeRect.right, lessThanOrEqualTo(cardRect.right));
      expect(closeRect.top, greaterThanOrEqualTo(cardRect.top));
      // Without the bulk read action the header stays compact; the title and
      // the More notifications controls stay inside the card too.
      expect(find.byKey(const ValueKey('popoverMarkAllRead')), findsNothing);
      for (final label in ['Notifications', 'MORE NOTIFICATIONS', 'Clear']) {
        final rect = tester.getRect(find.text(label).first);
        expect(rect.left, greaterThanOrEqualTo(cardRect.left));
        expect(rect.right, lessThanOrEqualTo(cardRect.right));
      }
      expect(tester.takeException(), isNull);

      await tester.tap(closeFinder);
      await tester.pumpAndSettle();
      expect(cardFinder, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('popover card is opaque and slides in without fading', (
    tester,
  ) async {
    size(tester, const Size(412, 880));
    final user = busiestUser();

    await tester.pumpWidget(bellHarness(user, () {}));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('notificationBell')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));

    final cardFinder = find.byKey(const ValueKey('notificationPopover'));
    expect(cardFinder, findsOneWidget);
    // Mid-transition the card must already be fully opaque; a fading route
    // let the page underneath bleed through the tray.
    final fading = tester
        .widgetList<FadeTransition>(
          find.ancestor(of: cardFinder, matching: find.byType(FadeTransition)),
        )
        .where((field) => field.opacity.value < 0.999);
    expect(fading, isEmpty);

    await tester.pumpAndSettle();
    final material = tester.widget<Material>(
      find.descendant(of: cardFinder, matching: find.byType(Material)).first,
    );
    expect(material.color, isNotNull);
    expect(material.color!.a, 1.0);
  });

  testWidgets(
    'popover header stays compact and the More dropdown fits a narrow phone',
    (tester) async {
      size(tester, const Size(320, 700));
      final user = busiestUser();
      await tester.pumpWidget(bellHarness(user, () {}));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('notificationBell')));
      await tester.pumpAndSettle();
      final card = tester.getRect(
        find.byKey(const ValueKey('notificationPopover')),
      );
      final help = tester.getRect(
        find.byKey(const ValueKey('notificationPopoverHelp')),
      );
      final close = tester.getRect(
        find.byKey(const ValueKey('notificationPopoverClose')),
      );
      final toggle = tester.getRect(
        find.byKey(const ValueKey('notificationMoreToggle')),
      );
      final clear = tester.getRect(
        find.byKey(const ValueKey('notificationPopoverClearMore')),
      );
      expect(close.left - help.right, greaterThanOrEqualTo(8));
      // The header ends with Close now; the dropdown sits below the list.
      expect(find.byKey(const ValueKey('popoverMarkAllRead')), findsNothing);
      expect(toggle.top, greaterThanOrEqualTo(close.bottom));
      expect(toggle.right, lessThanOrEqualTo(clear.left + 0.5));
      expect(clear.right, lessThanOrEqualTo(card.right));
      expect(toggle.left, greaterThanOrEqualTo(card.left));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'expanded sidebar bell highlights its row while it has unread items at large text',
    (tester) async {
      size(tester, const Size(320, 720));
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final user = busiestUser();
      final items = buildNotifications(user, repo);
      expect(unreadFor(user), isNotEmpty);

      Widget harness({required bool onDark}) => MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(
          backgroundColor: onDark ? TabangColors.crimsonDark : null,
          body: Center(
            child: SizedBox(
              width: onDark ? 154 : 158,
              child: NotificationBellButton(
                user: user,
                onOpen: () {},
                expanded: true,
                onDarkSurface: onDark,
              ),
            ),
          ),
        ),
      );

      Material row() => tester.widget<Material>(
        find.byKey(const ValueKey('notificationBellRow')),
      );

      await tester.pumpWidget(harness(onDark: false));
      await tester.pumpAndSettle();
      final lightFill = row().color!;
      expect(lightFill.a, greaterThan(0.25));
      final lightShape = row().shape! as RoundedRectangleBorder;
      expect(lightShape.side.style, BorderStyle.solid);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(harness(onDark: true));
      await tester.pumpAndSettle();
      final darkFill = row().color!;
      expect(darkFill.a, greaterThan(0.05));
      expect(tester.takeException(), isNull);

      // Once everything is read the row goes back to a quiet, transparent
      // state instead of staying highlighted.
      store.markAllRead(user.id, items);
      await tester.pumpWidget(harness(onDark: false));
      await tester.pumpAndSettle();
      expect(row().color!.a, 0);
      final plainShape = row().shape! as RoundedRectangleBorder;
      expect(plainShape.side, BorderSide.none);
    },
  );
}
