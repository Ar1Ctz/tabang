import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabang/core/notifications.dart';
import 'package:tabang/core/repository.dart';
import 'package:tabang/screens/admin/admin_overview.dart';
import 'package:tabang/screens/admin/admin_shell.dart';
import 'package:tabang/screens/donor/discover_page.dart';
import 'package:tabang/screens/donor/donor_shell.dart';
import 'package:tabang/theme.dart';
import 'package:tabang/widgets/onboarding.dart';

void main() {
  final repo = TabangRepository.instance;

  setUp(() {
    repo.resetForTesting();
    NotificationReadStore.instance.resetForTesting();
  });

  for (final staff in [false, true]) {
    final portal = staff ? 'staff' : 'community';
    testWidgets('$portal slim rail waits for room through rapid reversals', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);
      addTearDown(tester.view.reset);
      final user = repo.userById(staff ? 'USR-010' : 'USR-038')!;
      repo.currentUser = user;
      repo.completeOnboarding(user.id);
      repo.markTabTourSeen(user.id, 'welcome');
      skipTabTips(user);

      var slim = true;
      var pinned = false;
      late StateSetter update;
      void setSlim(bool value) => update(() => slim = value);
      void setPinned(bool value) => update(() => pinned = value);
      await tester.pumpWidget(
        MaterialApp(
          theme: staff ? TabangTheme.dark : TabangTheme.light,
          home: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return staff
                  ? AdminShell(
                      user: user,
                      themeMode: ThemeMode.dark,
                      onThemeModeChanged: (_) {},
                      compactNav: slim,
                      railPinned: pinned,
                      onCompactNavChanged: setSlim,
                      onRailPinnedChanged: setPinned,
                    )
                  : DonorShell(
                      user: user,
                      themeMode: ThemeMode.light,
                      onThemeModeChanged: (_) {},
                      compactNav: slim,
                      railPinned: pinned,
                      onCompactNavChanged: setSlim,
                      onRailPinnedChanged: setPinned,
                    );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final page = find.byType(staff ? AdminOverviewPage : DiscoverPage);
      final bell = find.byKey(const ValueKey('notificationBell'));
      final rail = find.byKey(const ValueKey('desktopNavigationRail'));
      final brand = find.text(staff ? 'Chapter console' : 'Digos City');
      final label = find.descendant(
        of: bell,
        matching: find.text('Notifications'),
      );
      final narrow = staff ? 68.0 : 74.0;
      final wide = staff ? 232.0 : 236.0;
      double width() => tester.getSize(rail).width;
      BoxShadow edgeShadow() {
        final decoration = tester.widget<AnimatedContainer>(rail).decoration;
        final edge = decoration as BoxDecoration;
        expect(
          edge.border,
          isNull,
          reason: 'Only the shadow separates the rail',
        );
        return edge.boxShadow!.first;
      }

      Future<void> frame([int ms = 0]) async {
        await tester.pump(Duration(milliseconds: ms));
        expect(tester.takeException(), isNull);
        expect(tester.getTopLeft(page).dx, pinned ? wide : narrow);
        // Labels and the brand line are revealed in proportion to the open
        // width, so they are only absent while the rail is still fully slim.
        if (width() <= narrow + 0.5) {
          expect(brand, findsNothing);
          expect(label, findsNothing);
        }
        if (width() >= wide - 0.5) {
          expect(brand, findsOneWidget);
          expect(label, findsOneWidget);
        }
      }

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      final outside = tester.getCenter(page);
      const inside = Offset(30, 300);
      await mouse.addPointer(location: outside);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(inside);
      await tester.pumpAndSettle();
      expect(width(), narrow); // Slim ignores hover.
      final restingShadow = edgeShadow();
      expect(restingShadow.offset.dx, greaterThan(0));
      expect(restingShadow.blurRadius, greaterThan(0));
      await mouse.moveTo(outside);

      // Leaving slim mode in Settings doesn't pin or change the width. There
      // was no slide-end callback before this first hover to reset the labels.
      setSlim(false);
      await tester.pumpAndSettle();
      await mouse.moveTo(inside);
      await frame();
      await frame(16);
      final opening = width();
      expect(opening, inExclusiveRange(narrow, wide));
      await mouse.moveTo(outside);
      await frame();
      await frame(16);
      expect(width(), inExclusiveRange(narrow, opening));
      await mouse.moveTo(inside);
      await frame();
      for (var i = 0; i < 13; i++) {
        await frame(16);
      }
      expect(width(), wide);
      expect(brand, findsOneWidget);
      expect(label, findsOneWidget);
      expect(edgeShadow().blurRadius, greaterThan(restingShadow.blurRadius));

      // Pinning under the pointer changes depth and page space, not labels.
      await tester.tap(find.byTooltip('Pin sidebar'));
      await frame();
      expect(label, findsOneWidget);
      expect(edgeShadow(), restingShadow);
      await tester.tap(find.byTooltip('Unpin sidebar'));
      await frame();
      expect(label, findsOneWidget);

      // Slim mode hides the pin; leaving it opens the rail on hover, and the
      // pin then reserves the full page column without moving the rows.
      await mouse.moveTo(outside);
      setSlim(true);
      await tester.pumpAndSettle();
      expect(width(), narrow);
      expect(find.byTooltip('Pin sidebar'), findsNothing);
      setSlim(false);
      await tester.pumpAndSettle();
      await mouse.moveTo(inside);
      await tester.pumpAndSettle();
      final railLabel = find.descendant(
        of: rail,
        matching: find.text(staff ? 'Operations' : 'Blood Bank'),
      );
      final itemBeforePin = tester.getRect(railLabel);
      await tester.tap(find.byTooltip('Pin sidebar'));
      await frame();
      expect(slim, isFalse);
      expect(pinned, isTrue);
      expect(tester.getTopLeft(page).dx, wide);
      await tester.pumpAndSettle();
      expect(width(), wide);
      expect(find.byTooltip('Unpin sidebar'), findsOneWidget);
      expect(brand, findsOneWidget);
      expect(label, findsOneWidget);
      // Pinning changes the space reserved for the page, not the rail items.
      expect(tester.getRect(railLabel), itemBeforePin);
      expect(tester.takeException(), isNull);
    });
  }
}
