import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabang/core/eligibility.dart';
import 'package:tabang/core/image_credits.dart';
import 'package:tabang/core/models.dart';
import 'package:tabang/core/repository.dart';
import 'package:tabang/screens/admin/admin_overview.dart';
import 'package:tabang/screens/admin/chat_moderation_page.dart';
import 'package:tabang/screens/admin/drive_management_page.dart';
import 'package:tabang/screens/admin/inventory_management.dart';
import 'package:tabang/screens/admin/operations_map_page.dart';
import 'package:tabang/screens/admin/admin_shell.dart';
import 'package:tabang/widgets/onboarding.dart';
import 'package:tabang/screens/admin/user_management_page.dart';
import 'package:tabang/screens/donor/blood_bank_page.dart';
import 'package:tabang/screens/donor/chat_page.dart';
import 'package:tabang/screens/donor/discover_page.dart';
import 'package:tabang/screens/donor/donor_hub_page.dart';
import 'package:tabang/screens/donor/find_donor_page.dart';
import 'package:tabang/screens/donor/requests_page.dart';
import 'package:tabang/screens/shared/about_help_page.dart';
import 'package:tabang/screens/shared/profile_page.dart';
import 'package:tabang/theme.dart';
import 'package:tabang/widgets/chapter_identity.dart';
import 'package:tabang/widgets/common.dart';
import 'package:tabang/widgets/digos_vector_map.dart';
import 'package:tabang/widgets/donor_list_card.dart';
import 'package:tabang/widgets/illustrations.dart';
import 'package:tabang/widgets/photo.dart';
import 'package:tabang/widgets/request_document_list.dart';
import 'package:tabang/widgets/request_list_card.dart';
import 'package:tabang/widgets/tabang_checklist.dart';
import 'package:tabang/widgets/tabang_dropdown.dart';

/// Flutter decodes JPEG, PNG and WebP. A download named `.jpg` whose bytes are
/// actually AVIF (or HEIC) is not an error the loader reports: it silently draws
/// the fallback icon, so bundled photography is checked by signature here.
bool _isDecodableImage(ByteData data) {
  final b = data.buffer.asUint8List();
  if (b.length < 12) return false;
  final jpeg = b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF;
  final png = b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47;
  final webp =
      b[0] == 0x52 &&
      b[1] == 0x49 &&
      b[2] == 0x46 &&
      b[3] == 0x46 &&
      b[8] == 0x57 &&
      b[9] == 0x45 &&
      b[10] == 0x42 &&
      b[11] == 0x50;
  return jpeg || png || webp;
}

