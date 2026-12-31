import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabang/core/notifications.dart';
import 'package:tabang/core/repository.dart';
import 'package:tabang/screens/admin/user_management_page.dart';
import 'package:tabang/screens/shared/profile_page.dart';
import 'package:tabang/theme.dart';
import 'package:tabang/widgets/notification_bell.dart';
import 'package:tabang/widgets/user_record_dialog.dart';

/// Record details are shown so staff (and donors, on their own profile) can
/// copy an email, phone, donor number or reference out of the app. These
/// checks pin the SelectionArea wrappers so a refactor does not quietly make
/// the text unselectable again.
void main() {
  final repo = TabangRepository.instance;
  setUp(repo.resetForTesting);

  void viewport(WidgetTester tester, Size size) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
  }

  Future<void> show(WidgetTester tester, Widget home) async {
    await tester.pumpWidget(MaterialApp(theme: TabangTheme.light, home: home));
    await tester.pumpAndSettle();
  }

  testWidgets('profile identity and account details are selectable', (
    tester,
  ) async {
    viewport(tester, const Size(1280, 1800));
    final donor = repo.userById('USR-001')!;
    repo.currentUser = donor;
    await show(tester, Scaffold(body: ProfilePage(user: donor)));

    for (final text in [donor.fullName, donor.email, donor.phone]) {
      final finder = find.text(text);
      expect(finder, findsOneWidget, reason: text);
      expect(
        find.ancestor(of: finder, matching: find.byType(SelectionArea)),
        findsOneWidget,
        reason: '$text selects as text',
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('the staff user record dialog selects the identity header and '
      'the detail rows', (tester) async {
    viewport(tester, const Size(1280, 1000));
    final donor = repo.userById('USR-001')!;
    await show(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => showUserRecordDialog(context, donor),
              child: const Text('Open record'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open record'));
    await tester.pumpAndSettle();

    expect(
      find.ancestor(
        of: find.text(donor.fullName),
        matching: find.byType(SelectionArea),
      ),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.text(donor.phone),
        matching: find.byType(SelectionArea),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the notifications popover keeps its rows selectable without '
      'losing the scrollable list', (tester) async {
    viewport(tester, const Size(412, 880));
    final store = NotificationReadStore.instance;
    store.resetForTesting();
    addTearDown(store.resetForTesting);
    final user = repo.users.firstWhere(
      (candidate) => buildNotifications(
        candidate,
        repo,
      ).any((n) => store.isUnread(candidate.id, n)),
    );
    await show(
      tester,
      Scaffold(
        body: SafeArea(
          child: Align(
            alignment: Alignment.topRight,
            child: NotificationBellButton(user: user, onOpen: () {}),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('notificationBell')));
    await tester.pumpAndSettle();
    // The reader may land on the Important/Pinned scroll or, when only
    // general updates are unread, on the open More notifications list. Both
    // scroll views sit inside a SelectionArea.
    final listKey =
        find
            .byKey(const ValueKey('notificationPopoverList'))
            .evaluate()
            .isNotEmpty
        ? const ValueKey('notificationPopoverList')
        : const ValueKey('notificationPopoverMoreList');
    expect(find.byKey(listKey), findsOneWidget);
    expect(
      find.ancestor(
        of: find.byKey(listKey),
        matching: find.byType(SelectionArea),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the user management detail dialog selects its record and keeps '
      'the actions in the dialog footer', (tester) async {
    viewport(tester, const Size(1280, 1000));
    final staff = repo.userById('USR-010')!;
    await show(tester, Scaffold(body: UserManagementPage(currentUser: staff)));

    await tester.enterText(find.byType(TextField).first, 'Dela');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Juan Dela Cruz'));
    await tester.pumpAndSettle();

    final dialog = find.byType(AlertDialog);
    for (final value in ['juan.delacruz@tabang.app', 'Juan Dela Cruz']) {
      expect(
        find.ancestor(
          of: find.descendant(of: dialog, matching: find.text(value)),
          matching: find.byType(SelectionArea),
        ),
        findsOneWidget,
        reason: value,
      );
    }
    for (final action in ['Close', 'Donation window', 'Message']) {
      expect(
        find.descendant(of: dialog, matching: find.text(action)),
        findsOneWidget,
        reason: action,
      );
    }
    expect(tester.takeException(), isNull);
  });
}
