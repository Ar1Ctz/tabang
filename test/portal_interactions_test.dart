import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabang/core/models.dart';
import 'package:tabang/core/notifications.dart';
import 'package:tabang/core/numeric_input.dart';
import 'package:tabang/core/repository.dart';
import 'package:tabang/screens/admin/admin_overview.dart';
import 'package:tabang/screens/admin/admin_shell.dart';
import 'package:tabang/screens/admin/donor_register_page.dart';
import 'package:tabang/screens/admin/inventory_management.dart';
import 'package:tabang/screens/admin/user_management_page.dart';
import 'package:tabang/screens/donor/blood_bank_page.dart';
import 'package:tabang/screens/donor/discover_page.dart';
import 'package:tabang/screens/donor/donor_shell.dart';
import 'package:tabang/screens/shared/profile_page.dart';
import 'package:tabang/theme.dart';
import 'package:tabang/widgets/blood_type_stock_strip.dart';
import 'package:tabang/widgets/layout.dart';
import 'package:tabang/widgets/common.dart';
import 'package:tabang/widgets/notification_bell.dart';
import 'package:tabang/widgets/onboarding.dart';
import 'package:tabang/widgets/user_record_dialog.dart';
import 'package:tabang/widgets/tabang_checklist.dart';

Finder _key(String value) => find.byKey(ValueKey(value));

void _viewport(WidgetTester tester, [Size size = const Size(1440, 1000)]) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
}

Future<void> _show(WidgetTester tester, Widget home) async {
  await tester.pumpWidget(MaterialApp(theme: TabangTheme.light, home: home));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, Finder field, String value) async {
  await tester.ensureVisible(field);
  await tester.enterText(field, value);
  await tester.pumpAndSettle();
}

void _expectHeaderGaps(WidgetTester tester) {
  // Measure the hit targets, not the glyphs or text inside the buttons.
  // Mark all read moved to See all notifications, so the header keeps one
  // row: Help, then Close, with nothing stacked beneath the title.
  final help = tester.getRect(_key('notificationPopoverHelp'));
  final close = tester.getRect(_key('notificationPopoverClose'));
  expect(help.center.dy, closeTo(close.center.dy, 1));
  expect(close.left - help.right, greaterThanOrEqualTo(16));
  expect(_key('popoverMarkAllRead'), findsNothing);
  final card = tester.getRect(_key('notificationPopover'));
  final toggle = tester.getRect(_key('notificationMoreToggle'));
  expect(toggle.top, greaterThan(close.bottom));
  expect(toggle.left, greaterThanOrEqualTo(card.left));
  expect(toggle.right, lessThanOrEqualTo(card.right));
}

