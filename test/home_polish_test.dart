import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabang/core/repository.dart';
import 'package:tabang/screens/donor/blood_bank_page.dart';
import 'package:tabang/screens/donor/discover_page.dart';
import 'package:tabang/theme.dart';

void main() {
  final repo = TabangRepository.instance;
  setUp(repo.resetForTesting);

  Rect buttonRect(WidgetTester tester, String label) => tester.getRect(
    find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
    ),
  );

  for (final width in [360.0, 412.0, 500.0, 768.0, 1280.0]) {
    testWidgets('Home and Blood Bank headers and actions align at $width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 980);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final user = repo.userById('USR-038')!;
      final theme = width == 500 ? TabangTheme.dark : TabangTheme.light;
      Widget page(Widget child) => MaterialApp(
        theme: theme,
        home: Scaffold(body: child),
      );
      await tester.pumpWidget(
        page(DiscoverPage(user: user, onNavigate: (_) {}, onOpenHelp: () {})),
      );
      await tester.pumpAndSettle();
      final home = tester.getRect(find.text('Home'));
      final search = tester.getRect(find.byType(TextField).first);
      expect(search.center.dy, closeTo(home.center.dy, 1));
      expect(search.left, greaterThan(home.right));
      expect(search.right, closeTo(width - (width < 600 ? 16 : 24), 1));
      if (width < 800) {
        final request = buttonRect(tester, 'Request blood');
        final donor = buttonRect(tester, 'Find a donor');
        final drive = buttonRect(tester, 'Find a drive');
        final help = buttonRect(tester, 'Need a guide? About & Help');
        expect(donor.size, request.size);
        expect(donor.top, request.top);
        expect(help.size, drive.size);
        expect(help.top, drive.top);
        expect(help.left, donor.left);
        expect(drive.left, request.left);
        expect(drive.top, greaterThan(request.bottom));
      }
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        page(BloodBankPage(user: user, onOpenMap: () {})),
      );
      await tester.pumpAndSettle();
      final bank = tester.getRect(find.text('Blood Bank'));
      final action = buttonRect(tester, 'Request blood');
      expect(action.center.dy, closeTo(bank.center.dy, 1));
      expect(action.left, greaterThan(bank.right));
      expect(action.right, closeTo(width - (width < 600 ? 16 : 24), 1));
      final weekday = tester.getRect(find.textContaining('Weekdays'));
      final weekend = tester.getRect(find.textContaining('Weekends'));
      expect(weekday.overlaps(weekend), isFalse);
      if (width < 600) {
        final chart = buttonRect(tester, 'Compatibility chart');
        expect(chart.width, closeTo(width - 64, 3));
      }
      expect(tester.takeException(), isNull);
    });
  }
}
