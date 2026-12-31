import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabang/core/notifications.dart';
import 'package:tabang/core/repository.dart';
import 'package:tabang/screens/admin/admin_shell.dart';
import 'package:tabang/screens/donor/donor_shell.dart';
import 'package:tabang/theme.dart';
import 'package:tabang/widgets/onboarding.dart';

/// The rail used to swap between two complete layouts at full width: the slim
/// icons were 21 px and centred, the expanded icons 19 px and shifted right,
/// with a different row pitch and a pin row only in the slim state. Opening the
/// rail therefore looked like the buttons shrank and jumped upward.
void main() {
  final repo = TabangRepository.instance;

  setUp(() {
    repo.resetForTesting();
    NotificationReadStore.instance.resetForTesting();
  });

  for (final staff in [false, true]) {
    final portal = staff ? 'staff' : 'community';
    testWidgets('$portal rail keeps one button size while it opens', (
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

      await tester.pumpWidget(
        MaterialApp(
          theme: staff ? TabangTheme.dark : TabangTheme.light,
          home: staff
              ? AdminShell(
                  user: user,
                  themeMode: ThemeMode.dark,
                  onThemeModeChanged: (_) {},
                )
              : DonorShell(
                  user: user,
                  themeMode: ThemeMode.light,
                  onThemeModeChanged: (_) {},
                ),
        ),
      );
      await tester.pumpAndSettle();
      // Desktop rails start pinned open; unpin to reach the slim rail.
      await tester.tap(find.byTooltip('Unpin sidebar'));
      await tester.pumpAndSettle();

      final rail = find.byKey(const ValueKey('desktopNavigationRail'));
      final firstIcon = find.descendant(
        of: rail,
        // The first destination is selected by default, so it draws the
        // filled variant of its icon.
        matching: find.byIcon(staff ? Icons.dashboard : Icons.home),
      );
      final firstLabel = find.descendant(
        of: rail,
        matching: find.text(staff ? 'Overview' : 'Home'),
      );
      final bellIcon = find.descendant(
        of: find.byKey(const ValueKey('notificationBell')),
        matching: find.byWidgetPredicate(
          (w) =>
              w is Icon &&
              (w.icon == Icons.notifications_rounded ||
                  w.icon == Icons.notifications_outlined),
        ),
      );
      final avatar = find.descendant(of: rail, matching: find.byType(ClipOval));

      // Slim rail: one icon size, one column, no pin row.
      expect(find.byTooltip('Pin sidebar'), findsNothing);
      final slimIcon = tester.getRect(firstIcon);
      final slimRow = tester.getRect(firstIcon);
      final slimBell = tester.getRect(bellIcon);
      final slimAvatar = tester.getRect(avatar);
      expect(slimIcon.width, staff ? 19 : 21);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(700, 400));
      addTearDown(mouse.removePointer);
      await mouse.moveTo(const Offset(30, 300));

      // Sample the slide. Every frame must keep the same icon size and centre
      // line, and must not overflow because a label was laid out too wide.
      for (var i = 0; i < 14; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.takeException(), isNull);
        final icon = tester.getRect(firstIcon);
        expect(icon.width, slimIcon.width);
        expect(icon.center.dx, slimIcon.center.dx);
        expect(tester.getRect(bellIcon).center.dx, slimBell.center.dx);
      }
      await tester.pumpAndSettle();

      // Open rail: the same buttons, now with labels. Only the space to their
      // right grew. Hovering opens the rail without pinning it, so the open
      // rail offers "Pin sidebar"; the slim rail offers no pin at all.
      expect(tester.getRect(firstIcon).width, slimIcon.width);
      expect(tester.getRect(firstIcon).center.dx, slimIcon.center.dx);
      expect(tester.getRect(bellIcon).center.dx, slimBell.center.dx);
      expect(tester.getRect(avatar).center.dx, slimAvatar.center.dx);
      expect(tester.getRect(avatar).height, slimAvatar.height);
      expect(tester.getRect(firstIcon).center.dy, slimRow.center.dy);
      expect(find.byTooltip('Pin sidebar'), findsOneWidget);
      expect(find.byTooltip('Unpin sidebar'), findsNothing);

      // Labels keep one size while they are revealed rather than scaling.
      final label = tester.widget<Text>(firstLabel);
      expect(label.style!.fontSize, staff ? 13.5 : 14);

      // Pinning keeps the open rail exactly where it was.
      await tester.tap(find.byTooltip('Pin sidebar'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Unpin sidebar'), findsOneWidget);
      expect(tester.getRect(firstIcon), slimIcon.translate(0, 0));
      expect(tester.getRect(avatar).center.dx, slimAvatar.center.dx);

      // Leaving with the pointer keeps a pinned rail open.
      await mouse.moveTo(const Offset(700, 400));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Unpin sidebar'), findsOneWidget);
      expect(tester.getRect(firstIcon).width, slimIcon.width);

      // Unpinning closes it back to exactly the slim geometry.
      await tester.tap(find.byTooltip('Unpin sidebar'));
      await tester.pumpAndSettle();
      expect(tester.getRect(firstIcon), slimIcon);
      expect(tester.getRect(bellIcon).center.dx, slimBell.center.dx);
      expect(tester.getRect(avatar).center.dx, slimAvatar.center.dx);
      expect(find.byTooltip('Pin sidebar'), findsNothing);
      expect(find.byTooltip('Unpin sidebar'), findsNothing);
      expect(firstLabel, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
