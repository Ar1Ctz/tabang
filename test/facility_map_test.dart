import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:tabang/core/repository.dart';
import 'package:tabang/screens/admin/operations_workspace_page.dart';
import 'package:tabang/screens/donor/find_donor_page.dart';
import 'package:tabang/theme.dart';
import 'package:tabang/widgets/digos_map_pane.dart';
import 'package:tabang/widgets/digos_vector_map.dart';
import 'package:tabang/widgets/map_location_picker.dart';
import 'package:tabang/widgets/map_places.dart';

void main() {
  final repo = TabangRepository.instance;
  setUp(() {
    repo.resetForTesting();
    final enabled = DigosVectorMap.tilesEnabled;
    DigosVectorMap.tilesEnabled = false;
    addTearDown(() => DigosVectorMap.tilesEnabled = enabled);
  });
  test('Focus follows the stagger of a second drive in the same area', () {
    const venue = LatLng(6.75, 125.35);
    const drives = [
      DigosDriveMarker(title: 'First', barangay: 'Zone 1', point: venue),
      DigosDriveMarker(
        title: 'Second',
        barangay: 'Zone 1',
        point: venue,
        highlighted: true,
      ),
    ];
    final target = DigosVectorMap.selectedDrivePoint(drives, const [])!;
    expect(target.latitude, closeTo(6.7518, 1e-8));
    expect(target.longitude, closeTo(125.3518, 1e-8));
  });
  for (final size in [const Size(360, 640), const Size(1280, 900)]) {
    testWidgets(
      'Staff pin review, map handoff and community visibility at $size',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        Future<void> open(
          String id, {
          OperationSection section = OperationSection.map,
        }) async {
          final user = repo.userById(id)!;
          repo.currentUser = user;
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey(id),
              theme: TabangTheme.light,
              home: Scaffold(
                body: user.role.isAdminSide
                    ? OperationsWorkspacePage(
                        user: user,
                        initialSection: section,
                      )
                    : FindDonorPage(user: user),
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        Future<void> tap(Finder target) async {
          await tester.ensureVisible(target);
          await tester.pumpAndSettle();
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        Finder key(String name) => find.byKey(ValueKey(name));
        DigosMapPane map() =>
            tester.widget<DigosMapPane>(find.byType(DigosMapPane));
        SegmentedButton<int> tabs() =>
            tester.widget<SegmentedButton<int>>(key('mapDirectoryTabs'));
        await open('USR-010');
        expect(tabs().segments.map((e) => e.value), [0, 1, 2, 3]);
        expect(tabs().selected, {3});
        final drive = map().drives.last;
        drive.onTap!();
        await tester.pumpAndSettle();
        expect(tabs().selected, {2});
        await tap(find.text('Close'));
        expect(
          map().drives.singleWhere((m) => m.highlighted).title,
          drive.title,
        );
        expect(find.text('Drives in ${drive.barangay}'), findsOneWidget);
        expect(find.text('Selected on map'), findsOneWidget);
        expect(
          tester
              .widget<MapDrives>(find.byType(MapDrives))
              .drives
              .every((d) => matchesDriveArea(d, drive.barangay)),
          isTrue,
        );
        map().onFacilityTap(map().facilities.first);
        await tester.pumpAndSettle();
        expect(tabs().selected, {1});
        expect(map().selectedFacilityName, digosFacilityPins.first.name);
        expect(find.text('Open inventory'), findsOneWidget);
        await tap(find.text('Close'));
        expect(find.text('Selected on map'), findsOneWidget);
        await tap(key('manageMapFacilities'));
        await tap(key('requestFacility'));
        await tester.enterText(key('facilityName'), 'Sample Riverside Clinic');
        await tester.enterText(key('facilityNote'), 'East entrance');
        await tap(find.text('Clinic'));
        await tap(key('pickFacilityLocation'));
        final picker = find.descendant(
          of: find.byType(MapLocationPicker),
          matching: find.byType(DigosVectorMap),
        );
        final point = DigosVectorMap.toMapFrame(const LatLng(6.75, 125.35));
        tester.widget<DigosVectorMap>(picker).onMapTap!(
          point,
          DigosVectorMap.barangayAt(point),
        );
        await tester.pumpAndSettle();
        await tap(find.text('Use this location'));
        await tap(key('submitFacility'));
        expect(repo.pendingFacilities.single.kind, 'clinic');
        expect(find.text('Review'), findsNothing);
        expect(tester.takeException(), isNull);
        await open('USR-038');
        expect(map().facilities, hasLength(3));
        await open('USR-011');
        await tap(
          find.descendant(
            of: key('mapDirectoryTabs'),
            matching: find.text('Facilities'),
          ),
        );
        await tap(key('manageMapFacilities'));
        expect(key('backToMapFromFacilities'), findsOneWidget);
        await tap(find.text('Review'));
        expect(tester.widget<DigosVectorMap>(picker).onMapTap, isNull);
        await tap(find.text('Approve'));
        expect(repo.pendingFacilities, isEmpty);
        await tap(find.text('Sample Riverside Clinic'));
        await tester.pumpAndSettle();
        expect(key('backToMapFromFacilities'), findsNothing);
        expect(map().selectedFacilityName, 'Sample Riverside Clinic');
        expect(tabs().selected, {1});
        await open('USR-038');
        expect(map().facilities, hasLength(4));
        final published = map().facilities.last;
        expect(published.point.latitude, closeTo(6.75, .00001));
        map().onFacilityTap(published);
        await tester.pumpAndSettle();
        expect(find.byType(MapFacilities), findsOneWidget);
        expect(find.text('Selected on map'), findsOneWidget);
        expect(key('manageMapFacilities'), findsNothing);
        expect(key('requestFacility'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
