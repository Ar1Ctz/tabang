import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabang/core/repository.dart';
import 'package:tabang/screens/admin/admin_overview.dart';
import 'package:tabang/screens/admin/user_management_page.dart';
import 'package:tabang/theme.dart';
import 'package:tabang/widgets/common.dart';

void main() {
  final repo = TabangRepository.instance;
  setUp(repo.resetForTesting);

  Future<void> render(WidgetTester tester, Widget screen, double width) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 1000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: screen),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Phone: user filters align and donor edits stay accessible', (
    tester,
  ) async {
    await render(
      tester,
      UserManagementPage(currentUser: repo.userById('USR-010')!),
      493,
    );
    final search = tester.getRect(find.byType(TextField).first);
    final help = tester.getRect(find.byType(HelpTip).first);
    final create = tester.getRect(
      find.widgetWithText(FilledButton, 'Create user'),
    );
    expect(help.bottom, lessThan(search.top));
    expect(create.right, closeTo(search.right, 1));
    expect(create.bottom, lessThan(search.top));
    expect(
      tester.getTopLeft(find.text('Status').first).dy,
      closeTo(tester.getTopLeft(find.text('Role').first).dy, 1),
    );
    await tester.enterText(find.byType(TextField).first, 'Dela Cruz');
    await tester.pumpAndSettle();
    final menu = find.byTooltip('More actions for JuanDC');
    expect(
      tester.getCenter(menu).dy,
      closeTo(tester.getCenter(find.text('Record donation').first).dy, 2),
    );
    expect(find.text('Donation window'), findsNothing);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(find.text('Unverify'), findsOneWidget);
    await tester.tap(find.text('Donation window'));
    await tester.pumpAndSettle();
    expect(find.text('Donation window · JuanDC'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Small phone: the staff menu never exposes protected account edits',
    (tester) async {
      final staff = repo.userById('USR-010')!;
      await render(tester, UserManagementPage(currentUser: staff), 320);
      await tester.enterText(find.byType(TextField).first, staff.email);
      await tester.pumpAndSettle();
      expect(find.text('This is you'), findsOneWidget);
      expect(find.byTooltip('More actions for ${staff.alias}'), findsNothing);
      expect(find.text('Verify'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Statistics places print near the title and sizes inventory to the viewport',
    (tester) async {
      var opened = false;
      final screen = AdminOverviewPage(onOpenInventory: () => opened = true);
      await render(tester, screen, 390);
      final inventory = find.widgetWithText(
        ElevatedButton,
        'Inventory & requests',
      );
      final button = tester.getRect(inventory);
      expect(button.left, closeTo(16, 1));
      expect(button.right, closeTo(390 - 16, 1));
      expect(
        tester.getRect(find.byTooltip('Print report')).bottom,
        lessThan(button.top),
      );
      await tester.tap(inventory);
      expect(opened, isTrue);
      tester.view.physicalSize = const Size(1280, 1000);
      await tester.pumpAndSettle();
      expect(
        tester.getCenter(inventory).dy,
        closeTo(tester.getCenter(find.text('Statistics')).dy, 1),
      );
      expect(
        tester.getCenter(inventory).dy,
        closeTo(tester.getCenter(find.text('Print report')).dy, 1),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