void main() {
  final repo = TabangRepository.instance;

  setUp(() {
    repo.resetForTesting();
    // Widget tests must not attempt OpenStreetMap tile requests.
    DigosVectorMap.tilesEnabled = false;
  });

  testWidgets('discover shows quick actions above the full feed', (
    tester,
  ) async {
    final donor = repo.userById('USR-001')!;

    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: DiscoverPage(user: donor)),
      ),
    );

    // Single unified interface: hero, then the two primary actions, then the
    // organised feed. The old four-button + summary stack is gone.
    expect(find.text('View blood requests'), findsOneWidget);
    expect(find.text('Find a donor'), findsOneWidget);
    expect(find.text('Find a drive'), findsOneWidget);
    expect(find.text('Upcoming blood drives'), findsOneWidget);
    expect(find.text('Announcements & stories'), findsOneWidget);
  });

  testWidgets('find donor map loads the real boundaries and stays tappable', (
    tester,
  ) async {
    // Phone layout: the map stacks above the collapsible donor list.
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final donor = repo.userById('USR-001')!;

    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: FindDonorPage(user: donor)),
      ),
    );
    await tester.pumpAndSettle();

    // The vector map is mounted. The title card is desktop-only and the old
    // eyebrow/"2D VECTOR MAP" chrome is gone.
    expect(find.byType(DigosVectorMap), findsOneWidget);
    expect(find.text('Digos City Barangay Map'), findsNothing);
    expect(find.text('2D VECTOR MAP'), findsNothing);
    expect(find.text('ALL'), findsOneWidget);

    // Repeated taps must not wedge the page, and a tap selects a barangay
    // immediately (no double-tap recognizer holding the gesture).
    final mapCentre = tester.getCenter(find.byType(DigosVectorMap));
    for (var i = 0; i < 3; i++) {
      await tester.tapAt(mapCentre);
      await tester.pumpAndSettle();
    }
    expect(
      find.byKey(const ValueKey('clearDonorBarangayFilter')),
      findsOneWidget,
    );

    // Clear the filter so the rest of the test describes the whole directory.
    await tester.tap(find.byKey(const ValueKey('clearDonorBarangayFilter')));
    await tester.pumpAndSettle();

    expect(find.text('Available donors'), findsOneWidget);

    // The scale bar is tied to the live camera, not a cached zoom: its label
    // and the number of pixels drawn must describe the same ground distance.
    final map = tester.widget<DigosVectorMap>(find.byType(DigosVectorMap));
    final scale = mapScaleBarScale(
      zoom: map.controller.camera.zoom,
      latitude: map.controller.camera.center.latitude,
    );
    final scaleLabel = tester.widget<Text>(
      find.byKey(const ValueKey('mapScaleBarLabel')),
    );
    expect(scaleLabel.data, scale.label);
    final scaleLine = tester.widget<Container>(
      find.byKey(const ValueKey('mapScaleBarLine')),
    );
    expect(
      scaleLine.constraints?.maxWidth,
      closeTo(scale.width, 0.01),
      reason: 'the drawn ruler must match its label',
    );
    expect(find.textContaining('© OpenStreetMap contributors'), findsOneWidget);
    expect(find.textContaining('HOT style'), findsNothing);

    // The old four-mode dropdown and the header switches are gone. A draggable
    // divider now sits between the map and the directory.
    expect(find.byKey(const ValueKey('findDonorMapModeMenu')), findsNothing);
    expect(find.byKey(const ValueKey('hideDonorMapButton')), findsNothing);
    expect(find.byKey(const ValueKey('showDonorMapButton')), findsNothing);
    expect(find.byKey(const ValueKey('collapseDonorListButton')), findsNothing);
    final splitHandle = find.byKey(const ValueKey('mapSplitHandle'));
    expect(splitHandle, findsOneWidget);
    final halfHeight = tester.getSize(find.byType(DigosVectorMap)).height;

    // Pull the divider down: the map grows to the full page and the donor
    // panel becomes the compact restore bubble over it.
    await tester.drag(splitHandle, const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(find.byType(DigosVectorMap), findsOneWidget);
    // The donor pane is hidden, so only the restore bubble names the list.
    expect(find.textContaining('Available donors'), findsNothing);
    expect(find.text('Show donor list'), findsOneWidget);
    await tester.tap(find.byTooltip('Show donor list'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Available donors'), findsOneWidget);
    expect(find.text('Show donor list'), findsNothing);

    // Pull it up: the directory fills the page and the map steps aside.
    await tester.drag(splitHandle, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.byType(DigosVectorMap), findsNothing);
    expect(find.textContaining('Available donors'), findsOneWidget);

    // Pull it back down to the middle: the default half split returns.
    await tester.drag(splitHandle, const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(find.byType(DigosVectorMap), findsOneWidget);
    expect(find.textContaining('Available donors'), findsOneWidget);
    expect(
      tester.getSize(find.byType(DigosVectorMap)).height,
      closeTo(halfHeight, 1),
    );
  });

  testWidgets(
    'tapping the selected community map zone again clears it on Donors and '
    'Requests, and the clear button is easy to hit',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final tiles = DigosVectorMap.tilesEnabled;
      DigosVectorMap.tilesEnabled = false;
      addTearDown(() => DigosVectorMap.tilesEnabled = tiles);

      final donor = repo.userById('USR-001')!;
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: FindDonorPage(user: donor)),
        ),
      );
      await tester.pumpAndSettle();

      final mapCentre = tester.getCenter(find.byType(DigosVectorMap));
      final clear = find.byKey(const ValueKey('clearDonorBarangayFilter'));

      // First tap on a zone selects it; the header names the reset as Clear
      // rather than a bare close box that reads as "exit".
      await tester.tapAt(mapCentre);
      await tester.pumpAndSettle();
      expect(clear, findsOneWidget);
      expect(find.textContaining('Available donors in '), findsOneWidget);
      expect(
        find.descendant(of: clear, matching: find.text('Clear')),
        findsOneWidget,
      );
      expect(tester.getSize(clear).height, greaterThanOrEqualTo(36));

      // Tapping the same zone again returns to the full donor list.
      await tester.tapAt(mapCentre);
      await tester.pumpAndSettle();
      expect(clear, findsNothing);
      expect(find.text('Available donors'), findsOneWidget);

      // The Requests tab shares the same zone filter, toggle and clear button.
      await tester.tap(
        find.descendant(
          of: find.byType(SegmentedButton<int>),
          matching: find.text('Requests'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tapAt(mapCentre);
      await tester.pumpAndSettle();
      expect(find.textContaining('Requests in '), findsWidgets);
      expect(clear, findsOneWidget);
      await tester.tapAt(mapCentre);
      await tester.pumpAndSettle();
      expect(find.textContaining('Requests in '), findsNothing);
      expect(clear, findsNothing);

      // The visible button itself still clears an active zone filter.
      await tester.tapAt(mapCentre);
      await tester.pumpAndSettle();
      expect(clear, findsOneWidget);
      await tester.tap(clear);
      await tester.pumpAndSettle();
      expect(clear, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('find donor desktop layout keeps its overlays and controls', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final donor = repo.userById('USR-001')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.dark,
        home: Scaffold(body: FindDonorPage(user: donor)),
      ),
    );
    await tester.pumpAndSettle();

    // Wide layout: map left, donor pane right, with every overlay mounted.
    expect(find.text('ALL'), findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget);
    expect(find.byIcon(Icons.remove), findsOneWidget);
    expect(find.byIcon(Icons.fit_screen), findsOneWidget);
    // The legend keeps the donor-density key. The boundary / pin layer rows
    // were removed: the map already shows them, and they made the panel read
    // as a layers menu.
    expect(find.text('DONOR DENSITY'), findsOneWidget);
    expect(find.text('Digos City boundary'), findsNothing);
    expect(find.textContaining('Available donors'), findsOneWidget);

    // The overlay controls must be tappable.
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();

    // Tapping a barangay filters the donor list. The exact polygon under the
    // centre depends on the fitted bounds, so try a few points and require at
    // least one hit.
    final mapCentre = tester.getCenter(find.byType(DigosVectorMap));
    var selected = false;
    for (final offset in <Offset>[
      Offset.zero,
      const Offset(0, 120),
      const Offset(-90, -80),
      const Offset(60, 180),
    ]) {
      await tester.tapAt(mapCentre + offset);
      await tester.pumpAndSettle();
      // A tap that lands on a drive pin opens the drives sheet instead of
      // selecting the barangay; dismiss it and try the next point.
      if (find.textContaining('Blood drives ·').evaluate().isNotEmpty) {
        await tester.tapAt(const Offset(8, 8));
        await tester.pumpAndSettle();
        continue;
      }
      if (find.textContaining('Available donors in').evaluate().isNotEmpty) {
        selected = true;
        break;
      }
    }
    expect(selected, isTrue, reason: 'a map tap should select a barangay');

    // The vertical divider collapses the donor pane to the map-only restore
    // bar and expands it again.
    await tester.drag(
      find.byKey(const ValueKey('mapSplitHandle')),
      const Offset(400, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('Show donor list'), findsOneWidget);
    await tester.tap(find.byTooltip('Show donor list'));
    await tester.pumpAndSettle();
    expect(find.text('Show donor list'), findsNothing);
    expect(find.textContaining('Available donors'), findsOneWidget);
  });

  testWidgets('find donor map style follows the active theme', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final donor = repo.userById('USR-001')!;

    // Dark app theme (system dark): the map opens dark, so the style button
    // offers to switch back to light.
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.dark,
        home: Scaffold(body: FindDonorPage(user: donor)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.light_mode_outlined), findsOneWidget);

    // A live theme change re-syncs the map when the user has not overridden.
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: FindDonorPage(user: donor)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.dark_mode_outlined), findsOneWidget);

    // The style button still pins a per-visit override.
    await tester.tap(find.byIcon(Icons.dark_mode_outlined));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.light_mode_outlined), findsOneWidget);
  });

  testWidgets('empty states render the vector illustration', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: const Scaffold(
          body: EmptyState(art: TabangArt.requests, title: 'Nothing here'),
        ),
      ),
    );

    expect(find.byType(TabangIllustration), findsOneWidget);
    expect(find.text('Nothing here'), findsOneWidget);
  });

  testWidgets('page header stacks actions so the title never gets squeezed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(
          body: PageHeader(
            title: 'Discover',
            subtitle: 'Updates and drives across Digos City.',
            actions: [SizedBox(width: 240, height: 40, child: Container())],
          ),
        ),
      ),
    );

    final title = tester.getSize(find.text('Discover'));
    expect(title.height, lessThan(50));
    // Headers are one compact line now: the description is exposed as a
    // hover/label tooltip instead of a second grey paragraph.
    expect(
      find.byTooltip('Updates and drives across Digos City.'),
      findsOneWidget,
    );
  });

  testWidgets('Home quick action "Find a drive" always reaches the drive rail', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final donor = repo.userById('USR-001')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: DiscoverPage(user: donor)),
      ),
    );
    await tester.pumpAndSettle();

    // Only the Explore and Blood Drives categories mount the rail, so from the
    // Stories view the button used to return without doing anything visible.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Stories'));
    await tester.pumpAndSettle();
    expect(find.text('Upcoming blood drives'), findsNothing);

    await tester.tap(find.text('Find a drive'));
    await tester.pumpAndSettle();
    expect(
      find.text('Upcoming blood drives'),
      findsOneWidget,
      reason: 'Find a drive must switch to a view that carries the rail',
    );
  });

  testWidgets('every content item ships a bundled photo asset', (tester) async {
    for (final item in repo.content) {
      expect(
        item.imageAsset,
        isNotNull,
        reason: '${item.id} should point at a bundled photo',
      );
      final data = await rootBundle.load(item.imageAsset!);
      expect(
        data.lengthInBytes,
        greaterThan(1000),
        reason: '${item.imageAsset} is missing or empty',
      );
      expect(
        _isDecodableImage(data),
        isTrue,
        reason: '${item.imageAsset} is not a JPEG/PNG/WebP file',
      );
    }

    // Each card should still have its own photograph rather than repeating
    // one placeholder across the whole feed.
    final distinct = repo.content.map((c) => c.imageAsset).toSet();
    expect(distinct.length, greaterThanOrEqualTo(8));

    // Every seeded drive ships its own photograph from the Blood Drives
    // folder, and each one resolves to a credit entry.
    final drivePhotos = <String>{};
    for (final drive in repo.drives) {
      final photo = drive.photoAsset;
      expect(photo, isNotNull, reason: '${drive.id} should have a photo');
      final data = await rootBundle.load(photo!);
      expect(
        data.lengthInBytes,
        greaterThan(1000),
        reason: '$photo is missing or empty',
      );
      expect(
        _isDecodableImage(data),
        isTrue,
        reason: '$photo is not a JPEG/PNG/WebP file',
      );
      expect(
        creditForAsset(photo),
        isNotNull,
        reason: '$photo has no credit entry',
      );
      drivePhotos.add(photo);
    }
    expect(drivePhotos.length, repo.drives.length);

    // Every bundled content image resolves to its own credit entry.
    final credited = distinct.where((asset) => creditForAsset(asset) != null);
    expect(credited.length, distinct.length);

    final icon = await rootBundle.load('assets/branding/app_icon.png');
    expect(icon.lengthInBytes, greaterThan(1000));
  });

  testWidgets(
    'discover uses local photos in the hero, feed and article dialog',
    (tester) async {
      final donor = repo.userById('USR-001')!;

      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: DiscoverPage(user: donor)),
        ),
      );
      await tester.pumpAndSettle();

      // Hero, content cards and the two drive cards all use TabangPhoto.
      expect(find.byType(TabangPhoto), findsWidgets);
      // The feed itself carries no credit text any more — attribution lives in
      // the details dialog that opens when a card is tapped.
      expect(find.byType(PhotoCredit), findsNothing);

      await tester.ensureVisible(find.text('Read the story'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Read the story'));
      await tester.pumpAndSettle();
      expect(find.byType(TabangPhoto), findsWidgets);
      expect(find.byType(PhotoCredit), findsOneWidget);

      // Tapping the chip opens the licence and the source link. Asset paths are
      // deliberately not shown to users.
      await tester.tap(find.byType(PhotoCredit));
      await tester.pumpAndSettle();
      expect(find.text('Photo credit'), findsOneWidget);
      expect(find.text('Source'), findsOneWidget);
      expect(find.textContaining('assets/images'), findsNothing);
    },
  );

  testWidgets('a missing photo renders the themed fallback, not an error box', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: const Scaffold(
          body: SizedBox(
            width: 240,
            height: 140,
            child: TabangPhoto(
              'assets/images/not_bundled.jpg',
              fallbackIcon: Icons.bloodtype_outlined,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.bloodtype_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('staff operations map reuses the community map chrome', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 900);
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

    // Same map surface as Find Donor: title card, blood-type chips, zoom and
    // fit stack, donor-style side panel with the draggable divider.
    expect(find.byType(DigosVectorMap), findsOneWidget);
    expect(find.text('Digos City Barangay Map'), findsOneWidget);
    expect(find.text('ALL'), findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget);
    expect(find.byIcon(Icons.fit_screen), findsOneWidget);
    expect(find.text('Open requests'), findsOneWidget);
    // Staff open on the amber request-workload ramp, with a legend switch to
    // the community donor-density ramp. The switch itself names the layers,
    // so the legend card carries no second title repeating it.
    expect(find.text('None open'), findsOneWidget);
    expect(find.text('No available donors'), findsNothing);
    expect(find.byKey(const ValueKey('mapSplitHandle')), findsOneWidget);
    // "Requests" is both the queue tab and the legend's layer switch; the
    // second panel tab is the donor directory, not the registrations queue
    // (that queue lives on the Users page).
    expect(find.text('Requests'), findsWidgets);
    expect(find.text('Donors'), findsWidgets);
    expect(find.text('Registrations'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('operationsHeatDonors')));
    await tester.pumpAndSettle();
    expect(find.text('No available donors'), findsOneWidget);
    expect(find.text('None open'), findsNothing);
    // Switching to the donor heat also brings the donor list forward.
    expect(find.text('Donors'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('operationsHeatRequests')));
    await tester.pumpAndSettle();
    expect(find.text('None open'), findsOneWidget);

    // The old staff-only chrome is gone: no page header, inventory shortcut,
    // size menu, layer toggle or "city-wide queue" section.
    expect(find.text('Operations map'), findsNothing);
    expect(find.text('Inventory queue'), findsNothing);
    expect(find.text('City-wide queue'), findsNothing);
    expect(find.byKey(const ValueKey('mapSizeMenu')), findsNothing);

    // The blood-type chips filter the request panel, like the donor map. The
    // donor list also carries "O+" chips, so target the filter row (built first).
    await tester.tap(find.text('O+').first);
    await tester.pumpAndSettle();
    expect(find.text('Open requests'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone operations map uses the draggable split handle', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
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

    expect(find.byType(DigosVectorMap), findsOneWidget);
    expect(find.byKey(const ValueKey('mapSplitHandle')), findsOneWidget);
    expect(find.byKey(const ValueKey('hideOperationsMapButton')), findsNothing);
    expect(find.byKey(const ValueKey('showOperationsMapButton')), findsNothing);
    expect(
      find.byKey(const ValueKey('collapseOperationsListButton')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('mapSizeMenu')), findsNothing);

    // Pull the divider down: the map keeps the page, and the request list
    // becomes the compact restore bubble over the map.
    await tester.drag(
      find.byKey(const ValueKey('mapSplitHandle')),
      const Offset(0, 300),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DigosVectorMap), findsOneWidget);
    // The request pane is collapsed to its restore bubble.
    expect(find.text('Open requests'), findsNothing);
    expect(find.text('Show request list'), findsOneWidget);
    await tester.tap(find.byTooltip('Show request list'));
    await tester.pumpAndSettle();
    expect(find.text('Open requests'), findsOneWidget);
    expect(find.text('Show request list'), findsNothing);

    // Pull it up: the list fills the page and the map steps aside.
    await tester.drag(
      find.byKey(const ValueKey('mapSplitHandle')),
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DigosVectorMap), findsNothing);
    expect(find.byKey(const ValueKey('mapSplitHandle')), findsOneWidget);

    // Pull it back down to restore the half split.
    await tester.drag(
      find.byKey(const ValueKey('mapSplitHandle')),
      const Offset(0, 300),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DigosVectorMap), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('blood-type balance pills say more or short, not +N', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: const Scaffold(body: AdminOverviewPage()),
      ),
    );
    await tester.pumpAndSettle();

    final labelled = repo
        .bloodTypeStats()
        .where((stat) => stat.balance != 0)
        .toList();
    expect(labelled, isNotEmpty);
    for (final stat in labelled) {
      final label = stat.balance > 0
          ? '${stat.balance} more'
          : '${stat.balance.abs()} short';
      expect(
        find.text(label),
        findsWidgets,
        reason: '${stat.bloodType.label} must explain its balance',
      );
    }

    // The old pill was a bare "+12"/"-3" with no unit or direction.
    expect(find.textContaining(RegExp(r'^\+\d+$')), findsNothing);
    expect(
      find.textContaining('The pill is the balance'),
      findsOneWidget,
      reason: 'the card explains donations minus requests',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('inventory exposes add-stock and the booked-slot queue', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final staff = repo.userById('USR-010')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: InventoryManagementPage(currentUser: staff)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Add unit'), findsOneWidget);

    await tester.tap(find.textContaining('Booked slots'));
    await tester.pumpAndSettle();
    // Seeded REQ-011 is still awaiting review, so its slot and the verify
    // action are reachable: the row opens the details, which carry the action.
    expect(find.text('Awaiting verification'), findsWidgets);
    await tester.tap(find.textContaining('Awaiting verification').first);
    await tester.pumpAndSettle();
    expect(find.text('Verify and open'), findsWidgets);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    // Request cards stay compact, so the requester and attachments move into
    // the details dialog behind a tap on the card.
    await tester.tap(find.text('Requests'));
    await tester.pumpAndSettle();
    expect(find.byType(RequestDocumentList), findsNothing);
    final firstCard = find.byType(RequestListCard).first;
    await tester.ensureVisible(firstCard);
    await tester.pumpAndSettle();
    await tester.tap(firstCard);
    await tester.pumpAndSettle();
    expect(find.byType(RequestDocumentList), findsWidgets);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // The removed-units ledger keeps a removal visible and offers a restore.
    final removed = repo.units.first;
    expect(repo.removeBloodUnit(removed.barcode, actorId: staff.id), isTrue);
    // The card tap above scrolled the page down; bring the tab strip back.
    await tester.ensureVisible(find.textContaining('Removed units'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Removed units'));
    await tester.pumpAndSettle();
    expect(find.text('Restore to stock'), findsWidgets);
    expect(find.textContaining(removed.barcode), findsWidgets);
    await tester.tap(find.text('Restore to stock').first);
    await tester.pumpAndSettle();
    expect(repo.units.any((u) => u.barcode == removed.barcode), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('donor hub shows the away notice and can activate again', (
    tester,
  ) async {
    // A tall viewport keeps every hub card built so the availability notice
    // is in the tree without scrolling a lazy list.
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final away = repo.userById('USR-039')!;

    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: DonorHubPage(user: away)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text("I'm active"), findsOneWidget);
    expect(find.textContaining('marks donors away'), findsOneWidget);

    await tester.tap(find.text("I'm active"));
    await tester.pumpAndSettle();
    expect(find.textContaining('marks donors away'), findsNothing);
    expect(
      find.text('You are visible to compatible recipients.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('operations workspace moves between map and inventory', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final staff = repo.userById('USR-010')!;
    repo.currentUser = staff;
    repo.completeOnboarding(staff.id);
    repo.markTabTourSeen(staff.id, 'welcome');
    skipTabTips(staff);
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: AdminShell(
          user: staff,
          themeMode: ThemeMode.light,
          onThemeModeChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> navigate(String label) async {
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('desktopNavigationRail')),
          matching: find.text(label),
        ),
      );
      await tester.pumpAndSettle();
    }

    await navigate('Facilities');
    expect(find.text('Request pin'), findsOneWidget);
    expect(find.text('Back to map'), findsNothing);
    await navigate('Blood drives');
    expect(find.text('Add drive'), findsOneWidget);
    await navigate('City map');
    expect(find.byType(DigosVectorMap), findsOneWidget);
    expect(find.byKey(const ValueKey('operationsSections')), findsNothing);
    await navigate('Inventory');
    expect(find.text('Add unit'), findsOneWidget);
    await navigate('City map');
    expect(find.text('Open requests'), findsOneWidget);

    // Opening a request from the map lands on the Requests tab, not the units
    // list, with that request's card focused.
    // Map cards use a compact trailing arrow button so the action row never
    // wraps on the narrow side panel; the chatty label lives in its tooltip.
    final openInRequests = find.byTooltip('Open in Requests').first;
    await tester.ensureVisible(openInRequests);
    await tester.pumpAndSettle();
    await tester.tap(openInRequests);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Cards show the patient name and number'),
      findsOneWidget,
    );
    // The jump target is outlined, then the outline clears so it cannot stay
    // stuck on the first request the map opened.
    bool hasHighlightedCard() => tester
        .widgetList<SurfaceCard>(find.byType(SurfaceCard))
        .any((card) => card.highlighted);
    expect(hasHighlightedCard(), isTrue);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(hasHighlightedCard(), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('staff chat can start a new conversation from search', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final staff = repo.userById('USR-010')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: ChatPage(user: staff, allowNewConversation: true)),
      ),
    );
    await tester.pumpAndSettle();

    // The staff room is listed for staff with its staff-only marker (the
    // auto-opened header repeats the name, hence findsWidgets).
    expect(find.text('Staff room'), findsWidgets);
    expect(find.text('Staff only'), findsWidgets);

    await tester.tap(find.byTooltip('New conversation'));
    await tester.pumpAndSettle();
    expect(find.text('New conversation'), findsWidgets);

    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Juan',
    );
    await tester.pumpAndSettle();

    final donorTile = find.byKey(const ValueKey('newConversation-USR-001'));
    expect(donorTile, findsOneWidget);
    await tester.tap(donorTile);
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Write a message'), findsOneWidget);
    // Staff can choose the chapter identity or their own account; the safe
    // default is the chapter.
    expect(find.text('Sending as the PRC chapter identity'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('staff user record opens details and the donation window', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final staff = repo.userById('USR-010')!;
    final before = repo.userById('USR-001')!.totalDonations;

    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: UserManagementPage(currentUser: staff)),
      ),
    );
    await tester.pumpAndSettle();

    // Search on a fragment so the field's own text does not also match the
    // list row's full name.
    await tester.enterText(find.byType(TextField).first, 'Dela');
    await tester.pumpAndSettle();

    final name = find.text('Juan Dela Cruz');
    expect(name, findsOneWidget);
    await tester.tap(name);
    await tester.pumpAndSettle();

    // Contact details stay in the staff/admin-only record dialog.
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('juan.delacruz@tabang.app'), findsOneWidget);
    expect(
      find.textContaining('visible to chapter staff and administrators only'),
      findsOneWidget,
    );

    final donationWindow = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Donation window'),
    );
    await tester.ensureVisible(donationWindow);
    await tester.pumpAndSettle();
    await tester.tap(donationWindow);
    await tester.pumpAndSettle();
    expect(find.text('Donation window · JuanDC'), findsOneWidget);

    await tester.tap(find.text('Update window'));
    await tester.pumpAndSettle();

    expect(repo.userById('USR-001')!.totalDonations, before);
    expect(find.text('Donation window updated for JuanDC.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('staff can remove a warning from an account record', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final staff = repo.userById('USR-010')!;
    // Seeded warned account with two warnings.
    expect(repo.userById('USR-003')!.warningCount, 2);

    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: UserManagementPage(currentUser: staff)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'Rogel');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rogelio Bautista'));
    await tester.pumpAndSettle();

    // The record lists the warnings and offers a per-warning remove control.
    expect(find.textContaining('Moderation warnings'), findsOneWidget);
    final removeButton = find.widgetWithText(TextButton, 'Remove');
    expect(removeButton, findsWidgets);
    await tester.ensureVisible(removeButton.first);
    await tester.pumpAndSettle();
    await tester.tap(removeButton.first);
    await tester.pumpAndSettle();

    expect(repo.userById('USR-003')!.warningCount, 1);
    expect(repo.warningsFor('USR-003'), hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('profile carries the account standing history', (tester) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final warned = repo.userById('USR-003')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: ProfilePage(user: warned)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Account standing'), findsOneWidget);
    expect(find.text('2 of 3'), findsOneWidget);
    expect(find.text('What you can do now'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('donor hub locks a staff-restricted donation type', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // Seeded demo account: limited to red cells and plasma.
    final juan = repo.userById('USR-001')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: DonorHubPage(user: juan)),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Chapter staff have limited this account'),
      findsOneWidget,
    );
    Finder choice(BloodComponent type) => find.byKey(ValueKey(type));
    expect(
      tester
          .widget<OutlinedButton>(choice(BloodComponent.wholeBlood))
          .onPressed,
      isNull,
    );
    expect(
      tester.widget<OutlinedButton>(choice(BloodComponent.packedRbc)).onPressed,
      isNotNull,
    );
    for (final width in [490.0, 360.0, 320.0]) {
      tester.view.physicalSize = Size(width, 1400);
      await tester.pumpAndSettle();
      final rects = BloodComponent.values
          .map((c) => tester.getRect(choice(c)))
          .toList();
      for (final rect in rects) {
        expect(rect.width, closeTo(rects.first.width, .1));
        expect(rect.height, greaterThanOrEqualTo(48));
        expect(rect.right, lessThan(width));
      }
      if (width == 490) {
        expect(rects[0].top, rects[1].top);
        expect(rects[0].left, rects[2].left);
        expect(rects[1].right, rects[3].right);
        expect(rects[0].bottom, rects[1].bottom);
      } else {
        expect(rects[1].top, greaterThan(rects[0].bottom));
        expect(rects[0].left, rects[1].left);
      }
      expect(tester.takeException(), isNull);
    }
    final plasma = choice(BloodComponent.values.last);
    await tester.ensureVisible(plasma);
    await tester.pumpAndSettle();
    await tester.tap(plasma);
    await tester.pumpAndSettle();
    expect(find.textContaining('of 2 eligible'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('about references group the stories and learn articles', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: const Scaffold(body: AboutHelpPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();

    expect(find.text('References'), findsOneWidget);
    expect(find.text('Stories'), findsWidgets);
    expect(find.text('Learn & Prepare'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('community map request cards hand off to the Requests tab', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1300, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    var opened = 0;
    String? openedId;
    final donor = repo.userById('USR-001')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(
          body: FindDonorPage(
            user: donor,
            onOpenRequests: (id) {
              opened++;
              openedId = id;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Switch the side panel to its Requests tab.
    final panelTab = find
        .descendant(
          of: find.byType(SegmentedButton<int>),
          matching: find.text('Requests'),
        )
        .first;
    await tester.ensureVisible(panelTab);
    await tester.pumpAndSettle();
    await tester.tap(panelTab);
    await tester.pumpAndSettle();

    expect(find.text('Open in Requests'), findsWidgets);
    final openButton = find.text('Open in Requests').first;
    await tester.ensureVisible(openButton);
    await tester.pumpAndSettle();
    await tester.tap(openButton);
    await tester.pumpAndSettle();
    expect(opened, 1);
    // The hand-off names the specific request so the Requests tab can scroll
    // to it, instead of dropping the user at the top of the list.
    expect(openedId, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('request cards open details and show one filter guide', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final donor = repo.userById('USR-001')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: RequestsPage(user: donor)),
      ),
    );
    await tester.pumpAndSettle();
    // Your requests is the default tab; Patient 205 belongs to another user,
    // so open the Other requests board first.
    await tester.tap(find.text('Other requests'));
    await tester.pumpAndSettle();

    // Urgency and state now share one guide beside the filter row instead of
    // two tips stacked above it.
    expect(find.byIcon(Icons.help_outline), findsOneWidget);
    expect(find.byTooltip('Request options'), findsNothing);

    await tester.tap(find.byIcon(Icons.help_outline));
    await tester.pumpAndSettle();
    expect(find.text('Urgency & request states'), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();

    // The whole card opens the full record; there is no three-dot menu.
    final card = find.ancestor(
      of: find.text('Patient 205'),
      matching: find.byType(SurfaceCard),
    );
    expect(card, findsOneWidget);

    // Clickable cards warm their surface and border on hover, then return to
    // rest when the pointer leaves.
    BoxDecoration decorationOf() =>
        tester
                .widget<AnimatedContainer>(
                  find
                      .descendant(
                        of: card,
                        matching: find.byType(AnimatedContainer),
                      )
                      .first,
                )
                .decoration!
            as BoxDecoration;
    final resting = decorationOf().color;

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(card));
    await tester.pumpAndSettle();
    expect(decorationOf().color, isNot(resting));
    expect(
      (decorationOf().border! as Border).top.color,
      TabangColors.crimson.withValues(alpha: 0.35),
    );

    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(decorationOf().color, resting);

    await tester.tap(card);
    await tester.pumpAndSettle();

    expect(find.text('Request ID'), findsOneWidget);
    expect(find.text('REQ-007'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('another user cannot open a request private documents', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final donor = repo.userById('USR-001')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: RequestsPage(user: donor)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Other requests'));
    await tester.pumpAndSettle();

    // A pending submission from another account stays out of the community
    // board until staff verify it.
    expect(find.text('Patient 055'), findsNothing);

    // The clinical note is private medical context, not a public caption.
    const privateNote =
        'Trauma case in the emergency room. Universal donor needed.';
    expect(find.text(privateNote), findsNothing);

    // REQ-007 belongs to USR-029. A donor may read the community need, but the
    // uploaded medical documents and the requester's private notes stay with
    // the requester and chapter staff.
    await tester.tap(
      find.ancestor(
        of: find.text('Patient 205'),
        matching: find.byType(SurfaceCard),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(RequestDocumentList), findsNothing);
    expect(find.text('Documents'), findsNothing);
    expect(find.text(privateNote), findsNothing);
    expect(find.text('Chapter review note'), findsNothing);
    expect(find.text('Clinical note'), findsNothing);
    expect(
      find.textContaining('Medical documents and the requester'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a requester still sees their own clinical note', (tester) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final requester = repo.userById('USR-029')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: RequestsPage(user: requester)),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Trauma case in the emergency room. Universal donor needed.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('request cards put status and urgency at the top right', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final donor = repo.userById('USR-001')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: RequestsPage(user: donor)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Other requests'));
    await tester.pumpAndSettle();

    final card = find.ancestor(
      of: find.text('Patient 205'),
      matching: find.byType(SurfaceCard),
    );
    final cardRect = tester.getRect(card);
    final pills = find.descendant(of: card, matching: find.byType(StatusPill));
    // Status and urgency both live in the header. The donor card may also show
    // a Verified marker in its facts row, so match the first two.
    expect(pills, findsAtLeastNWidgets(2));

    // Both indicators sit in the upper-right quadrant, above the hospital and
    // facts rows. The narrow card must still lay out without overflowing.
    for (final element in pills.evaluate().take(2)) {
      final rect = tester.getRect(find.byWidget(element.widget));
      expect(rect.center.dx, greaterThan(cardRect.center.dx));
      expect(rect.center.dy, lessThan(cardRect.center.dy));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('donor card keeps the coordinating request in the top right', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final donor = repo.userById('USR-001')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(TabangSpace.lg),
            child: DonorListCard(
              donor: donor,
              eligibility: EligibilityEngine.evaluate(donor),
              commitmentId: 'REQ-003',
              actions: [
                TextButton(onPressed: () {}, child: const Text('Message')),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final card = find.byType(DonorListCard);
    final cardRect = tester.getRect(card);
    final coordinating = find.text('Coordinating · REQ-003');
    expect(coordinating, findsOneWidget);

    // The commitment pill sits with the eligibility pill in the header, not
    // down in the action row, and the narrow card still lays out cleanly.
    final pillRect = tester.getRect(coordinating);
    expect(pillRect.center.dx, greaterThan(cardRect.center.dx));
    expect(pillRect.center.dy, lessThan(cardRect.center.dy));
    expect(pillRect.bottom, lessThan(tester.getRect(find.text('Message')).top));
    expect(tester.takeException(), isNull);
  });

  testWidgets('map hand-off focuses a request that is not the viewer own', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // Maria is a recipient. The community map lists every request, so the
    // hand-off must land on one she did not post instead of dropping her at
    // the top of a Mine-only list. REQ-007 is critical, which also proves the
    // outline is the locator and not a permanent critical-urgency border.
    final recipient = repo.userById('USR-009')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(
          body: RequestsPage(
            user: recipient,
            focusRequestId: 'REQ-007',
            focusRequestToken: 1,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final card = find.ancestor(
      of: find.text('Patient 205'),
      matching: find.byType(SurfaceCard),
    );
    expect(card, findsOneWidget);
    expect(tester.widget<SurfaceCard>(card).highlighted, isTrue);

    // The outline is a locator, not a permanent state: it clears after the
    // user has had time to see where they landed.
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(tester.widget<SurfaceCard>(card).highlighted, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('request queues lead with critical and then urgent', (
    tester,
  ) async {
    // Same urgency bands on both sides of the app, oldest request first within
    // a band.
    final community = repo.communityRequests;
    final urgencyRank = {
      for (final (i, urgency) in const [
        RequestUrgency.critical,
        RequestUrgency.urgent,
        RequestUrgency.routine,
      ].indexed)
        urgency: i,
    };
    for (var i = 1; i < community.length; i++) {
      final previous = community[i - 1];
      final current = community[i];
      final byUrgency = urgencyRank[previous.urgency]!.compareTo(
        urgencyRank[current.urgency]!,
      );
      expect(byUrgency, lessThanOrEqualTo(0));
      if (byUrgency == 0) {
        expect(
          previous.createdAt.isAfter(current.createdAt),
          isFalse,
          reason: 'older requests come first inside an urgency band',
        );
      }
    }
  });

  testWidgets('report rows offer warning and suspend, not dismiss', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1300, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final staff = repo.userById('USR-010')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: ChatModerationPage(currentUser: staff)),
      ),
    );
    await tester.pumpAndSettle();

    final reportsButton = find.textContaining('User reports').first;
    await tester.ensureVisible(reportsButton);
    await tester.pumpAndSettle();
    await tester.tap(reportsButton);
    await tester.pumpAndSettle();

    // The seeded report is on Rogel, so both moderation actions are present.
    expect(find.text('Issue warning'), findsWidgets);
    expect(find.text('Suspend'), findsWidgets);
    expect(find.text('Dismiss'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('drive form pins the venue and auto-detects the barangay', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1300, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final staff = repo.userById('USR-010')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: DriveManagementPage(currentUser: staff)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add drive').first);
    await tester.pumpAndSettle();

    expect(find.text('Pin the venue on the map'), findsOneWidget);
    await tester.tap(find.text('Pin the venue on the map'));
    await tester.pumpAndSettle();
    expect(find.text('Pin the drive venue'), findsOneWidget);
    expect(find.text('No location pinned yet.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('community requests board filters by lifecycle state', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final donor = repo.userById('USR-001')!;
    final others = repo.communityRequests
        .where((r) => r.requesterId != donor.id)
        .toList();
    final openCount = others
        .where((r) => r.status == RequestStatus.open)
        .length;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: RequestsPage(user: donor)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Other requests'));
    await tester.pumpAndSettle();

    final stateField = find.byType(TabangChecklist<RequestStatus>);
    Finder inStateField(String text) =>
        find.descendant(of: stateField, matching: find.text(text));
    // The board is the one SliverList inside the page's CustomScrollView; its
    // delegate's child count is the number of request cards listed.
    int listedCards() {
      final slivers = tester.widgetList<SliverList>(
        find.descendant(
          of: find.byType(RequestsPage),
          matching: find.byType(SliverList),
        ),
      );
      final board = slivers.firstWhere((list) {
        final delegate = list.delegate;
        return delegate is SliverChildBuilderDelegate &&
            (delegate.estimatedChildCount ?? 0) > 0;
      });
      return (board.delegate as SliverChildBuilderDelegate)
          .estimatedChildCount!;
    }

    expect(inStateField('Any state'), findsOneWidget);
    expect(listedCards(), others.length);
    final compatible = others
        .where(
          (r) => Compatibility.canDonateComponentTo(
            donor.bloodType!,
            r.bloodType,
            r.component,
          ),
        )
        .length;
    final toggle = find.text('Show compatible');
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(listedCards(), compatible);
    expect(inStateField('$compatible'), findsOneWidget);
    expect(find.text('Not compatible'), findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(listedCards(), others.length);

    // The state filter is a checklist now: open it and tick a state. Ticking
    // applies straight away and the sheet stays open until Done.
    await tester.tap(inStateField('Any state'));
    await tester.pumpAndSettle();
    expect(find.text('Show by state'), findsOneWidget);
    expect(find.byKey(const ValueKey('checklistDone')), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(ListView),
        matching: find.text(RequestStatus.open.label),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Show by state'), findsOneWidget);
    expect(listedCards(), openCount);
    await tester.tap(find.byKey(const ValueKey('checklistDone')));
    await tester.pumpAndSettle();

    // Closed sheet: the field names the ticked state and the narrowed count.
    expect(find.text('Show by state'), findsNothing);
    expect(inStateField('Any state'), findsNothing);
    expect(inStateField(RequestStatus.open.label), findsOneWidget);
    expect(inStateField('$openCount'), findsOneWidget);
    expect(listedCards(), openCount);
    expect(tester.takeException(), isNull);
  });

  testWidgets('request filters estimate results for every option', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final donor = repo.userById('USR-001')!;
    final others = repo.communityRequests
        .where((r) => r.requesterId != donor.id)
        .toList();
    int countWhere({RequestUrgency? urgency, RequestStatus? status}) => others
        .where(
          (r) =>
              (urgency == null || r.urgency == urgency) &&
              (status == null || r.status == status),
        )
        .length;

    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: RequestsPage(user: donor)),
      ),
    );
    await tester.pumpAndSettle();
    // The donor board counts below belong to Other requests; Your requests is
    // the default tab now.
    await tester.tap(find.text('Other requests'));
    await tester.pumpAndSettle();

    final urgencyField = find.byType(TabangChecklist<RequestUrgency>);
    final stateField = find.byType(TabangChecklist<RequestStatus>);
    Finder inField(Finder field, String text) =>
        find.descendant(of: field, matching: find.text(text));
    Finder inSheet(String text) =>
        find.descendant(of: find.byType(ListView), matching: find.text(text));
    // The checklist row (InkWell) that carries [label] in the open sheet.
    Finder sheetRow(String label) =>
        find.ancestor(of: inSheet(label), matching: find.byType(InkWell)).first;
    Finder countInRow(String label, int count) =>
        find.descendant(of: sheetRow(label), matching: find.text('$count'));
    bool ticked(String label) => find
        .descendant(
          of: sheetRow(label),
          matching: find.byIcon(Icons.check_rounded),
        )
        .evaluate()
        .isNotEmpty;
    // The board is the one SliverList inside the page's CustomScrollView; its
    // delegate's child count is the number of request cards listed.
    int listedCards() {
      final slivers = tester.widgetList<SliverList>(
        find.descendant(
          of: find.byType(RequestsPage),
          matching: find.byType(SliverList),
        ),
      );
      final board = slivers.firstWhere((list) {
        final delegate = list.delegate;
        return delegate is SliverChildBuilderDelegate &&
            (delegate.estimatedChildCount ?? 0) > 0;
      });
      return (board.delegate as SliverChildBuilderDelegate)
          .estimatedChildCount!;
    }

    // Nothing ticked means no filter: every other-requests card is listed and
    // both fields carry the same total.
    expect(others, isNotEmpty);
    expect(listedCards(), others.length);
    expect(inField(urgencyField, 'All urgencies'), findsOneWidget);
    expect(inField(urgencyField, '${others.length}'), findsOneWidget);
    expect(inField(stateField, 'Any state'), findsOneWidget);
    expect(inField(stateField, '${others.length}'), findsOneWidget);

    // Urgency checklist: each row estimates how many requests carry it.
    await tester.tap(inField(urgencyField, 'All urgencies'));
    await tester.pumpAndSettle();
    expect(find.text('Show by urgency'), findsOneWidget);
    expect(
      find.textContaining('Clear all selections to see every result'),
      findsOneWidget,
    );
    for (final urgency in RequestUrgency.values) {
      expect(
        countInRow(urgency.label, countWhere(urgency: urgency)),
        findsOneWidget,
        reason: '${urgency.label} count',
      );
      expect(ticked(urgency.label), isFalse, reason: urgency.label);
    }

    // Tick Critical: the board narrows straight away, the sheet stays open
    // for more ticks and every row keeps its own slice count (the checklist
    // ignores its own ticks while estimating).
    await tester.tap(inSheet(RequestUrgency.critical.label));
    await tester.pumpAndSettle();
    expect(ticked(RequestUrgency.critical.label), isTrue);
    expect(listedCards(), countWhere(urgency: RequestUrgency.critical));
    expect(find.text('Show by urgency'), findsOneWidget);
    for (final urgency in RequestUrgency.values) {
      expect(
        countInRow(urgency.label, countWhere(urgency: urgency)),
        findsOneWidget,
        reason: '${urgency.label} facet after ticking Critical',
      );
    }

    // Tick Urgent as well: a second box in the same visit.
    await tester.tap(inSheet(RequestUrgency.urgent.label));
    await tester.pumpAndSettle();
    expect(ticked(RequestUrgency.urgent.label), isTrue);
    const tickedUrgencies = {RequestUrgency.critical, RequestUrgency.urgent};
    final bothCount = others
        .where((r) => tickedUrgencies.contains(r.urgency))
        .length;
    expect(listedCards(), bothCount);
    await tester.tap(find.byKey(const ValueKey('checklistDone')));
    await tester.pumpAndSettle();

    // Closed: several ticks collapse to "first +N", with a tooltip naming them
    // all and the result count beside the summary.
    expect(find.text('Show by urgency'), findsNothing);
    final tickedInOrder = [
      for (final u in RequestUrgency.values)
        if (tickedUrgencies.contains(u)) u,
    ];
    final summary = '${tickedInOrder.first.label} +1';
    expect(inField(urgencyField, summary), findsOneWidget);
    expect(inField(urgencyField, '$bothCount'), findsOneWidget);
    expect(
      find.byTooltip(tickedInOrder.map((u) => u.label).join(', ')),
      findsOneWidget,
    );

    // State checklist opened over the ticked urgencies: each state counts only
    // within them.
    await tester.tap(inField(stateField, 'Any state'));
    await tester.pumpAndSettle();
    expect(find.text('Show by state'), findsOneWidget);
    for (final status in RequestStatus.values) {
      expect(
        countInRow(
          status.label,
          others
              .where(
                (r) =>
                    r.status == status && tickedUrgencies.contains(r.urgency),
              )
              .length,
        ),
        findsOneWidget,
        reason: '${status.label} facet within the ticked urgencies',
      );
    }

    // Ticking a state inside the narrowed board narrows the list further.
    final openInBoth = others
        .where(
          (r) =>
              r.status == RequestStatus.open &&
              tickedUrgencies.contains(r.urgency),
        )
        .length;
    expect(openInBoth, greaterThan(0));
    await tester.tap(inSheet(RequestStatus.open.label));
    await tester.pumpAndSettle();
    expect(ticked(RequestStatus.open.label), isTrue);
    expect(listedCards(), openInBoth);

    // "Show all" clears the state ticks only: the urgency ticks stay, so the
    // board returns to Critical + Urgent.
    await tester.tap(find.byKey(const ValueKey('checklistShowAll')));
    await tester.pumpAndSettle();
    expect(ticked(RequestStatus.open.label), isFalse);
    expect(listedCards(), bothCount);
    await tester.tap(find.byKey(const ValueKey('checklistDone')));
    await tester.pumpAndSettle();
    expect(inField(stateField, 'Any state'), findsOneWidget);
    expect(inField(stateField, '$bothCount'), findsOneWidget);
    expect(inField(urgencyField, summary), findsOneWidget);

    // "Show all" on the urgency checklist restores the whole board.
    await tester.tap(inField(urgencyField, summary));
    await tester.pumpAndSettle();
    expect(ticked(RequestUrgency.critical.label), isTrue);
    expect(ticked(RequestUrgency.urgent.label), isTrue);
    await tester.tap(find.byKey(const ValueKey('checklistShowAll')));
    await tester.pumpAndSettle();
    expect(ticked(RequestUrgency.critical.label), isFalse);
    expect(ticked(RequestUrgency.urgent.label), isFalse);
    expect(listedCards(), others.length);
    await tester.tap(find.byKey(const ValueKey('checklistDone')));
    await tester.pumpAndSettle();
    expect(inField(urgencyField, 'All urgencies'), findsOneWidget);
    expect(inField(urgencyField, '${others.length}'), findsOneWidget);
    expect(inField(stateField, '${others.length}'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('inventory tabs each carry filters', (tester) async {
    tester.view.physicalSize = const Size(1280, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final staff = repo.userById('USR-010')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: InventoryManagementPage(currentUser: staff)),
      ),
    );
    await tester.pumpAndSettle();

    // Every Inventory tab leads with a search field and checklist filters.
    Finder checklist<T>() => find.byType(TabangChecklist<T>);
    expect(find.byKey(const ValueKey('inventoryUnitsSearch')), findsOneWidget);
    // Units tab: blood type + status.
    expect(checklist<BloodType>(), findsOneWidget);
    expect(checklist<UnitStatus>(), findsOneWidget);
    expect(find.text('Blood type'), findsOneWidget);
    expect(find.text('Status'), findsOneWidget);

    await tester.tap(find.text('Requests'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('inventoryRequestsSearch')),
      findsOneWidget,
    );
    expect(checklist<BloodType>(), findsOneWidget);
    expect(checklist<RequestUrgency>(), findsOneWidget);
    expect(checklist<RequestStatus>(), findsOneWidget);
    expect(find.text('Urgency'), findsOneWidget);
    expect(find.text('All urgencies'), findsOneWidget);
    expect(find.text('Status'), findsOneWidget);
    expect(find.text('All statuses'), findsOneWidget);

    // Ticking Critical in the urgency checklist narrows the list to critical
    // requests, and the checklist sheet closes with Done without changing tab.
    final totalRequests = repo.staffRequestQueue.length;
    final criticalCount = repo.staffRequestQueue
        .where((r) => r.urgency == RequestUrgency.critical)
        .length;
    expect(criticalCount, lessThan(totalRequests));
    final urgencyField = checklist<RequestUrgency>();
    await tester.tap(
      find.descendant(of: urgencyField, matching: find.text('All urgencies')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Show by urgency'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(ListView),
        matching: find.text(RequestUrgency.critical.label),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('checklistDone')));
    await tester.pumpAndSettle();
    expect(find.text('All urgencies'), findsNothing);
    expect(
      find.descendant(of: urgencyField, matching: find.text('Critical')),
      findsOneWidget,
    );
    expect(find.byType(RequestListCard), findsNWidgets(criticalCount));
    // While anything is active a Clear filters action sits beside the search.
    expect(find.byKey(const ValueKey('inventoryClearFilters')), findsOneWidget);
    expect(find.text('Requests'), findsWidgets);

    await tester.tap(find.text('Booked slots'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inventorySlotsSearch')), findsOneWidget);
    expect(find.text('Slot state'), findsOneWidget);
    expect(find.text('All slots'), findsOneWidget);

    await tester.tap(find.text('Removed units'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('inventoryRemovedSearch')),
      findsOneWidget,
    );
    expect(find.text('Ledger state'), findsOneWidget);
    expect(find.text('All records'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('every filter carries a result estimate', (tester) async {
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // The dropdown and checklist are generic, so match every instantiation
    // and check the shared count callback rather than one concrete type.
    void expectCounts() {
      final dropdowns = tester
          .widgetList(find.byWidgetPredicate((w) => w is TabangDropdown))
          .toList();
      final checklists = tester
          .widgetList(find.byWidgetPredicate((w) => w is TabangChecklist))
          .toList();
      expect(dropdowns.length + checklists.length, greaterThan(0));
      for (final dropdown in dropdowns) {
        expect((dropdown as dynamic).countFor, isNotNull);
      }
      for (final checklist in checklists) {
        expect((checklist as dynamic).countFor, isNotNull);
        expect((checklist as dynamic).resultCount, isNotNull);
      }
    }

    final staff = repo.userById('USR-010')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: InventoryManagementPage(currentUser: staff)),
      ),
    );
    await tester.pumpAndSettle();
    expectCounts(); // Blood units: type + status.

    await tester.tap(find.text('Requests'));
    await tester.pumpAndSettle();
    expectCounts(); // Requests: type + urgency + status.

    await tester.tap(find.text('Booked slots'));
    await tester.pumpAndSettle();
    expectCounts(); // Booked slots: type + slot state.

    await tester.tap(find.text('Removed units'));
    await tester.pumpAndSettle();
    expectCounts(); // Removed units: ledger state.

    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: UserManagementPage(currentUser: staff)),
      ),
    );
    await tester.pumpAndSettle();
    expectCounts(); // Users: status + role.

    final donor = repo.userById('USR-001')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: BloodBankPage(user: donor)),
      ),
    );
    await tester.pumpAndSettle();
    expectCounts(); // Blood Bank: type + recipient + component + status.
    expect(tester.takeException(), isNull);
  });

  testWidgets('blood-bank unit divider stays visible on hover', (tester) async {
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final donor = repo.userById('USR-001')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: BloodBankPage(user: donor)),
      ),
    );
    await tester.pumpAndSettle();

    final unit = repo.units.first;
    final card = find.byKey(ValueKey('unitCard-${unit.barcode}'));
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();

    final divider = find.descendant(of: card, matching: find.byType(Divider));
    expect(divider, findsOneWidget);
    Color? dividerColor() => tester.widget<Divider>(divider).color;
    final resting = dividerColor();

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(card));
    await tester.pumpAndSettle();

    // The wash lightens the card, so the footer rule must darken with it
    // instead of blending into the highlighted surface.
    expect(dividerColor(), isNot(resting));
    expect(dividerColor(), TabangColors.lightTextMuted.withValues(alpha: 0.32));
    expect(tester.takeException(), isNull);
  });

  testWidgets('booked slots can be filtered to fulfilled and reopened', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final staff = repo.userById('USR-010')!;
    final target = repo.scheduledRequests.firstWhere(
      (r) => r.canBeFulfilled,
      orElse: () => throw StateError('no fulfillable seeded slot'),
    );
    expect(repo.markRequestFulfilled(target.id, actorId: staff.id), isTrue);

    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: InventoryManagementPage(currentUser: staff)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Booked slots'));
    await tester.pumpAndSettle();

    // Slot state is a checklist: tick Fulfilled, close the sheet with Done.
    await tester.tap(find.text('All slots'));
    await tester.pumpAndSettle();
    expect(find.text('Show by slot state'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(ListView),
        matching: find.text('Fulfilled'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('checklistDone')));
    await tester.pumpAndSettle();

    expect(find.text('Reopen (undo fulfilled)'), findsWidgets);
    final reopen = find.text('Reopen (undo fulfilled)').first;
    await tester.ensureVisible(reopen);
    await tester.pumpAndSettle();
    await tester.tap(reopen);
    await tester.pumpAndSettle();

    expect(
      repo.requests.firstWhere((r) => r.id == target.id).status,
      isNot(RequestStatus.fulfilled),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a confirmed slot with no donor yet still offers an action', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final staff = repo.userById('USR-010')!;
    // A donor-network request that is open (no donor chosen) still needs an
    // action on its booked-slot card, not a dead "Slot confirmed" pill.
    final open = repo.scheduledRequests.firstWhere(
      (r) => r.status == RequestStatus.open && !r.canBeFulfilled,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: InventoryManagementPage(currentUser: staff)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Booked slots'));
    await tester.pumpAndSettle();

    expect(find.text('Slot confirmed'), findsWidgets);
    expect(find.text('Awaiting donor'), findsWidgets);
    expect(open.canBeFulfilled, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('each role in the permissions card is its own dropdown', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final admin = repo.userById('USR-011')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: AdminOverviewPage(user: admin)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Roles & permissions'), findsOneWidget);
    expect(find.text('Voluntary Donor'), findsWidgets);
    expect(find.text('Recipient / Patient Representative'), findsWidgets);
    // The signed-in role starts open; the others start collapsed so the card
    // stays scannable.
    expect(
      find.text('Appear in the donor directory while available'),
      findsNothing,
    );

    // Permissions follow the day-to-day actions and reports.
    await tester.ensureVisible(find.text('Voluntary Donor').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Voluntary Donor').first);
    await tester.pumpAndSettle();
    expect(
      find.text('Appear in the donor directory while available'),
      findsOneWidget,
    );
    expect(find.text('Recipient / Patient Representative'), findsWidgets);
    expect(
      find.text('Create and manage all accounts, including staff'),
      findsOneWidget,
    );

    // It is a dropdown: a second tap closes only that role again.
    await tester.tap(find.text('Voluntary Donor').first);
    await tester.pumpAndSettle();
    expect(
      find.text('Appear in the donor directory while available'),
      findsNothing,
    );
    expect(
      find.text('Create and manage all accounts, including staff'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('avatar picker keeps staff and community sets apart', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    bool showsAsset(String asset) => tester
        .widgetList<Image>(find.byType(Image))
        .map(
          (image) => image.image is ResizeImage
              ? (image.image as ResizeImage).imageProvider
              : image.image,
        )
        .any(
          (provider) => provider is AssetImage && provider.assetName == asset,
        );

    final staff = repo.userById('USR-010')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: ProfilePage(user: staff)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Change avatar'));
    await tester.pumpAndSettle();
    expect(find.text('Upload photo'), findsOneWidget);
    expect(showsAsset('assets/images/avatars/avatar_037.png'), isTrue);
    expect(showsAsset('assets/images/avatars/avatar_001.png'), isFalse);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    final donor = repo.userById('USR-001')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: ProfilePage(user: donor)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Change avatar'));
    await tester.pumpAndSettle();
    expect(showsAsset('assets/images/avatars/avatar_001.png'), isTrue);
    expect(showsAsset('assets/images/avatars/avatar_037.png'), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('chapter mark ships the bundled Red Cross emblem', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: const Scaffold(body: Center(child: ChapterMark(size: 48))),
      ),
    );
    await tester.pump();

    final image = tester.widget<Image>(find.byType(Image));
    expect(image.image, isA<AssetImage>());
    expect(
      (image.image as AssetImage).assetName,
      'assets/branding/prc_logo.png',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('readiness score shows targets and explains them on demand', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: const Scaffold(body: AdminOverviewPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('READINESS SCORE'), findsOneWidget);
    expect(find.text('of 100% max'), findsOneWidget);
    // The old "Live"/"Simulated data" chips were removed as noise.
    expect(find.text('Live'), findsNothing);
    expect(find.text('SIMULATED DATA'), findsNothing);

    // Every bar names the count against its target instead of a bare
    // percentage, and the KPI footnotes repeat the same denominator.
    expect(find.textContaining('of 32 units'), findsWidgets);
    expect(find.textContaining('of 20 donors'), findsWidgets);
    expect(find.textContaining('of 60 target'), findsWidgets);

    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();

    expect(find.text('How the readiness score works'), findsOneWidget);
    expect(
      find.textContaining('planning target set by this chapter'),
      findsOneWidget,
    );
    expect(find.textContaining('30% of score'), findsOneWidget);
    expect(find.textContaining('Target: 0 open requests'), findsOneWidget);
    // The viewer here has no admin account, so targets stay read-only.
    expect(find.text('Set targets'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('only an admin can set the readiness targets', (tester) async {
    tester.view.physicalSize = const Size(1280, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final admin = repo.userById('USR-011')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: AdminOverviewPage(user: admin)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Set targets'));
    await tester.pumpAndSettle();
    expect(find.text('Set readiness targets'), findsOneWidget);

    final fields = find.byType(TextFormField);
    expect(fields, findsNWidgets(4));

    // The dialog edits denominators, not the score itself.
    await tester.enterText(fields.at(0), '40');
    await tester.enterText(fields.at(1), '25');
    await tester.enterText(fields.at(2), '10');
    await tester.enterText(fields.at(3), '80');
    await tester.tap(find.text('Save targets'));
    await tester.pumpAndSettle();

    expect(repo.readinessTargets.unitTarget, 40);
    expect(repo.readinessTargets.donorTarget, 25);
    expect(repo.readinessTargets.requestPressureCap, 10);
    expect(repo.readinessTargets.communityTarget, 80);
    expect(find.textContaining('of 40 units'), findsWidgets);
    expect(find.textContaining('of 25 donors'), findsWidgets);
    expect(find.textContaining('of 80 target'), findsWidgets);
    expect(
      repo.activityLog.any(
        (event) =>
            event.kind == ActivityKind.readinessTargets &&
            event.summary.contains('Updated readiness targets'),
      ),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('overview lists recent transfusions and account changes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: const Scaffold(body: AdminOverviewPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Recent transfusions & account changes'), findsOneWidget);
    expect(
      find.textContaining('Recorded a packed RBC donation'),
      findsOneWidget,
    );
    expect(find.textContaining('Changed their profile photo'), findsOneWidget);

    await tester.ensureVisible(find.text('View all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View all'));
    await tester.pumpAndSettle();

    expect(find.text('Chapter activity'), findsOneWidget);
    await tester.tap(find.text('Transfusions'));
    await tester.pumpAndSettle();
    // The Overview card stays behind the dialog, so the filter is checked
    // inside the dialog itself.
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining('Changed their profile photo'),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping anywhere on a community map request card opens it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1300, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    var opened = 0;
    String? openedId;
    final donor = repo.userById('USR-001')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(
          body: FindDonorPage(
            user: donor,
            onOpenRequests: (id) {
              opened++;
              openedId = id;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final panelTab = find
        .descendant(
          of: find.byType(SegmentedButton<int>),
          matching: find.text('Requests'),
        )
        .first;
    await tester.ensureVisible(panelTab);
    await tester.pumpAndSettle();
    await tester.tap(panelTab);
    await tester.pumpAndSettle();

    final cardFinder = find.byType(RequestListCard).first;
    await tester.ensureVisible(cardFinder);
    await tester.pumpAndSettle();
    final card = tester.widget<RequestListCard>(cardFinder);
    final surface = find.descendant(
      of: cardFinder,
      matching: find.byType(SurfaceCard),
    );
    expect(tester.widget<SurfaceCard>(surface).onTap, isNotNull);

    // Tap the header area (avatar and name), not the trailing action button.
    final rect = tester.getRect(cardFinder);
    await tester.tapAt(rect.topLeft + const Offset(60, 36));
    await tester.pumpAndSettle();
    expect(opened, 1);
    expect(openedId, card.request.id);
    expect(tester.takeException(), isNull);
  });

  testWidgets('request and donor cards match in width and height', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(620, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final donor = repo.userById('USR-001')!;
    final request = repo.requests.firstWhere(
      (r) => r.patientAlias == 'Patient 205',
    );
    ButtonStyle actionStyle() => TextButton.styleFrom(
      minimumSize: const Size(0, 30),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    // Short facts so the test font, which is wider than Roboto, keeps the
    // facts row on one line like a seeded donor card.
    final shortRequest = BloodRequest(
      id: 'REQ-PARITY',
      requesterId: request.requesterId,
      patientAlias: request.patientAlias,
      bloodType: request.bloodType,
      component: request.component,
      unitsNeeded: request.unitsNeeded,
      hospital: 'PRC',
      barangay: 'Zone 2',
      urgency: RequestUrgency.critical,
      createdAt: request.createdAt,
      status: RequestStatus.open,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(
          body: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(TabangSpace.lg),
              child: Column(
                children: [
                  DonorListCard(
                    key: const ValueKey('parityDonor'),
                    donor: donor,
                    eligibility: EligibilityEngine.evaluate(donor),
                    commitmentId: 'REQ-003',
                    onTap: () {},
                    onTapHint: 'Open record',
                    actions: [
                      TextButton.icon(
                        onPressed: () {},
                        style: actionStyle(),
                        icon: const Icon(Icons.assignment_outlined, size: 17),
                        label: const Text(
                          'Requests',
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () {},
                        style: actionStyle(),
                        icon: const Icon(Icons.forum_outlined, size: 17),
                        label: const Text(
                          'Message',
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: TabangSpace.md),
                  RequestListCard(
                    key: const ValueKey('parityRequest'),
                    request: shortRequest,
                    requester: repo.userById(request.requesterId),
                    onTap: () {},
                    onTapHint: 'Open in Requests',
                    actions: [
                      TextButton.icon(
                        onPressed: () {},
                        style: actionStyle(),
                        icon: const Icon(Icons.assignment_outlined, size: 17),
                        label: const Text(
                          'Open in Requests',
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final donorRect = tester.getRect(find.byKey(const ValueKey('parityDonor')));
    final requestRect = tester.getRect(
      find.byKey(const ValueKey('parityRequest')),
    );
    expect(requestRect.width, donorRect.width);
    // The two cards carry different facts, so their rows are equal only when
    // each status pill stays on one line. The test font is much wider than
    // Roboto, which makes the donor's "Coordinating · REQ-003" pill scale
    // down (compact) while the request shows two full pills; allow the few
    // pixels that difference costs under test glyphs.
    expect(requestRect.height, closeTo(donorRect.height, 4));
    for (final key in ['parityDonor', 'parityRequest']) {
      final card = find.byKey(ValueKey(key));
      final photo = find.descendant(
        of: card,
        matching: find.byType(TabangPhoto),
      );
      expect(tester.getSize(photo), const Size(42, 42));
    }
    expect(tester.takeException(), isNull);
  });
}
