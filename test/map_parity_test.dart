import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabang/core/digos_geodata.dart';
import 'package:tabang/core/models.dart';
import 'package:tabang/core/repository.dart';
import 'package:tabang/screens/admin/operations_map_page.dart';
import 'package:tabang/screens/donor/blood_bank_page.dart';
import 'package:tabang/screens/donor/find_donor_page.dart';
import 'package:tabang/theme.dart';
import 'package:tabang/widgets/card_actions.dart';
import 'package:tabang/widgets/common.dart';
import 'package:tabang/widgets/digos_map_pane.dart';
import 'package:tabang/widgets/digos_vector_map.dart';
import 'package:tabang/widgets/donor_list_card.dart';
import 'package:tabang/widgets/request_list_card.dart';

import 'support/roboto.dart';

void main() {
  final repo = TabangRepository.instance;
  setUpAll(loadMaterialTestFont);
  test('every boundary resolves to one of the 26 directory areas', () {
    expect(
      DigosGeoData.buildBarangays().map(
        (f) => DigosBarangays.canonical(f.name),
      ),
      unorderedEquals(DigosBarangays.all),
    );
  });
  setUp(() {
    repo.resetForTesting();
    final tiles = DigosVectorMap.tilesEnabled;
    DigosVectorMap.tilesEnabled = false;
    addTearDown(() => DigosVectorMap.tilesEnabled = tiles);
  });
  Future<void> show(
    WidgetTester tester,
    Widget page, {
    bool dark = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 1360);
    addTearDown(tester.view.reset);
    final theme = dark ? TabangTheme.dark : TabangTheme.light;
    // The button themes set their own text styles, independent of textTheme.
    // Give those styles the same real Material font rather than test Ahem.
    ButtonStyle withRoboto(ButtonStyle style) => style.copyWith(
      textStyle: WidgetStatePropertyAll(
        style.textStyle!.resolve({})!.copyWith(fontFamily: 'Roboto'),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: theme.copyWith(
          textButtonTheme: TextButtonThemeData(
            style: withRoboto(theme.textButtonTheme.style!),
          ),
          filledButtonTheme: FilledButtonThemeData(
            style: withRoboto(theme.filledButtonTheme.style!),
          ),
        ),
        home: Scaffold(body: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder chip(BloodType? type) =>
      find.byKey(ValueKey('mapTypeChip-${type?.name ?? 'all'}'));
  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  void checkSpacing(
    WidgetTester tester,
    Finder card,
    String left,
    String right,
  ) {
    final a = tester.getRect(
      find.descendant(of: card, matching: find.text(left)).first,
    );
    final b = tester.getRect(
      find.descendant(of: card, matching: find.text(right)).first,
    );
    expect(b.left - a.right, greaterThan(24));
    expect(a.center.dy, closeTo(b.center.dy, 2));
    expect(b.height, lessThan(26));
  }

  for (final shared in [true, false]) {
    testWidgets(
      'community tap opens private donor details, shared area: $shared',
      (tester) async {
        final viewer = repo.findDonors().first;
        final target = repo.findDonors().firstWhere((d) => d.id != viewer.id);
        repo.updateUser(target.copyWith(shareBarangay: shared));
        await show(tester, FindDonorPage(user: viewer, onOpenRequests: (_) {}));
        DigosMapPane pane() =>
            tester.widget<DigosMapPane>(find.byType(DigosMapPane));
        final title = find.text(target.mapHandle);
        expect(pane().selectedBarangay, isNull);
        await tap(tester, title.first);
        final dialog = find.byKey(const ValueKey('communityDonorDetails'));
        Finder detail(String label) =>
            find.descendant(of: dialog, matching: find.text(label));
        expect(detail(target.mapHandle), findsOneWidget);
        final privacy = find.descendant(
          of: find.byType(TabangNote),
          matching: find.textContaining(
            'Names stay hidden until both people agree',
          ),
        );
        expect(privacy, findsOneWidget);
        expect(
          detail('Blood type: ${target.bloodType!.label}'),
          findsOneWidget,
        );
        expect(
          detail(shared ? 'Barangay: ${target.barangay}' : 'Barangay hidden'),
          findsOneWidget,
        );
        for (final private in [
          target.firstName,
          target.lastName,
          target.alias,
          target.phone,
          target.email,
        ]) {
          if (private.isNotEmpty) {
            expect(
              find.descendant(
                of: dialog,
                matching: find.textContaining(private),
              ),
              findsNothing,
            );
          }
        }
        expect(detail('Show on map'), shared ? findsOneWidget : findsNothing);
        expect(pane().selectedBarangay, isNull);
        if (shared) {
          await tap(tester, detail('Show on map'));
          expect(pane().selectedBarangay, target.barangay);
        } else {
          await tap(tester, detail('Message'));
          expect(find.text('Message ${target.mapHandle}'), findsOneWidget);
          expect(privacy, findsOneWidget);
          await tap(tester, find.text('Cancel'));
          expect(pane().selectedBarangay, isNull);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final staff in [false, true]) {
    final portal = staff ? 'staff' : 'community';
    testWidgets(
      '$portal filters keep alternatives, polygons and lists consistent',
      (tester) async {
        final viewer = staff
            ? repo.userById('USR-010')!
            : repo.findDonors().first;
        await show(
          tester,
          staff
              ? OperationsMapPage(
                  user: viewer,
                  onOpenMessages: (_) {},
                  onOpenRequests: (_) {},
                )
              : FindDonorPage(user: viewer, onOpenRequests: (_) {}),
          dark: staff,
        );
        final prefix = staff ? 'operationsHeat' : 'findDonorHeat';
        DigosMapPane pane() =>
            tester.widget<DigosMapPane>(find.byType(DigosMapPane));
        await tap(tester, find.byKey(ValueKey('${prefix}Requests')));
        final requests = staff
            ? repo.staffRequestQueue.where((r) => r.canBeRejected)
            : repo.communityRequests;
        final types = requests.map((r) => r.bloodType).toSet();
        expect(types.length, greaterThan(1));
        Color? chipFill(BloodType type) =>
            (tester
                        .widget<Container>(
                          find
                              .descendant(
                                of: chip(type),
                                matching: find.byType(Container),
                              )
                              .first,
                        )
                        .decoration!
                    as BoxDecoration)
                .color;
        final alternativeColor = chipFill(types.last);
        await tap(tester, chip(types.first));
        expect(chipFill(types.last), alternativeColor);
        await tap(tester, chip(types.last));
        final expected = requests.where((r) => r.bloodType == types.last);
        expect(
          pane().requestCounts!.values.fold<int>(0, (a, b) => a + b),
          expected.length,
        );
        final cards = tester.widgetList<RequestListCard>(
          find.byType(RequestListCard),
        );
        expect(cards, isNotEmpty);
        expect(
          cards.every(
            (card) =>
                expected.contains(card.request) &&
                card.showPatientName == staff,
          ),
          isTrue,
        );
        await tap(tester, find.byKey(ValueKey('${prefix}Donors')));
        final donors = repo.findDonors().where((d) => d.id != viewer.id);
        final type = donors.first.bloodType!;
        await tap(tester, chip(type));
        final counts = <String, int>{};
        for (final donor in donors.where((d) => d.bloodType == type)) {
          counts.update(donor.barangay, (n) => n + 1, ifAbsent: () => 1);
        }
        expect(pane().donorCounts, counts);
        expect(pane().heatFilterLabel, type.label);
        expect(pane().requestCounts, isNull);
        final layer = tester.widget<PolygonLayer>(
          find.byWidgetPredicate((w) => w is PolygonLayer),
        );
        final active = layer.polygons.where((p) => (p.color?.a ?? 0) > 0);
        expect(active.length, counts.length);
        expect(active.every((p) => p.borderStrokeWidth >= 2), isTrue);
        final here = counts.keys.first;
        pane().onSelectBarangay(here);
        await tester.pumpAndSettle();
        expect(pane().selectedSummary, startsWith('${counts[here]} donor'));
        final visible = tester.widgetList<DonorListCard>(
          find.byType(DonorListCard),
        );
        expect(visible, isNotEmpty);
        expect(
          visible.every(
            (c) =>
                c.donor.bloodType == type &&
                c.donor.barangay == here &&
                c.donor.id != viewer.id,
          ),
          isTrue,
        );
        checkSpacing(
          tester,
          find.byType(DonorListCard).first,
          staff ? 'Record' : 'Requests',
          'Message',
        );
        pane().onSelectBarangay(here);
        await tester.pumpAndSettle();
        expect(pane().selectedBarangay, isNull);
        await tap(tester, chip(null));
        expect(pane().heatFilterLabel, isNull);
        expect(
          pane().donorCounts.values.fold<int>(0, (a, b) => a + b),
          donors.length,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'map review labels stay intact with a separate visible hand-off',
    (tester) async {
      final staff = repo.userById('USR-010')!;
      String? opened;
      await show(
        tester,
        OperationsMapPage(user: staff, onOpenRequests: (id) => opened = id),
      );
      for (final label in ['Awaiting donor', 'Mark fulfilled']) {
        final r = repo.staffRequestQueue.firstWhere(
          (r) =>
              r.canBeRejected &&
              !r.isAwaitingReview &&
              r.canBeFulfilled == (label == 'Mark fulfilled'),
        );
        await tester.enterText(find.byType(TextField).first, r.id);
        await tester.pumpAndSettle();
        final card = find.byType(RequestListCard).first;
        checkSpacing(tester, card, 'Reject', label);
        final arrow = find.byKey(ValueKey('operationsOpenRequest-${r.id}'));
        expect(tester.getSize(arrow).width, greaterThanOrEqualTo(36));
        expect(
          tester.getRect(arrow).bottom,
          lessThan(tester.getRect(find.text(label)).top),
        );
        await tap(tester, arrow);
        expect(opened, r.id);
      }
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('request actions share the footer and separate on phones', (
    tester,
  ) async {
    final staff = repo.userById('USR-010')!;
    await show(tester, OperationsMapPage(user: staff));
    final request = repo.staffRequestQueue.firstWhere(
      (r) => r.canBeRejected && !r.canBeFulfilled && !r.isAwaitingReview,
    );
    await tester.enterText(find.byType(TextField).first, request.id);
    await tester.pumpAndSettle();
    await tap(tester, find.byType(RequestListCard).first);
    final dialog = find.byType(AlertDialog);
    Finder button(String label) => find.descendant(
      of: dialog,
      matching: find.widgetWithText(TextButton, label),
    );
    Rect rect(String label) => tester.getRect(button(label));
    final details = rect('Requester details');
    final close = rect('Close');
    final reject = rect('Reject');
    expect(close.center.dy, closeTo(reject.center.dy, 1));
    expect(close.center.dy, closeTo(details.center.dy, 1));
    expect(close.left - details.right, greaterThan(24));
    expect(reject.left - close.right, greaterThan(24));
    tester.view.physicalSize = const Size(360, 640);
    await tester.pumpAndSettle();
    expect(rect('Requester details').bottom, lessThan(rect('Close').top));
    expect(rect('Reject').left - rect('Close').right, greaterThan(24));
    await tester.tap(button('Close'));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Blood bank filter guidance is ordinary text, not a status', (
    tester,
  ) async {
    await show(
      tester,
      BloodBankPage(user: repo.userById('USR-001')!),
      dark: true,
    );
    await tap(
      tester,
      find.byWidgetPredicate(
        (w) => w is HelpTip && w.title == 'Blood bank filters',
      ),
    );
    final dialog = find.byType(Dialog);
    expect(
      find.descendant(
        of: dialog,
        matching: find.textContaining('units of either type'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.byType(StatusPill)),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('unit selection and reservation sit at opposite ends', (
    tester,
  ) async {
    await show(tester, BloodBankPage(user: repo.userById('USR-001')!));
    final footer = find.ancestor(
      of: find.text('Reserve').first,
      matching: find.byType(SpacedCardActions),
    );
    checkSpacing(tester, footer, 'Select', 'Reserve');
  });
}
