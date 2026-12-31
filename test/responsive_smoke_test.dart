import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabang/core/models.dart';
import 'package:tabang/core/repository.dart';
import 'package:tabang/screens/admin/admin_overview.dart';
import 'package:tabang/screens/admin/admin_shell.dart';
import 'package:tabang/screens/admin/chat_moderation_page.dart';
import 'package:tabang/screens/admin/donor_register_page.dart';
import 'package:tabang/screens/admin/inventory_management.dart';
import 'package:tabang/screens/auth/login_screen.dart';
import 'package:tabang/screens/auth/register_screen.dart';
import 'package:tabang/screens/donor/blood_bank_page.dart';
import 'package:tabang/screens/donor/discover_page.dart';
import 'package:tabang/screens/donor/donor_shell.dart';
import 'package:tabang/screens/donor/find_donor_page.dart';
import 'package:tabang/screens/shared/settings_page.dart';
import 'package:tabang/theme.dart';
import 'package:tabang/widgets/common.dart';

/// Narrow-screen smoke tests for the three densest surfaces.
///
/// These do not try to reproduce a full device; they pin the logical viewport
/// to a small phone and fail on the RenderFlex overflow that a desktop-first
/// layout would otherwise hide until release.
void main() {
  final repo = TabangRepository.instance;

  setUp(repo.resetForTesting);

  Future<void> usePhone(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Widget host(Widget child) {
    return MaterialApp(
      theme: TabangTheme.light,
      home: Scaffold(body: child),
    );
  }

  /// Shells introduce themselves on first open: the welcome guide appears
  /// first, then a pointing tip bubble for the landing tab. Tests that drive
  /// the shell itself skip every tip at the welcome guide so the bubble never
  /// sits over the page they are about to inspect.
  Future<void> dismissTours(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      final start = find.text('Start exploring');
      if (start.evaluate().isNotEmpty) {
        final skip = find.byKey(const ValueKey('welcomeSkipTips'));
        if (skip.evaluate().isNotEmpty) {
          await tester.ensureVisible(skip.last);
          await tester.pumpAndSettle();
          await tester.tap(skip.last);
        } else {
          await tester.tap(start.last);
        }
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

  testWidgets('login form scrolls on a phone without a stray scrollbar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: LoginScreen(
          themeMode: ThemeMode.light,
          onThemeModeChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    // One slim, transient rail — not the persistent Material scrollbar that
    // used to sit down the edge of the phone-sized window.
    expect(find.byKey(const ValueKey('loginScrollbar')), findsOneWidget);
    expect(find.byType(Scrollbar), findsOneWidget);
    final scrollbar = tester.widget<Scrollbar>(
      find.byKey(const ValueKey('loginScrollbar')),
    );
    expect(scrollbar.thickness, 4);
    expect(scrollbar.interactive, isFalse);

    // The form still scrolls all the way to the demo accounts.
    await tester.drag(
      find.byKey(const ValueKey('loginScrollView')),
      const Offset(0, -420),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Demo Accounts'), findsOneWidget);

    for (final role in [
      'Community',
      'Recipient',
      'Donor',
      'Inactive donor',
      'Staff',
      'Admin',
    ]) {
      expect(find.text(role), findsOneWidget);
    }
    await tester.ensureVisible(find.text('Donor'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Donor'));
    await tester.pumpAndSettle();
    // Choosing a demo role only fills the form; the user still presses
    // Sign in, so the normal credential check runs.
    expect(repo.currentUser, isNull);
    expect(find.text('juan.delacruz@tabang.app'), findsOneWidget);

    final signIn = find.widgetWithText(ElevatedButton, 'Sign in');
    await tester.ensureVisible(signIn);
    await tester.pumpAndSettle();
    await tester.tap(signIn);
    await tester.pumpAndSettle();
    expect(repo.currentUser?.role, UserRole.donor);
  });

  testWidgets('registration asks for the name parts on a phone', (
    tester,
  ) async {
    await usePhone(tester);

    await tester.pumpWidget(
      MaterialApp(theme: TabangTheme.light, home: const RegisterScreen()),
    );
    await tester.pumpAndSettle();

    expect(find.text('First name'), findsOneWidget);
    expect(find.text('Middle name (optional)'), findsOneWidget);
    expect(find.text('Last name'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('home rails and cards fit a 360 px phone', (tester) async {
    await usePhone(tester);
    final user = repo.userById('USR-038')!;

    await tester.pumpWidget(host(DiscoverPage(user: user)));
    await tester.pumpAndSettle();

    expect(find.text('Home'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('blood bank table, selection bar and dialog fit a phone', (
    tester,
  ) async {
    await usePhone(tester);
    final user = repo.userById('USR-038')!;

    await tester.pumpWidget(host(BloodBankPage(user: user)));
    await tester.pumpAndSettle();

    expect(find.text('Blood Bank'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // The table is horizontally scrollable, but its checkbox column stays
    // reachable so a phone user can still select a unit.
    final checkbox = find.byType(Checkbox).first;
    await tester.ensureVisible(checkbox);
    await tester.pumpAndSettle();
    await tester.tap(checkbox);
    await tester.pumpAndSettle();

    expect(find.text('1 unit selected'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final request = find.text('Request blood').first;
    await tester.ensureVisible(request);
    await tester.pumpAndSettle();
    await tester.tap(request);
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Post a blood request'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // Scheduling regression: picking Saturday must rebuild the Time list to
    // the published half-day hours (8–11), not keep a weekday hour that the
    // selected day does not offer.
    final dayDropdown = find.byType(DropdownButton<DateTime>);
    await tester.ensureVisible(dayDropdown);
    await tester.pumpAndSettle();
    await tester.tap(dayDropdown);
    await tester.pumpAndSettle();
    // "Sat," only matches the menu labels ("Sat, Nov 14"); the schedule blurb
    // uses "Sat 8–11" and must not be tapped.
    await tester.tap(find.textContaining('Sat,').first);
    await tester.pumpAndSettle();

    final timeDropdown = tester.widget<DropdownButton<int>>(
      find.byType(DropdownButton<int>),
    );
    final saturday = repo
        .bloodBankSlots(days: 14)
        .where((slot) => slot.weekday == DateTime.saturday)
        .first;
    expect(
      timeDropdown.items!.map((item) => item.value).toList(),
      TabangRepository.bloodBankSaturdayHours,
    );
    expect(timeDropdown.value, saturday.hour);
    expect(tester.takeException(), isNull);
  });

  testWidgets('find donor map switch and list fit a 360 px phone', (
    tester,
  ) async {
    await usePhone(tester);
    final donor = repo.userById('USR-001')!;
    await tester.pumpWidget(host(FindDonorPage(user: donor)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // The blood-type row is wider than a phone; a visible scrollbar is the
    // only cue that more chips sit off-screen.
    expect(find.byKey(const ValueKey('mapChipScrollbar')), findsOneWidget);

    // The split handle belongs to the map/list boundary, not the Donors tab:
    // it stays available on Facilities and Drives too.
    final splitHandle = find.byKey(const ValueKey('mapSplitHandle'));
    final donationTabs = find.byType(SegmentedButton<int>);
    await tester.tap(
      find.descendant(of: donationTabs, matching: find.text('Facilities')),
    );
    await tester.pumpAndSettle();
    expect(splitHandle, findsOneWidget);
    await tester.tap(
      find.descendant(of: donationTabs, matching: find.text('Drives')),
    );
    await tester.pumpAndSettle();
    expect(splitHandle, findsOneWidget);
    await tester.tap(
      find.descendant(of: donationTabs, matching: find.text('Donors')),
    );
    await tester.pumpAndSettle();

    // Pull the divider down: map-only with a "Show donor list" bubble.
    await tester.drag(splitHandle, const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(find.text('Show donor list'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Tapping the bubble restores the half split.
    await tester.tap(find.byTooltip('Show donor list'));
    await tester.pumpAndSettle();
    expect(find.text('Show donor list'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('inventory booked slots fit a 360 px phone', (tester) async {
    await usePhone(tester);
    final staff = repo.userById('USR-010')!;

    await tester.pumpWidget(host(InventoryManagementPage(currentUser: staff)));
    await tester.pumpAndSettle();

    final booked = find.textContaining('Booked slots');
    await tester.ensureVisible(booked);
    await tester.pumpAndSettle();
    await tester.tap(booked);
    await tester.pumpAndSettle();

    expect(find.text('Awaiting verification'), findsWidgets);
    // Status pills must show their whole word: the card row once gave the
    // pill half the remaining width, which turned this label into
    // "Awaiting verifica…" on a phone.
    final awaitingPill = find
        .widgetWithText(StatusPill, 'Awaiting verification')
        .first;
    final awaitingText = find.descendant(
      of: awaitingPill,
      matching: find.byType(RichText),
    );
    expect(
      tester
          .renderObject<RenderParagraph>(awaitingText.first)
          .didExceedMaxLines,
      isFalse,
    );
    // Every request now carries documents and a booked slot, so the queue is
    // longer and the first pending row can sit below the fold. Scroll the row
    // itself into view and tap the card (its InkWell), not the label.
    final pendingRow = find
        .ancestor(
          of: find.textContaining('Awaiting verification').first,
          matching: find.byType(InkWell),
        )
        .first;
    await tester.ensureVisible(pendingRow);
    await tester.pumpAndSettle();
    await tester.tap(pendingRow);
    await tester.pumpAndSettle();
    // Verification lives only in the row's details now, so the opened slot must
    // offer the verify action.
    expect(find.text('Verify and open'), findsWidgets);
    expect(tester.takeException(), isNull);

    // Close the details before exercising the other tabs: the dialog is modal,
    // so leaving it open would make the next tab taps land on its barrier.
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    // The restyled request queue and the removed-units ledger fit too. The
    // tab row sits above the queue, so scroll it back into view first.
    final requestsTab = find.text('Requests');
    await tester.ensureVisible(requestsTab);
    await tester.pumpAndSettle();
    await tester.tap(requestsTab);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final removedTab = find.textContaining('Removed units');
    await tester.ensureVisible(removedTab);
    await tester.pumpAndSettle();
    await tester.tap(removedTab);
    await tester.pumpAndSettle();
    expect(
      find.text('No removed units'),
      findsOneWidget,
      reason: 'a fresh session has no ledger removals',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('statistics hierarchy fits a 360 px phone', (tester) async {
    await usePhone(tester);

    await tester.pumpWidget(host(const AdminOverviewPage()));
    await tester.pumpAndSettle();

    expect(find.text('Statistics'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('collapsed sidebar keeps its icons centred in the rail', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: DonorShell(
          user: repo.userById('USR-001')!,
          themeMode: ThemeMode.light,
          onThemeModeChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await dismissTours(tester);

    // Pinned by default at desktop width; unpin to reach the icon-only rail.
    await tester.tap(find.byTooltip('Unpin sidebar'));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));

    // The rail item and its icon must share a centre. The old build kept the
    // selection accent bar in the collapsed layout, which pushed the icon (and
    // the pill) off-centre. Blood Bank is used because the selected
    // destination renders its filled icon variant.
    final itemRect = tester.getRect(find.byTooltip('Blood Bank'));
    final iconRect = tester.getRect(find.byIcon(Icons.inventory_2_outlined));
    expect((iconRect.center.dx - itemRect.center.dx).abs(), lessThan(1.5));
    expect((iconRect.center.dy - itemRect.center.dy).abs(), lessThan(1.5));
    expect(itemRect.width, lessThan(80));
    expect(tester.takeException(), isNull);

    // The pin is part of the open rail only: the slim rail reserves no pin
    // row, so opening never pushes the destinations down or draws an icon in
    // a second size. Hovering opens the rail again, pin included.
    expect(find.byTooltip('Pin sidebar'), findsNothing);
    expect(find.text('Digos City'), findsNothing);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: itemRect.center);
    addTearDown(mouse.removePointer);
    await tester.pumpAndSettle(const Duration(milliseconds: 400));

    expect(find.byTooltip('Pin sidebar'), findsOneWidget);
    expect(find.text('Digos City'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('admin rail can be pinned open again from the collapsed state', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: AdminShell(
          user: repo.userById('USR-011')!,
          themeMode: ThemeMode.light,
          onThemeModeChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await dismissTours(tester);

    await tester.tap(find.byTooltip('Unpin sidebar'));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    // Slim rail: no pin row and no brand line, so nothing shifts when the
    // rail opens again.
    expect(find.byTooltip('Pin sidebar'), findsNothing);
    expect(find.text('Chapter console'), findsNothing);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(30, 300));
    addTearDown(mouse.removePointer);
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(find.byTooltip('Pin sidebar'), findsOneWidget);
    expect(find.text('Chapter console'), findsOneWidget);
    await tester.tap(find.byTooltip('Pin sidebar'));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(find.byTooltip('Unpin sidebar'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('staff phone bar fits now that Moderation moved into Users', (
    tester,
  ) async {
    await usePhone(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: AdminShell(
          user: repo.userById('USR-011')!,
          themeMode: ThemeMode.light,
          onThemeModeChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await dismissTours(tester);

    // Four destinations fit a phone, so the bar needs no scroll indicator; the
    // moderation queue is reached from inside Users instead.
    expect(find.byKey(const ValueKey('adminPhoneNavScrollbar')), findsNothing);
    expect(find.text('Users'), findsWidgets);
    expect(find.text('Moderation'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'moderation panel groups its filter and account tools on a phone',
    (tester) async {
      await usePhone(tester);
      final staff = repo.userById('USR-010')!;
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: ChatModerationPage(currentUser: staff)),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Title and the list filter come first; the account tools sit together in
      // their own labelled panel instead of being mixed in with the switch.
      expect(find.text('Moderation'), findsOneWidget);
      expect(find.text('Accounts & reports'), findsOneWidget);
      final chipFinder = find.byKey(const ValueKey('moderationFlaggedOnly'));
      expect(tester.widget<FilterChip>(chipFinder).selected, isTrue);
      await tester.tap(chipFinder);
      await tester.pumpAndSettle();
      expect(tester.widget<FilterChip>(chipFinder).selected, isFalse);
      await tester.tap(chipFinder);
      await tester.pumpAndSettle();

      final reports = find.byKey(const ValueKey('moderationReports'));
      final keywords = find.byKey(const ValueKey('moderationKeywords'));
      expect(reports, findsOneWidget);
      expect(keywords, findsOneWidget);
      for (final finder in [reports, keywords]) {
        final rect = tester.getRect(finder);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(360));
      }

      await tester.tap(keywords);
      await tester.pumpAndSettle();
      expect(find.text('Flag keywords'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      await tester.tap(reports);
      await tester.pumpAndSettle();
      expect(find.text('User reports'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('slim rails setting hides the bottom-bar labels', (tester) async {
    await usePhone(tester);
    await tester.pumpWidget(
      host(
        DonorShell(
          user: repo.userById('USR-001')!,
          themeMode: ThemeMode.light,
          onThemeModeChanged: (_) {},
          compactNav: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await dismissTours(tester);

    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(bar.labelBehavior, NavigationDestinationLabelBehavior.alwaysHide);
    // Icons stay; the names under them disappear.
    expect(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.byIcon(Icons.home),
      ),
      findsOneWidget,
    );
    // The label widget stays in the tree (Material keeps it for semantics)
    // but is faded to zero, so the name is not visible under the icon.
    final labelFade = tester.widget<FadeTransition>(
      find
          .ancestor(
            of: find.descendant(
              of: find.byType(NavigationBar),
              matching: find.text('Home'),
            ),
            matching: find.byType(FadeTransition),
          )
          .first,
    );
    expect(labelFade.opacity.value, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('message badge clears when the conversation is read', (
    tester,
  ) async {
    await usePhone(tester);
    await tester.pumpWidget(
      host(
        DonorShell(
          user: repo.userById('USR-001')!,
          themeMode: ThemeMode.light,
          onThemeModeChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await dismissTours(tester);

    // Other destinations now carry unlabeled "new activity" dots, so pick the
    // navigation badge that actually carries the message count label.
    Badge messageBadge() => tester
        .widgetList<Badge>(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.byType(Badge),
          ),
        )
        .firstWhere((badge) => badge.label != null);

    expect(repo.unreadMessageCountFor('USR-001'), 2);
    expect(messageBadge().isLabelVisible, isTrue);

    // Reading a conversation notifies the repository; the shell listens so the
    // rail and bottom-bar badge clear without a tab switch.
    repo.markThreadRead('ROOM-101', 'USR-001');
    await tester.pumpAndSettle();

    expect(messageBadge().isLabelVisible, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'phone bottom bar hides while scrolling and returns on scroll up',
    (tester) async {
      await usePhone(tester);
      await tester.pumpWidget(
        host(
          DonorShell(
            user: repo.userById('USR-001')!,
            themeMode: ThemeMode.light,
            onThemeModeChanged: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await dismissTours(tester);

      // The six destinations need more than 360 px, so the bar scrolls and
      // carries a scrollbar at its top edge.
      expect(
        find.byKey(const ValueKey('donorPhoneNavScrollbar')),
        findsOneWidget,
      );

      double barHeight() => tester
          .getSize(find.byKey(const ValueKey('phoneNavigationBar')))
          .height;
      expect(barHeight(), 80);

      final feed = find
          .descendant(
            of: find.byType(DiscoverPage),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            ),
          )
          .first;

      await tester.drag(feed, const Offset(0, -420));
      await tester.pumpAndSettle();
      expect(barHeight(), 0, reason: 'scrolling toward the end hides the bar');

      await tester.drag(feed, const Offset(0, 140));
      await tester.pumpAndSettle();
      expect(barHeight(), 80, reason: 'scrolling back up restores the bar');

      // Fling to the very end. Once the page cannot scroll further down the
      // bar must pin itself instead of leaving the user without navigation.
      await tester.fling(feed, const Offset(0, -6000), 6000);
      await tester.pumpAndSettle();
      expect(
        barHeight(),
        80,
        reason: 'the bar returns at the bottom of the list',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'slow phone scrolling with small backtracks hides the bar once, no flicker',
    (tester) async {
      await usePhone(tester);
      await tester.pumpWidget(
        host(
          DonorShell(
            user: repo.userById('USR-001')!,
            themeMode: ThemeMode.light,
            onThemeModeChanged: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await dismissTours(tester);

      // Settled height of the bar container (80 = shown, 0 = hidden). Each
      // probe lets the 220 ms slide finish so an in-between frame is never
      // mistaken for a state change.
      Future<double> barHeight() async {
        await tester.pump(const Duration(milliseconds: 260));
        return tester
            .getSize(find.byKey(const ValueKey('phoneNavigationBar')))
            .height;
      }

      final feed = find
          .descendant(
            of: find.byType(DiscoverPage),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            ),
          )
          .first;
      expect(await barHeight(), 80);

      // A slow, careful drag toward the end: five small steps forward and
      // then a short 6 px drift back, over and over. The net movement is
      // steadily downward (toward the end), so the bar should hide once and
      // stay hidden for the rest of the downward scroll.
      final gesture = await tester.startGesture(tester.getCenter(feed));
      var hides = 0;
      var reappearedWhileScrollingDown = 0;
      var hidden = false;
      for (var i = 0; i < 90; i++) {
        final dy = i % 6 == 5 ? 6.0 : -5.0;
        await gesture.moveBy(Offset(0, dy));
        await tester.pump(const Duration(milliseconds: 32));
        final height = await barHeight();
        if (height == 0 && !hidden) {
          hidden = true;
          hides++;
        } else if (height == 80 && hidden) {
          reappearedWhileScrollingDown++;
        }
      }
      expect(hidden, isTrue, reason: 'a sustained downward drag hides the bar');
      expect(hides, 1, reason: 'the bar hides once, not repeatedly');
      expect(
        reappearedWhileScrollingDown,
        0,
        reason: 'small backtracks must not pop the bar back up mid-scroll',
      );

      // A deliberate upward scroll brings it back.
      for (var i = 0; i < 6; i++) {
        await gesture.moveBy(const Offset(0, 24));
        await tester.pump(const Duration(milliseconds: 32));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        await barHeight(),
        80,
        reason: 'scrolling back up restores the bar',
      );

      // A fresh downward drag must hide the bar again. The upward run above
      // gained no "debt" that the next downward scroll would have to pay off
      // first (a clamp bug once left the bar stuck visible after any upward
      // scroll).
      final again = await tester.startGesture(tester.getCenter(feed));
      for (var i = 0; i < 6; i++) {
        await again.moveBy(const Offset(0, -20));
        await tester.pump(const Duration(milliseconds: 32));
      }
      // Pause before lifting so the drag does not turn into a fling.
      await tester.pump(const Duration(milliseconds: 200));
      await again.up();
      await tester.pumpAndSettle();
      expect(
        await barHeight(),
        0,
        reason: 'scrolling down again hides the bar right away',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('mouse-wheel ticks add up like a drag for the phone bottom bar', (
    tester,
  ) async {
    await usePhone(tester);
    await tester.pumpWidget(
      host(
        DonorShell(
          user: repo.userById('USR-001')!,
          themeMode: ThemeMode.light,
          onThemeModeChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await dismissTours(tester);

    Future<double> barHeight() async {
      await tester.pump(const Duration(milliseconds: 260));
      return tester
          .getSize(find.byKey(const ValueKey('phoneNavigationBar')))
          .height;
    }

    final feed = find
        .descendant(
          of: find.byType(DiscoverPage),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        )
        .first;
    expect(await barHeight(), 80);

    // Every wheel tick arrives as its own start/update/end cycle, so the
    // run has to survive between ticks: a dozen small 5 px notches toward
    // the end (60 px, with a 6 px drift back every sixth tick) hide the bar
    // once and keep it hidden while the wheel keeps turning down.
    final wheel = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(wheel.hover(tester.getCenter(feed)));
    var hides = 0;
    var reappearedWhileScrollingDown = 0;
    var hidden = false;
    for (var i = 0; i < 30; i++) {
      final dy = i % 6 == 5 ? -6.0 : 5.0;
      await tester.sendEventToBinding(wheel.scroll(Offset(0, dy)));
      await tester.pump(const Duration(milliseconds: 40));
      final height = await barHeight();
      if (height == 0 && !hidden) {
        hidden = true;
        hides++;
      } else if (height == 80 && hidden) {
        reappearedWhileScrollingDown++;
      }
    }
    expect(hidden, isTrue, reason: 'small wheel ticks accumulate to hide');
    expect(hides, 1, reason: 'the bar hides once, not on every tick');
    expect(reappearedWhileScrollingDown, 0);

    // A few upward notches bring the bar back, and turning the wheel down
    // again hides it once more.
    for (var i = 0; i < 8; i++) {
      await tester.sendEventToBinding(wheel.scroll(const Offset(0, -5)));
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(await barHeight(), 80, reason: 'upward notches reveal the bar');
    for (var i = 0; i < 22; i++) {
      await tester.sendEventToBinding(wheel.scroll(const Offset(0, 5)));
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(await barHeight(), 0, reason: 'downward notches hide it again');
    expect(tester.takeException(), isNull);
  });

  Future<void> openOperations(WidgetTester tester, String section) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: AdminShell(
          user: repo.userById('USR-011')!,
          themeMode: ThemeMode.light,
          onThemeModeChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await dismissTours(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Operations'),
      ),
    );
    await tester.pumpAndSettle();
    await dismissTours(tester);
    expect(find.text('City map'), findsOneWidget);
    expect(find.text('Blood drives'), findsOneWidget);
    expect(find.text('Facilities'), findsOneWidget);
    await tester.tap(find.text(section));
    await tester.pumpAndSettle();
    await dismissTours(tester);
  }

  testWidgets(
    'Inventory requests keep the bar hidden between spaced mouse-wheel notches',
    (tester) async {
      await usePhone(tester);
      tester.view.physicalSize = const Size(412, 626);
      await openOperations(tester, 'Inventory');
      await tester.tap(find.byKey(const ValueKey('inventoryTab-1')));
      await tester.pumpAndSettle();

      final feed = find
          .descendant(
            of: find.byType(InventoryManagementPage),
            matching: find.byType(Scrollable),
          )
          .first;
      final position = tester.state<ScrollableState>(feed).position;
      final bar = find.byKey(const ValueKey('phoneNavigationBar'));
      double height() => tester.getSize(bar).height;
      final wheel = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(
        wheel.hover(tester.getRect(feed).bottomCenter - const Offset(0, 55)),
      );
      expect(height(), 80);

      // Windows sends a complete scroll sequence for each wheel notch. Sample
      // through the animation and idle gap: even a temporary bounce is a bug.
      Future<void> notch(double dy) async {
        final before = position.pixels;
        var previous = height();
        await tester.sendEventToBinding(wheel.scroll(Offset(0, dy)));
        await tester.pump();
        for (var i = 0; i < 14; i++) {
          await tester.pump(const Duration(milliseconds: 40));
          final current = height();
          expect(
            current,
            dy > 0
                ? lessThanOrEqualTo(previous)
                : greaterThanOrEqualTo(previous),
          );
          previous = current;
        }
        expect(position.pixels, closeTo(before + dy, 1));
        expect(position.extentAfter, greaterThan(140));
        expect(height(), dy > 0 ? 0 : 80);
      }

      for (var i = 0; i < 6; i++) {
        await notch(120);
      }
      await tester.pump(const Duration(seconds: 2));
      expect(height(), 0);
      await notch(-120);
      await notch(120);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'hiding the staff bar on Register does not bounce it back from cached sections',
    (tester) async {
      await usePhone(tester);
      await openOperations(tester, 'Donor register');
      expect(find.byType(DonorRegisterPage), findsOneWidget);

      // Map, Inventory and Drives stay mounted in the workspace's IndexedStack
      // with their lists at the top. Sliding the bar away grows the page by
      // 80 px; those hidden lists then report fresh metrics from offset 0,
      // which must not be mistaken for the visible page reaching its edge.
      final feed = find
          .descendant(
            of: find.byType(DonorRegisterPage),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            ),
          )
          .first;
      double barHeight() => tester
          .getSize(find.byKey(const ValueKey('phoneNavigationBar')))
          .height;

      await tester.drag(feed, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(barHeight(), 0, reason: 'the bar stays hidden on Register');
      await tester.pump(const Duration(milliseconds: 260));
      await tester.pump(const Duration(milliseconds: 260));
      expect(
        barHeight(),
        0,
        reason: 'cached sections must not pop the bar back up',
      );

      // Upward drag restores it, and a fresh downward drag hides it again.
      await tester.drag(feed, const Offset(0, 120));
      await tester.pumpAndSettle();
      expect(barHeight(), 80, reason: 'scrolling back up restores the bar');
      await tester.drag(feed, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(barHeight(), 0, reason: 'scrolling down again hides the bar');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('pinning the phone bar keeps it visible on long swipes', (
    tester,
  ) async {
    await usePhone(tester);
    await tester.pumpWidget(
      host(
        DonorShell(
          user: repo.userById('USR-001')!,
          themeMode: ThemeMode.light,
          onThemeModeChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await dismissTours(tester);

    double barHeight() =>
        tester.getSize(find.byKey(const ValueKey('phoneNavigationBar'))).height;

    final feed = find
        .descendant(
          of: find.byType(DiscoverPage),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        )
        .first;
    // The pin moved off the header and into the account menu.
    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pin bottom bar'));
    await tester.pumpAndSettle();

    await tester.drag(feed, const Offset(0, -420));
    await tester.pumpAndSettle();
    expect(
      barHeight(),
      80,
      reason: 'a pinned bar ignores the swipe-up hide gesture',
    );

    // Unpin, return to the top, and confirm the normal auto-hide is back.
    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unpin bottom bar'));
    await tester.pumpAndSettle();

    await tester.drag(feed, const Offset(0, 1200));
    await tester.pumpAndSettle();
    await tester.drag(feed, const Offset(0, -420));
    await tester.pumpAndSettle();
    expect(barHeight(), 0, reason: 'without the pin the bar hides again');
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings switches update immediately', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: _SettingsHost(user: repo.userById('USR-001')!)),
      ),
    );
    await tester.pumpAndSettle();

    Switch switchFor(String label) {
      final row = find
          .ancestor(of: find.text(label), matching: find.byType(Row))
          .first;
      return tester.widget<Switch>(
        find.descendant(of: row, matching: find.byType(Switch)),
      );
    }

    // The rail pin lives in the sidebar; Settings only carries the slim
    // switch, so there is no disabled control to click on.
    expect(find.text('Pin bottom bar'), findsNothing);
    expect(switchFor('Slim navigation rails').value, isFalse);
    expect(find.text('Keep the sidebar pinned open'), findsNothing);
    expect(find.text('slim=off pin=on'), findsOneWidget);

    await tester.tap(find.text('Slim navigation rails'));
    await tester.pumpAndSettle();
    expect(switchFor('Slim navigation rails').value, isTrue);
    // Enabling slim rails unpins the sidebar so the two controls agree.
    expect(find.text('slim=on pin=off'), findsOneWidget);

    await tester.tap(find.text('Slim navigation rails'));
    await tester.pumpAndSettle();
    expect(switchFor('Slim navigation rails').value, isFalse);
    // The rail stays unpinned until the sidebar pin is used.
    expect(find.text('slim=off pin=off'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sidebar pin lives in the open rail, not the slim one', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: _ShellHost(user: repo.userById('USR-001')!),
      ),
    );
    await tester.pumpAndSettle();
    await dismissTours(tester);

    // Slim rails on, sidebar unpinned: icon-only rail. The pin and wordmark
    // belong to the open rail, so neither is drawn here.
    expect(find.byTooltip('Pin sidebar'), findsNothing);
    expect(find.text('Digos City'), findsNothing);

    // Turning slim rails off (Settings owns that switch) lets the rail open on
    // hover, where the pin lives. Pinning keeps it open without the pointer.
    final host = tester.state<_ShellHostState>(find.byType(_ShellHost));
    host.setSlimRail(false);
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(30, 300));
    addTearDown(mouse.removePointer);
    await tester.pumpAndSettle(const Duration(milliseconds: 400));

    expect(find.text('Digos City'), findsOneWidget);
    expect(find.byTooltip('Pin sidebar'), findsOneWidget);
    await tester.tap(find.byTooltip('Pin sidebar'));
    await mouse.moveTo(const Offset(500, 300));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(find.byTooltip('Unpin sidebar'), findsOneWidget);
    expect(find.text('Digos City'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

/// Minimal owner for the settings preference props, mirroring how the root
/// app and the shells share them.
class _SettingsHost extends StatefulWidget {
  const _SettingsHost({required this.user});

  final AppUser user;

  @override
  State<_SettingsHost> createState() => _SettingsHostState();
}

class _SettingsHostState extends State<_SettingsHost> {
  ThemeMode theme = ThemeMode.light;
  bool compactNav = false;
  bool railPinned = true;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          'slim=${compactNav ? 'on' : 'off'} pin=${railPinned ? 'on' : 'off'}',
        ),
        Expanded(
          child: SettingsPage(
            user: widget.user,
            themeMode: theme,
            onThemeModeChanged: (value) => setState(() => theme = value),
            compactNav: compactNav,
            onCompactNavChanged: (value) => setState(() => compactNav = value),
            railPinned: railPinned,
            onRailPinnedChanged: (value) => setState(() => railPinned = value),
          ),
        ),
      ],
    );
  }
}

/// Root-like owner for a real shell, so the sidebar pin can be exercised the
/// way the app wires it: compactNav and railPinned shared with one owner.
class _ShellHost extends StatefulWidget {
  const _ShellHost({required this.user});

  final AppUser user;

  @override
  State<_ShellHost> createState() => _ShellHostState();
}

class _ShellHostState extends State<_ShellHost> {
  ThemeMode theme = ThemeMode.light;
  bool compactNav = true;
  bool railPinned = false;

  /// Mirrors the Settings switch, which the root app shares with the shell.
  void setSlimRail(bool value) => setState(() => compactNav = value);

  @override
  Widget build(BuildContext context) {
    return DonorShell(
      user: widget.user,
      themeMode: theme,
      onThemeModeChanged: (value) => setState(() => theme = value),
      compactNav: compactNav,
      onCompactNavChanged: (value) => setState(() => compactNav = value),
      railPinned: railPinned,
      onRailPinnedChanged: (value) => setState(() => railPinned = value),
    );
  }
}