void main() {
  final repo = TabangRepository.instance;
  AppUser staff() => repo.userById('USR-010')!;
  AppUser community() => repo.userById('USR-038')!;

  setUp(() {
    repo.resetForTesting();
    NotificationReadStore.instance.resetForTesting();
  });

  for (final isStaff in [false, true]) {
    final portal = isStaff ? 'staff' : 'community';
    testWidgets('$portal unpinned rail stays expanded until the tray closes', (
      tester,
    ) async {
      _viewport(tester);
      final user = isStaff ? staff() : community();
      repo.currentUser = user;
      repo.completeOnboarding(user.id);
      repo.markTabTourSeen(user.id, 'welcome');
      skipTabTips(user);
      await _show(
        tester,
        isStaff
            ? AdminShell(
                user: user,
                themeMode: ThemeMode.light,
                onThemeModeChanged: (_) {},
              )
            : DonorShell(
                user: user,
                themeMode: ThemeMode.light,
                onThemeModeChanged: (_) {},
              ),
      );

      final page = find.byType(isStaff ? AdminOverviewPage : DiscoverPage);
      double pageLeft() => tester.getTopLeft(page).dx;
      final pinnedLeft = pageLeft();
      final bell = _key('notificationBell');
      final label = find.descendant(
        of: bell,
        matching: find.text('Notifications'),
      );
      await _tap(tester, find.byTooltip('Unpin sidebar'));
      final unpinnedLeft = pageLeft();
      expect(unpinnedLeft, lessThan(pinnedLeft));
      expect(label, findsNothing);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(page));
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(bell));
      await tester.pumpAndSettle();
      // The unpinned rail slides open over the page: its labels appear, and
      // the page keeps its column so hovering never re-lays-out the content.
      expect(pageLeft(), closeTo(unpinnedLeft, 1));
      expect(label, findsOneWidget);
      await mouse.down(tester.getCenter(bell));
      await mouse.up();
      await tester.pumpAndSettle();

      final tray = _key('notificationPopover');
      expect(tester.getRect(tray).left, greaterThanOrEqualTo(pinnedLeft));
      final close = _key('notificationPopoverClose');
      await mouse.moveTo(tester.getCenter(close)); // Outside the rail.
      await tester.pumpAndSettle();
      expect(pageLeft(), closeTo(unpinnedLeft, 1));
      expect(label, findsOneWidget);
      _expectHeaderGaps(tester);

      await mouse.down(tester.getCenter(close));
      await mouse.up();
      await tester.pumpAndSettle();
      expect(tray, findsNothing);
      expect(label, findsNothing);
      expect(pageLeft(), closeTo(unpinnedLeft, 1));
      // The pin belongs to the open rail only. In the slim rail the pointer
      // has moved away, so no pin row is shown and the destinations stay put.
      expect(find.byTooltip('Pin sidebar'), findsNothing);
    });

    testWidgets(
      '$portal stock cards show usable counts and toggle the unit list',
      (tester) async {
        _viewport(tester);
        final user = isStaff ? staff() : community();
        await _show(
          tester,
          Scaffold(
            body: isStaff
                ? InventoryManagementPage(currentUser: user)
                : BloodBankPage(user: user),
          ),
        );
        final strip = find.byType(BloodTypeStockStrip);
        final prefix = isStaff ? 'inventoryUnitCard' : 'bloodBankUnitCard';
        Finder card(BloodType type) =>
            find.descendant(of: strip, matching: _key('$prefix-${type.label}'));
        for (final type in BloodType.values) {
          final count = repo.availableUnits
              .where((u) => u.bloodType == type)
              .length;
          final status = count == 0
              ? 'Out of stock'
              : count == 1
              ? 'Low stock'
              : 'Available';
          for (final text in [
            type.label,
            '$count unit${count == 1 ? '' : 's'}',
            status,
          ]) {
            expect(
              find.descendant(of: card(type), matching: find.text(text)),
              findsOneWidget,
              reason: '${type.label}: $text',
            );
          }
        }

        void expectUnits(BloodType? filter) {
          for (final unit in repo.units) {
            final row = isStaff
                ? find.text('ID ${unit.barcode}')
                : _key('unitCard-${unit.barcode}');
            expect(
              row,
              filter == null || unit.bloodType == filter
                  ? findsOneWidget
                  : findsNothing,
              reason: unit.barcode,
            );
          }
        }

        // Only usable bags count on the tile; even non-usable records of the
        // chosen type still belong in the filtered inventory below it.
        final type = repo.units.firstWhere((u) => !u.isUsable).bloodType;
        expectUnits(null);
        await _tap(tester, card(type));
        expectUnits(type);
        await _tap(tester, card(type));
        expectUnits(null);

        // Staff and community filter with the same checklist: tick one blood
        // type in the sheet, and a stock card tap replaces that tick with the
        // card's type (tapping the selected card again clears it).
        final field = find.byType(TabangChecklist<BloodType>);
        final other = repo.units
            .firstWhere((u) => u.bloodType != type)
            .bloodType;
        await _tap(
          tester,
          find.descendant(of: field, matching: find.text('All types')),
        );
        await _tap(
          tester,
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text(other.label),
          ),
        );
        await _tap(tester, _key('checklistDone'));
        expectUnits(other);
        await _tap(tester, card(type));
        expectUnits(type);
        expect(
          find.descendant(of: field, matching: find.text(type.label)),
          findsOneWidget,
          reason: 'The Blood type field must describe the records on screen',
        );
        expect(
          find.descendant(of: field, matching: find.text(other.label)),
          findsNothing,
          reason: 'A stock card tap replaces the earlier tick',
        );
      },
    );
  }

  testWidgets(
    'compact tray header leaves distinct targets and Close dismisses only the tray',
    (tester) async {
      _viewport(tester, const Size(360, 720));
      await _show(
        tester,
        Scaffold(
          body: Align(
            alignment: Alignment.topRight,
            child: NotificationBellButton(
              user: staff(),
              onOpen: () => fail('Close opened the inbox'),
            ),
          ),
        ),
      );
      await _tap(tester, _key('notificationBell'));
      _expectHeaderGaps(tester);
      await _tap(tester, _key('notificationPopoverClose'));
      expect(_key('notificationPopover'), findsNothing);
      expect(_key('notificationBell').hitTestable(), findsOneWidget);
    },
  );

  test('kg formatter accepts partial and decimal weights; rejects the entire invalid edit', () {
    const old = TextEditingValue(
      text: '65',
      selection: TextSelection(baseOffset: 0, extentOffset: 2),
    );
    TextEditingValue edit(String text) => TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    for (final text in ['', '6', '65', '65.', '65.5', '300.0']) {
      final next = edit(text);
      expect(
        weightKgFormatter.formatEditUpdate(old, next),
        next,
        reason: 'accept "$text"',
      );
    }
    for (final text in ['x', '65kg', '7x0.5', '-65', '1000', '65..', '65.55']) {
      expect(
        weightKgFormatter.formatEditUpdate(old, edit(text)),
        old,
        reason: 'preserve the previous value and selection for "$text"',
      );
    }
  });

  testWidgets(
    'community hold note fills the content column on desktop and phone',
    (tester) async {
      _viewport(tester);
      await _show(tester, Scaffold(body: BloodBankPage(user: community())));
      for (final width in [1440.0, 375.0]) {
        tester.view.physicalSize = Size(width, 1000);
        await tester.pumpAndSettle();
        final page = find.byType(BloodBankPage);
        final content = tester
            .element(page)
            .pagePadding
            .deflateRect(tester.getRect(page));
        final note = tester.getRect(_key('bloodBankHoldNote'));
        expect(
          note.left,
          closeTo(content.left, 1),
          reason: 'left edge at $width',
        );
        expect(
          note.right,
          closeTo(content.right, 1),
          reason: 'right edge at $width',
        );
      }
    },
  );

  Future<void> openRegister(WidgetTester tester) async {
    _viewport(tester);
    repo.currentUser = staff();
    await _show(tester, Scaffold(body: DonorRegisterPage(user: staff())));
  }

  Future<void> removeChip(WidgetTester tester, String id) async {
    final chip = _key('registerRemoveFilter-$id');
    await _tap(
      tester,
      find.descendant(of: chip, matching: find.byIcon(Icons.close_rounded)),
    );
    expect(chip, findsNothing);
  }

  void expectRows(Iterable<DonationRegisterEntry> rows) {
    final n = rows.length;
    expect(find.text('$n ${n == 1 ? 'row' : 'rows'}'), findsOneWidget);
    expect(_key('registerRow-${rows.first.id}'), findsOneWidget);
  }

  testWidgets(
    'Donation log search and choice can each be removed without clearing the other',
    (tester) async {
      await openRegister(tester);
      final all = repo.donationRegister;
      final donor = repo.donors.firstWhere((u) => u.totalDonations > 1);
      final visits = all.where((e) => e.donorId == donor.id);
      final number = visits.first.donorNumber;
      final newVisits = all.where((e) => e.donorClass == 'NEW');
      final search = _key('registerSearch');
      final classChip = _key('registerRemoveFilter-column-donorClass');
      Future<void> chooseNew() async {
        await _tap(tester, _key('registerCol-donorClass'));
        await _tap(tester, _key('registerColOption-donorClass-NEW'));
        await _tap(tester, _key('registerColumnMenuClose'));
      }

      await _enter(tester, search, number);
      await chooseNew();
      expectRows(visits.where((e) => e.donorClass == 'NEW'));
      await removeChip(tester, 'column-donorClass');
      expectRows(visits);
      expect(_key('registerRemoveFilter-search'), findsOneWidget);
      expect(tester.widget<TextField>(search).controller!.text, number);

      await chooseNew();
      await removeChip(tester, 'search');
      expectRows(newVisits);
      expect(classChip, findsOneWidget);
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);

      await _enter(tester, search, number);
      await _tap(tester, _key('registerClearFilters'));
      expectRows(all);
      expect(classChip, findsNothing);
      expect(_key('registerRemoveFilter-search'), findsNothing);
      expect(_key('registerClearFilters'), findsNothing);
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    },
  );

  testWidgets(
    'Donation log date and column-text filters have independent close marks',
    (tester) async {
      await openRegister(tester);
      final all = repo.donationRegister;
      final entry = all.first;
      final visits = all.where((e) => e.donorId == entry.donorId);
      final year = entry.donatedAt.year;
      await _tap(tester, _key('registerCol-date'));
      await _enter(tester, _key('registerDateYear'), '$year');
      await _tap(tester, _key('registerColumnMenuClose'));
      await _tap(tester, _key('registerCol-donorNumber'));
      await _enter(tester, _key('registerColumnSearch'), entry.donorNumber);
      await _tap(tester, _key('registerColumnMenuClose'));
      expectRows(visits.where((e) => e.donatedAt.year == year));

      await removeChip(tester, 'column-date');
      expectRows(visits);
      expect(_key('registerRemoveFilter-column-donorNumber'), findsOneWidget);
      await removeChip(tester, 'column-donorNumber');
      expectRows(all);
      expect(_key('registerClearFilters'), findsNothing);
    },
  );

  testWidgets(
    'unread tray puts Help and Close on top and the More dropdown below',
    (tester) async {
      _viewport(tester, const Size(360, 720));
      final user = staff();
      repo.currentUser = user;
      await _show(
        tester,
        Scaffold(
          body: NotificationBellButton(user: user, onOpen: () {}),
        ),
      );
      await _tap(tester, _key('notificationBell'));
      expect(_key('notificationPopover'), findsOneWidget);
      _expectHeaderGaps(tester);
      final help = tester.getRect(_key('notificationPopoverHelp'));
      final title = tester.getRect(
        find.descendant(
          of: _key('notificationPopover'),
          matching: find.text('Notifications'),
        ),
      );
      expect(title.right, lessThanOrEqualTo(help.left));
      expect(help.top, greaterThanOrEqualTo(title.top));
      final pill = tester.getRect(
        find.descendant(
          of: _key('notificationPopover'),
          matching: find.textContaining(' new'),
        ),
      );
      final card = tester.getRect(_key('notificationPopover'));
      expect(pill.left, greaterThanOrEqualTo(card.left + 16));
      final toggle = tester.getRect(_key('notificationMoreToggle'));
      final clear = tester.getRect(_key('notificationPopoverClearMore'));
      expect(toggle.left, greaterThanOrEqualTo(card.left));
      expect(clear.right, lessThanOrEqualTo(card.right));
      expect(toggle.top, greaterThan(help.bottom));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'User management does not flag all unverified accounts as a warning',
    (tester) async {
      _viewport(tester, const Size(800, 900));
      final user = staff();
      expect(
        repo.users.where((u) => u.status == AccountStatus.unverified),
        isNotEmpty,
      );
      await _show(
        tester,
        Scaffold(body: UserManagementPage(currentUser: user)),
      );
      expect(find.text('User management'), findsOneWidget);
      expect(find.textContaining('awaiting verification'), findsNothing);
      expect(find.text('Create user'), findsOneWidget);
      await _tap(
        tester,
        find.byWidgetPredicate(
          (w) => w is HelpTip && w.title == 'User filters',
        ),
      );
      expect(find.text('Unverified'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'the ledger, staff account card and both staff record dialogs agree on Donor No.',
    (tester) async {
      await openRegister(tester);
      final entry = repo.donationRegister.first;
      final donor = repo.userById(entry.donorId)!;
      final number = find.text(entry.donorNumber);
      expect(
        find.descendant(of: _key('registerRow-${entry.id}'), matching: number),
        findsOneWidget,
      );

      await _show(
        tester,
        Scaffold(body: UserManagementPage(currentUser: staff())),
      );
      final cardNumber = _key('userDonorNumber-${donor.id}');
      expect(
        tester.widget<Text>(cardNumber).data,
        'Donor No. ${entry.donorNumber}',
      );
      await _tap(tester, cardNumber);
      final dialog = find.byType(AlertDialog);
      expect(find.descendant(of: dialog, matching: number), findsOneWidget);
      await _tap(
        tester,
        find.descendant(of: dialog, matching: find.text('Close')),
      );

      // The read-only record used by staff queues is a different dialog.
      await _show(tester, Scaffold(body: UserMention(userId: donor.id)));
      await _tap(tester, find.byTooltip('Show details for ${donor.alias}'));
      expect(find.descendant(of: dialog, matching: number), findsOneWidget);
    },
  );

  testWidgets(
    'a donor sees their register number on their own profile without access to the ledger',
    (tester) async {
      _viewport(tester);
      final entry = repo.donationRegister.firstWhere(
        (e) => e.donorId != repo.users.first.id,
      );
      final donor = repo.userById(entry.donorId)!;
      repo.loadState(repo.viewFor(donor), userId: donor.id);
      expect(repo.donationRegister, isEmpty);
      await _show(tester, Scaffold(body: ProfilePage(user: repo.currentUser!)));
      expect(find.text('Donor No.'), findsOneWidget);
      expect(find.text(entry.donorNumber), findsOneWidget);
    },
  );
}
