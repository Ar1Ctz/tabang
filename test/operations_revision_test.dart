import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabang/core/models.dart';
import 'package:tabang/core/repository.dart';
import 'package:tabang/screens/admin/operations_map_page.dart';
import 'package:tabang/screens/admin/operations_workspace_page.dart';
import 'package:tabang/theme.dart';
import 'package:tabang/widgets/common.dart';
import 'package:tabang/widgets/digos_map_pane.dart';
import 'package:tabang/widgets/digos_vector_map.dart';
import 'package:tabang/widgets/tabang_checklist.dart';

void main() {
  final repo = TabangRepository.instance;
  setUp(() {
    repo.resetForTesting();
    final tiles = DigosVectorMap.tilesEnabled;
    DigosVectorMap.tilesEnabled = false;
    addTearDown(() => DigosVectorMap.tilesEnabled = tiles);
  });

  Future<void> open(WidgetTester tester, Size size, int section) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(
          body: OperationsWorkspacePage(
            user: repo.userById('USR-010')!,
            initialSection: OperationSection.values[section],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final width in [360.0, 500.0, 1280.0]) {
    testWidgets('Inventory tabs and actions fit at $width', (tester) async {
      await open(tester, Size(width, 844), 1);
      final print = tester.getRect(find.byTooltip('Print report'));
      final add = tester.getRect(find.text('Add unit'));
      final tabs = [
        for (int i = 0; i < 4; i++) find.byKey(ValueKey('inventoryTab-$i')),
      ];
      final rects = tabs.map(tester.getRect).toList();
      for (final rect in rects) {
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(width));
        expect(rect.overlaps(print), isFalse);
        expect(rect.overlaps(add), isFalse);
      }
      expect(rects[0].top, rects[1].top);
      expect(rects[2].top, rects[3].top);
      if (width < 600) {
        expect(rects[0].left, rects[2].left);
        expect(rects[1].right, rects[3].right);
        expect(print.top, greaterThan(rects[2].bottom));
      }
      // Every destination carries its own help, and on one line the actions
      // close the row rather than leaving an empty strip after Add unit.
      expect(find.byTooltip('What is this?'), findsOneWidget);
      final help = tester.getRect(find.byTooltip('What is this?'));
      expect(
        help.center.dy,
        closeTo(tester.getCenter(find.byTooltip('Print report')).dy, 2),
      );
      expect(help.right, lessThanOrEqualTo(add.left));
      if (width >= 900) {
        // One line: the actions close the row, leaving only the page gutter
        // instead of an empty strip after Add unit.
        expect(
          width - add.right,
          lessThan(40),
          reason: 'actions stay at the right edge of the tab row',
        );
        expect(
          add.left - print.right,
          lessThan(60),
          reason: 'help, print and Add unit sit together',
        );
      }
      await tester.tap(tabs[1]);
      await tester.pumpAndSettle();
      expect(find.byTooltip('What is this?'), findsOneWidget);
      // The three Requests checklists: on phones each takes a full row, so
      // the first and last share edges with the middle one and stack below it.
      final status = tester.getRect(
        find.byType(TabangChecklist<RequestStatus>),
      );
      final type = tester.getRect(find.byType(TabangChecklist<BloodType>));
      final urgency = tester.getRect(
        find.byType(TabangChecklist<RequestUrgency>),
      );
      if (width < 600) {
        expect(status.left, type.left);
        expect(status.right, urgency.right);
        expect(status.top, greaterThan(urgency.bottom));
      }
      await tester.tap(tabs[3]);
      await tester.pumpAndSettle();
      expect(find.text('No removed units'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final width in [360.0, 1280.0]) {
    testWidgets(
      'Staff drive details and map view keep the chosen venue at $width',
      (tester) async {
        await open(tester, Size(width, 844), 0);
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey('mapDirectoryTabs')),
            matching: find.text('Drives'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('manageMapDrives')));
        await tester.pumpAndSettle();
        final drive = (repo.drives.toList()
          ..sort((a, b) => a.startsAt.compareTo(b.startsAt)))[1];
        await tester.scrollUntilVisible(
          find.text(drive.title),
          240,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
        final card = find.byKey(ValueKey('staffDrive-${drive.id}'));
        final title = find.descendant(
          of: card,
          matching: find.text(drive.title),
        );
        await tester.ensureVisible(title);
        await tester.pumpAndSettle();
        await tester.tap(title);
        await tester.pumpAndSettle();
        final dialog = find.byType(TabangDialog);
        expect(
          find.descendant(of: dialog, matching: find.text(drive.title)),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: dialog,
            matching: find.text('${drive.expectedDonors} expected donors'),
          ),
          findsOneWidget,
        );
        await tester.tap(
          find.descendant(of: dialog, matching: find.text('Map view')),
        );
        await tester.pumpAndSettle();

        void expectSelected() {
          expect(dialog, findsNothing);
          final map = tester.widget<DigosMapPane>(find.byType(DigosMapPane));
          expect(
            map.drives.singleWhere((m) => m.highlighted).title,
            drive.title,
          );
          expect(map.controller.camera.zoom, closeTo(14.5, .01));
          expect(
            map.controller.camera.center.latitude,
            closeTo(staffDrivePoint(drive)!.latitude, .0001),
          );
          expect(
            map.controller.camera.center.longitude,
            closeTo(staffDrivePoint(drive)!.longitude, .0001),
          );
          expect(
            find.byKey(const ValueKey('highlightedDrivePin')),
            findsOneWidget,
          );
          expect(find.byType(CountBadge), findsOneWidget);
          expect(find.text('Selected on map'), findsOneWidget);
          expect(
            tester
                .widget<SegmentedButton<int>>(
                  find.byKey(const ValueKey('mapDirectoryTabs')),
                )
                .selected,
            {2},
          );
          expect(tester.takeException(), isNull);
        }

        expectSelected();
        final map = tester.widget<DigosMapPane>(find.byType(DigosMapPane));
        map.drives.singleWhere((m) => m.highlighted).onTap!();
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: dialog, matching: find.text(drive.title)),
          findsOneWidget,
        );
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        // "Map view" already left management for the map.
        expect(find.byKey(const ValueKey('backToMapFromDrives')), findsNothing);
        await tester.tap(
          find.byKey(const ValueKey('clearOperationsBarangayFilter')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('highlightedDrivePin')), findsNothing);
        if (width < 600) {
          await tester.drag(
            find.byKey(const ValueKey('mapSplitHandle')),
            const Offset(0, -360),
          );
          await tester.pumpAndSettle();
          expect(find.byType(DigosVectorMap), findsNothing);
        }
        // Reopen management from the map's Drives directory to check the
        // back link returns to the same directory.
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey('mapDirectoryTabs')),
            matching: find.text('Drives'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('manageMapDrives')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('backToMapFromDrives')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('backToMapFromDrives')), findsNothing);
        expect(
          tester
              .widget<SegmentedButton<int>>(
                find.byKey(const ValueKey('mapDirectoryTabs')),
              )
              .selected,
          {2},
        );
        await tester.tap(find.byKey(const ValueKey('manageMapDrives')));
        await tester.pumpAndSettle();
        final button = find.descendant(
          of: card,
          matching: find.text('Map view'),
        );
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
        expectSelected();
      },
    );
  }

  testWidgets('the workspace shows one tab row, not a copy of the map tabs', (
    tester,
  ) async {
    await open(tester, const Size(360, 780), 0);
    expect(find.byKey(const ValueKey('operationsSections')), findsNothing);
    final tabs = find.byKey(const ValueKey('mapDirectoryTabs'));
    final top = tester.getTopLeft(tabs).dy;
    for (final label in ['Donors', 'Facilities', 'Drives', 'Requests']) {
      await tester.tap(find.descendant(of: tabs, matching: find.text(label)));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(tabs).dy, closeTo(top, .1));
    }
    expect(find.byKey(const ValueKey('mapDirectoryTabs')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'staff map zone tap toggles off and exposes an inline Clear control',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final staff = repo.userById('USR-010')!;
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: OperationsMapPage(user: staff)),
        ),
      );
      await tester.pumpAndSettle();

      final mapCentre = tester.getCenter(find.byType(DigosVectorMap));
      final clear = find.byKey(const ValueKey('clearOperationsBarangayFilter'));
      await tester.tapAt(mapCentre);
      await tester.pumpAndSettle();
      expect(clear, findsOneWidget);
      expect(find.textContaining('in '), findsWidgets);
      expect(
        find.descendant(of: clear, matching: find.text('Clear')),
        findsOneWidget,
      );
      expect(tester.getSize(clear).height, greaterThanOrEqualTo(36));

      await tester.tapAt(mapCentre);
      await tester.pumpAndSettle();
      expect(clear, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
