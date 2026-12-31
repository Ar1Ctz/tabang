import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabang/core/models.dart';
import 'package:tabang/core/notifications.dart';
import 'package:tabang/core/repository.dart';
import 'package:tabang/screens/admin/admin_shell.dart';
import 'package:tabang/screens/donor/donor_shell.dart';
import 'package:tabang/screens/donor/find_donor_page.dart';
import 'package:tabang/screens/shared/about_help_page.dart';
import 'package:tabang/screens/shared/settings_page.dart';
import 'package:tabang/theme.dart';
import 'package:tabang/widgets/common.dart';
import 'package:tabang/widgets/digos_map_pane.dart';
import 'package:tabang/widgets/digos_vector_map.dart';
import 'package:tabang/widgets/notification_bell.dart';

/// Regression coverage for the round that fixed:
///  * the welcome-guide replay bubble after "Start exploring",
///  * the bottom bar hiding on an empty inbox,
///  * the notification popover scrolling,
///  * pin/settings/about/menu consistency between the two portals,
///  * the sign-out confirmation layout,
///  * community drive pins opening details with "Map view".
void main() {
  final repo = TabangRepository.instance;

  setUp(() {
    repo.resetForTesting();
    NotificationReadStore.instance.resetForTesting();
  });

  void size(WidgetTester tester, Size value) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = value;
    addTearDown(tester.view.reset);
  }

  Widget donorShell(AppUser user) => MaterialApp(
    theme: TabangTheme.light,
    home: DonorShell(
      user: user,
      themeMode: ThemeMode.light,
      onThemeModeChanged: (_) {},
    ),
  );

  Widget adminShell(AppUser user) => MaterialApp(
    theme: TabangTheme.light,
    home: AdminShell(
      user: user,
      themeMode: ThemeMode.light,
      onThemeModeChanged: (_) {},
    ),
  );

  Future<void> startPastIntro(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      final start = find.text('Start exploring');
      if (start.evaluate().isNotEmpty) {
        await tester.tap(start.last);
        await tester.pumpAndSettle();
        continue;
      }
      final gotIt = find.byKey(const ValueKey('tabTipGotIt'));
      if (gotIt.evaluate().isNotEmpty) {
        await tester.tap(gotIt.last);
        await tester.pumpAndSettle();
        continue;
      }
      break;
    }
    await tester.pumpAndSettle();
  }

  Future<void> openAboutAndReplay(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Account').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('About & Help').last);
    await tester.pumpAndSettle();
    expect(find.byType(AboutHelpPage), findsOneWidget);

    // The welcome-guide replay tile lives in About & Help.
    final open = find.byKey(const ValueKey('openWelcomeGuide'));
    await tester.ensureVisible(open);
    await tester.pumpAndSettle();
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.textContaining('Welcome,'), findsOneWidget);

    final start = find.text('Start exploring');
    expect(start, findsOneWidget);
    await tester.tap(start);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Replaying the welcome guide on desktop puts the Home bubble beside the '
    'sidebar inside the window',
    (tester) async {
      size(tester, const Size(1280, 800));
      final user = repo.userById('USR-001')!;
      repo.signIn(user);
      await tester.pumpWidget(donorShell(user));
      await tester.pumpAndSettle();
      await startPastIntro(tester);

      await openAboutAndReplay(tester);

      expect(find.text('TUTORIAL · HOME'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final tip = find.byKey(const ValueKey('tabTipCard'));
      expect(tester.widget<Material>(tip).elevation, greaterThan(0));
      final card = tester.getRect(tip);
      // Beside the sidebar item, not floating over the header or off-screen.
      expect(card.left, greaterThan(180));
      expect(card.top, greaterThanOrEqualTo(0));
      expect(card.right, lessThanOrEqualTo(1280));
      expect(card.bottom, lessThanOrEqualTo(800));
      final gotIt = tester.getRect(find.byKey(const ValueKey('tabTipGotIt')));
      expect(gotIt.left, greaterThanOrEqualTo(card.left));
      expect(gotIt.bottom, lessThanOrEqualTo(card.bottom));
    },
  );

  testWidgets(
    'Replaying the welcome guide on a phone keeps the Home bubble and its '
    'Got it button fully above the bottom bar',
    (tester) async {
      size(tester, const Size(412, 880));
      final user = repo.userById('USR-001')!;
      repo.signIn(user);
      await tester.pumpWidget(donorShell(user));
      await tester.pumpAndSettle();
      await startPastIntro(tester);

      await openAboutAndReplay(tester);

      expect(find.text('TUTORIAL · HOME'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final tip = find.byKey(const ValueKey('tabTipCard'));
      expect(tester.widget<Material>(tip).elevation, greaterThan(0));
      final card = tester.getRect(tip);
      expect(card.left, greaterThanOrEqualTo(0));
      expect(card.right, lessThanOrEqualTo(412));
      expect(card.top, greaterThanOrEqualTo(0));
      // Leaves room for the bottom navigation destination and its pointer.
      expect(card.bottom, lessThanOrEqualTo(880 - 64));
      final gotIt = tester.getRect(find.byKey(const ValueKey('tabTipGotIt')));
      expect(gotIt.left, greaterThanOrEqualTo(card.left));
      expect(gotIt.top, greaterThanOrEqualTo(card.top));
      expect(gotIt.right, lessThanOrEqualTo(card.right));
      expect(gotIt.bottom, lessThanOrEqualTo(card.bottom));
    },
  );

  for (final portal in ['community', 'staff']) {
    testWidgets(
      'Empty Conversations keeps the bottom bar on the $portal phone portal',
      (tester) async {
        size(tester, const Size(412, 880));
        final base = portal == 'community'
            ? repo.userById('USR-038')!
            : repo.userById('USR-010')!;
        // Staff accounts are seeded into the staff room, so build a staff
        // profile that has not been added to any thread to exercise the empty
        // inbox layout on the staff portal too.
        final user = portal == 'community'
            ? base
            : AppUser(
                id: 'USR-EMPTY',
                firstName: base.firstName,
                lastName: base.lastName,
                alias: base.alias,
                email: base.email,
                phone: base.phone,
                barangay: base.barangay,
                role: base.role,
                registeredOn: base.registeredOn,
                status: AccountStatus.verified,
                onboardingCompleted: true,
                photoAsset: base.photoAsset,
              );
        expect(repo.threadsFor(user.id), isEmpty);
        if (portal == 'community') repo.signIn(user);
        await tester.pumpWidget(
          portal == 'community' ? donorShell(user) : adminShell(user),
        );
        await tester.pumpAndSettle();
        await startPastIntro(tester);

        final messagesTab = find.text('Messages').last;
        await tester.tap(messagesTab);
        await tester.pumpAndSettle();
        expect(find.textContaining('No conversations'), findsWidgets);

        final phoneBar = find.byKey(const ValueKey('phoneNavigationBar'));
        expect(phoneBar, findsOneWidget);
        expect(tester.getSize(phoneBar).height, 80);
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Notification popover shows five unread Important rows, scrolls the rest '
    'with mouse or touch, and keeps header and footer inside the card',
    (tester) async {
      size(tester, const Size(412, 880));
      final store = NotificationReadStore.instance;
      AppUser? target;
      for (final candidate in repo.users) {
        final unread = buildNotifications(
          candidate,
          repo,
        ).where((n) => store.isUnread(candidate.id, n)).toList();
        final important = unread.where((n) => n.isImportant).length;
        final general = unread.where((n) => !n.isImportant).length;
        if (important >= 6 && general >= 1) {
          target = candidate;
          break;
        }
      }
      expect(
        target,
        isNotNull,
        reason: 'seed needs a user with 6+ unread Important and an unread More',
      );
      final user = target!;
      final unread = buildNotifications(
        user,
        repo,
      ).where((n) => store.isUnread(user.id, n)).toList();
      final important = unread.where((n) => n.isImportant).toList();
      expect(unread.where((n) => !n.isImportant), isNotEmpty);
      expect(important.length, greaterThanOrEqualTo(6));

      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(
            body: SafeArea(
              child: Align(
                alignment: Alignment.topRight,
                child: NotificationBellButton(user: user, onOpen: () {}),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('notificationBell')));
      await tester.pumpAndSettle();

      final cardFinder = find.byKey(const ValueKey('notificationPopover'));
      final listFinder = find.byKey(const ValueKey('notificationPopoverList'));
      expect(cardFinder, findsOneWidget);
      expect(listFinder, findsOneWidget);
      expect(find.text('Notifications'), findsOneWidget);
      expect(find.text('${unread.length} new'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('notificationPopoverSearch')),
        findsOneWidget,
      );

      final cardRect = tester.getRect(cardFinder);
      expect(cardRect.top, greaterThanOrEqualTo(0));
      expect(cardRect.bottom, lessThanOrEqualTo(880));
      final headerRect = tester.getRect(find.text('Notifications'));
      expect(headerRect.top, greaterThanOrEqualTo(cardRect.top));
      expect(headerRect.bottom, lessThanOrEqualTo(cardRect.bottom));
      final footerFinder = find.byKey(
        const ValueKey('notificationPopoverSeeAll'),
      );
      final footerRect = tester.getRect(footerFinder);
      expect(footerRect.bottom, lessThanOrEqualTo(cardRect.bottom));

      // The viewport is exactly the Important header plus five fixed rows.
      const rowHeight = 58.0;
      const sectionHeight = 32.0;
      final listRect = tester.getRect(listFinder);
      expect(listRect.height, closeTo(sectionHeight + rowHeight * 5, 0.6));
      for (var i = 0; i < 5; i++) {
        final row = find.byKey(ValueKey('popover-${important[i].id}'));
        expect(row, findsOneWidget);
        final rect = tester.getRect(row);
        expect(rect.height, closeTo(rowHeight, 0.5));
        expect(rect.top, greaterThanOrEqualTo(listRect.top - 0.5));
        expect(rect.bottom, lessThanOrEqualTo(listRect.bottom + 0.5));
      }
      // The sixth Important row starts below the five-row fold.
      final sixth = find.byKey(
        ValueKey('popover-${important[5].id}'),
        skipOffstage: false,
      );
      expect(sixth, findsOneWidget);
      expect(
        tester.getRect(sixth).top,
        greaterThanOrEqualTo(listRect.bottom - 0.5),
      );

      ScrollPosition position() => tester
          .state<ScrollableState>(
            find.descendant(of: listFinder, matching: find.byType(Scrollable)),
          )
          .position;
      expect(position().maxScrollExtent, greaterThan(0));
      expect(position().pixels, 0);

      // Mouse wheel/drag: the popover used to ignore mouse drags.
      final center = tester.getCenter(listFinder);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: center);
      addTearDown(mouse.removePointer);
      await tester.pump();
      await mouse.down(center);
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await mouse.moveBy(const Offset(0, -30));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await mouse.up();
      await tester.pumpAndSettle();
      final afterMouse = position().pixels;
      expect(afterMouse, greaterThan(0));

      // Touch drag on the same list keeps scrolling (back toward the top).
      await tester.timedDrag(
        listFinder,
        const Offset(0, 80),
        const Duration(milliseconds: 300),
      );
      await tester.pumpAndSettle();
      expect(position().pixels, lessThan(afterMouse));

      // Scrolling to the end reaches the last notification in the list and
      // brings the sixth Important row fully into view.
      await tester.drag(listFinder, const Offset(0, -1200));
      await tester.pumpAndSettle();
      expect(position().pixels, closeTo(position().maxScrollExtent, 1));
      final sixthRect = tester.getRect(sixth);
      expect(sixthRect.bottom, lessThanOrEqualTo(listRect.bottom + 0.5));

      // More notifications opens as its own list with its own scroll
      // position; it starts collapsed behind the dropdown toggle.
      final moreToggle = find.byKey(const ValueKey('notificationMoreToggle'));
      expect(moreToggle, findsOneWidget);
      expect(
        find.byKey(const ValueKey('notificationPopoverMoreList')),
        findsNothing,
      );
      await tester.tap(moreToggle);
      await tester.pumpAndSettle();
      final moreFinder = find.byKey(
        const ValueKey('notificationPopoverMoreList'),
      );
      expect(moreFinder, findsOneWidget);
      final morePosition = tester
          .state<ScrollableState>(
            find.descendant(of: moreFinder, matching: find.byType(Scrollable)),
          )
          .position;
      expect(morePosition.pixels, 0);
      // Expanding More shrinks the Important viewport but keeps its scroll
      // offset; the two lists do not share a controller.
      expect(position().pixels, closeTo(afterMouse, 1));

      // The footer is pinned; it never scrolls away with the rows.
      expect(
        tester.getRect(footerFinder).bottom,
        lessThanOrEqualTo(cardRect.bottom),
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final portal in ['community', 'staff']) {
    testWidgets(
      'Phone $portal portal keeps the bottom-bar pin in the account menu and '
      'the Settings switch, with no pin in pushed page headers',
      (tester) async {
        size(tester, const Size(412, 880));
        final user = portal == 'community'
            ? repo.userById('USR-038')!
            : repo.userById('USR-010')!;
        repo.signIn(user);
        await tester.pumpWidget(
          portal == 'community' ? donorShell(user) : adminShell(user),
        );
        await tester.pumpAndSettle();
        await startPastIntro(tester);

        // Account menu carries the pin, and flips its label once pinned.
        await tester.tap(find.byTooltip('Account').first);
        await tester.pumpAndSettle();
        expect(find.text('Pin bottom bar'), findsOneWidget);
        await tester.tap(find.text('Pin bottom bar'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Account').first);
        await tester.pumpAndSettle();
        expect(find.text('Unpin bottom bar'), findsOneWidget);
        await tester.tap(find.text('Unpin bottom bar'));
        await tester.pumpAndSettle();

        // Settings keeps the pin row; its header no longer repeats the pin as
        // an icon button.
        await tester.tap(find.byTooltip('Account').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Settings').last);
        await tester.pumpAndSettle();
        expect(find.byType(SettingsPage), findsOneWidget);
        expect(find.byKey(const ValueKey('phoneNavPinButton')), findsNothing);
        expect(find.byTooltip('Pin bottom bar'), findsNothing);

        Switch pinSwitch() => tester.widget<Switch>(
          find.descendant(
            of: find
                .ancestor(
                  of: find.text('Pin bottom bar'),
                  matching: find.byType(Row),
                )
                .first,
            matching: find.byType(Switch),
          ),
        );
        expect(pinSwitch().value, isFalse);
        expect(find.text('Slim navigation rails'), findsNothing);
        final phoneSize = tester.view.physicalSize;
        tester.view.physicalSize = const Size(1280, 800);
        await tester.pumpAndSettle();
        expect(find.text('Slim navigation rails'), findsOneWidget);
        expect(find.text('Pin bottom bar'), findsNothing);
        tester.view.physicalSize = phoneSize;
        await tester.pumpAndSettle();
        expect(find.text('Slim navigation rails'), findsNothing);
        expect(pinSwitch().value, isFalse);
        // The Appearance section includes the text-size choices, so the pin
        // row sits below the fold on a phone.
        await tester.ensureVisible(find.text('Pin bottom bar'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Pin bottom bar'));
        await tester.pumpAndSettle();
        expect(pinSwitch().value, isTrue);

        // The account menu shows the same state the switch just set.
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Account').first);
        await tester.pumpAndSettle();
        expect(find.text('Unpin bottom bar'), findsOneWidget);
        await tester.tap(find.byTooltip('Account').first);
        await tester.pumpAndSettle();

        // About & Help has no pin button in its header either.
        await tester.tap(find.byTooltip('Account').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('About & Help').last);
        await tester.pumpAndSettle();
        expect(find.byType(AboutHelpPage), findsOneWidget);
        expect(find.byKey(const ValueKey('phoneNavPinButton')), findsNothing);
        expect(find.byIcon(Icons.push_pin), findsNothing);
        expect(find.byIcon(Icons.push_pin_outlined), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final portal in ['community', 'staff']) {
    testWidgets(
      'Desktop $portal account menu matches the other portal and omits the '
      'phone-only pin',
      (tester) async {
        size(tester, const Size(1280, 800));
        final user = portal == 'community'
            ? repo.userById('USR-038')!
            : repo.userById('USR-010')!;
        repo.signIn(user);
        await tester.pumpWidget(
          portal == 'community' ? donorShell(user) : adminShell(user),
        );
        await tester.pumpAndSettle();
        await startPastIntro(tester);

        await tester.tap(find.byTooltip('Account').first);
        await tester.pumpAndSettle();
        expect(find.text('Settings'), findsOneWidget);
        expect(find.text('About & Help'), findsOneWidget);
        expect(find.text('Pin bottom bar'), findsNothing);
        expect(find.text('Unpin bottom bar'), findsNothing);
        expect(find.byKey(const ValueKey('phoneNavPinButton')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Sign-out confirmation keeps Cancel and Sign out together at the bottom '
    'right of the dialog',
    (tester) async {
      size(tester, const Size(412, 880));
      final user = repo.userById('USR-038')!;
      repo.signIn(user);
      await tester.pumpWidget(donorShell(user));
      await tester.pumpAndSettle();
      await startPastIntro(tester);

      await tester.tap(find.byTooltip('Account').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign out').last);
      await tester.pumpAndSettle();

      final dialog = find.byType(TabangDialog);
      expect(dialog, findsOneWidget);
      expect(find.text('Sign out?'), findsOneWidget);
      final dialogRect = tester.getRect(dialog);
      final cancel = tester.getRect(
        find.ancestor(
          of: find.descendant(of: dialog, matching: find.text('Cancel')),
          matching: find.byType(TextButton),
        ),
      );
      final confirm = tester.getRect(
        find.ancestor(
          of: find.descendant(of: dialog, matching: find.text('Sign out')),
          matching: find.byType(FilledButton),
        ),
      );
      // Same row, adjacent with the shared 10 px gap, hugging the right inset.
      expect((cancel.center.dy - confirm.center.dy).abs(), lessThan(2));
      expect(confirm.left - cancel.right, inInclusiveRange(8, 14));
      expect(dialogRect.right - confirm.right, inInclusiveRange(16, 40));
      expect(cancel.left, greaterThan(dialogRect.left));
      expect(tester.takeException(), isNull);

      await tester.tap(
        find.descendant(of: dialog, matching: find.text('Cancel')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(TabangDialog), findsNothing);
      expect(repo.currentUser?.id, 'USR-038');
    },
  );

  testWidgets(
    'phone headers keep clear space between the notification bell and profile '
    'menu in both portals',
    (tester) async {
      size(tester, const Size(412, 880));
      for (final portal in ['community', 'staff']) {
        final user = repo.userById(
          portal == 'community' ? 'USR-038' : 'USR-011',
        )!;
        if (portal == 'community') repo.signIn(user);
        await tester.pumpWidget(
          portal == 'community' ? donorShell(user) : adminShell(user),
        );
        await tester.pumpAndSettle();
        await startPastIntro(tester);

        final bell = find.byKey(const ValueKey('notificationBell'));
        final account = find.byKey(const ValueKey('accountMenuButton'));
        expect(bell, findsOneWidget, reason: portal);
        expect(account, findsOneWidget, reason: portal);
        final bellRect = tester.getRect(bell);
        final accountRect = tester.getRect(account);
        expect(
          accountRect.left - bellRect.right,
          greaterThanOrEqualTo(TabangSpace.sm),
          reason: '$portal header gap',
        );
        expect(tester.takeException(), isNull, reason: portal);
      }
    },
  );

  testWidgets(
    'Community drive pins open that drive\'s details and Map view selects and '
    'highlights it',
    (tester) async {
      size(tester, const Size(412, 880));
      final tiles = DigosVectorMap.tilesEnabled;
      DigosVectorMap.tilesEnabled = false;
      addTearDown(() => DigosVectorMap.tilesEnabled = tiles);
      final user = repo.userById('USR-038')!;
      repo.signIn(user);
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(
            body: FindDonorPage(user: user, onOpenDiscover: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final pane = tester.widget<DigosMapPane>(find.byType(DigosMapPane));
      expect(pane.drives, isNotEmpty);
      final marker = pane.drives.first;
      final drive = repo.drives.firstWhere(
        (d) => d.title == marker.title && d.status != 'Completed',
      );
      expect(marker.onTap, isNotNull);

      marker.onTap!.call();
      await tester.pumpAndSettle();
      final dialog = find.byType(AlertDialog);
      expect(dialog, findsOneWidget);
      expect(
        find.descendant(of: dialog, matching: find.text(drive.title)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.text(drive.venue)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.text('Map view')),
        findsOneWidget,
      );

      await tester.tap(
        find.descendant(of: dialog, matching: find.text('Map view')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);

      final selected = tester.widget<DigosMapPane>(find.byType(DigosMapPane));
      final highlighted = selected.drives.where((m) => m.highlighted);
      expect(highlighted, isNotEmpty);
      expect(highlighted.first.title, drive.title);
      expect(tester.takeException(), isNull);
    },
  );
}
