import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabang/core/models.dart';
import 'package:tabang/core/repository.dart';
import 'package:tabang/screens/admin/admin_shell.dart';
import 'package:tabang/screens/admin/inventory_management.dart';
import 'package:tabang/screens/donor/discover_page.dart';
import 'package:tabang/screens/donor/donor_hub_page.dart';
import 'package:tabang/screens/donor/requests_page.dart';
import 'package:tabang/theme.dart';
import 'package:tabang/widgets/request_list_card.dart';

/// Regression coverage for the Round 21 harmony pass:
///  * the unified Your requests / Other requests / Drives strip,
///  * the non-donor Drives view with its donor-registration invitation,
///  * the single-row scrollable Home category chips,
///  * the roomier Book a slot / Learn more pair,
///  * Overview request rows landing on the matching Inventory request,
///  * the Operations hairline showing in both rail states,
///  * the reorganised Donor Hub instructions and their donor-side page.
void main() {
  final repo = TabangRepository.instance;
  setUp(repo.resetForTesting);

  void size(WidgetTester tester, Size value) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = value;
    addTearDown(tester.view.reset);
  }

  Future<void> startPastIntro(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      final start = find.text('Start exploring');
      if (start.evaluate().isNotEmpty) {
        await tester.tap(start.last);
        await tester.pumpAndSettle();
        continue;
      }
      final gotIt = find.byKey(const ValueKey('tabTipGotIt'));
      if (gotIt.evaluate().isNotEmpty) {
        await tester.tap(gotIt.last);
        await tester.pumpAndSettle();
        continue;
      }
      break;
    }
    await tester.pumpAndSettle();
  }

  Widget requestsHarness(AppUser user, {VoidCallback? onOpenDonorHub}) =>
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(
          body: RequestsPage(user: user, onOpenDonorHub: onOpenDonorHub),
        ),
      );

  Finder segmentedStrip() => find.byWidgetPredicate(
    (w) => w is SegmentedButton && w.segments.length == 3,
  );

  group('Requests tabs', () {
    for (final entry in const [
      ('USR-038', 'community'),
      ('USR-009', 'recipient'),
    ]) {
      testWidgets(
        '${entry.$2} account sees Drives with a donor invitation, not Join',
        (tester) async {
          size(tester, const Size(360, 800));
          final user = repo.userById(entry.$1)!;
          expect(user.role.canRegisterAsDonor, isTrue);
          var hubOpened = 0;
          await tester.pumpWidget(
            requestsHarness(user, onOpenDonorHub: () => hubOpened++),
          );
          await tester.pumpAndSettle();

          expect(find.text('Your requests'), findsOneWidget);
          expect(find.text('Other requests'), findsOneWidget);
          expect(find.text('Drives'), findsOneWidget);
          expect(find.text('Donate'), findsNothing);
          // The three segments fill the width instead of hugging their text.
          final strip = segmentedStrip();
          expect(strip, findsOneWidget);
          expect(
            tester.getRect(strip).width,
            greaterThanOrEqualTo(320),
            reason: '360 px phone minus the page gutters',
          );
          expect(tester.takeException(), isNull);

          await tester.tap(find.text('Drives'));
          await tester.pumpAndSettle();

          expect(
            find.byKey(const ValueKey('drivesRegisterPrompt')),
            findsOneWidget,
          );
          expect(find.text('Want to join a blood drive?'), findsOneWidget);
          expect(find.text('Not eligible yet'), findsOneWidget);
          expect(find.text('Blood drives in Digos City'), findsOneWidget);
          expect(tester.takeException(), isNull);

          final register = find.byKey(const ValueKey('drivesRegisterButton'));
          await tester.ensureVisible(register);
          await tester.pumpAndSettle();
          await tester.tap(register);
          expect(hubOpened, 1);

          // Drive cards stay visible as a schedule, but they invite the donor
          // registration instead of offering Join.
          final drive = repo.drives.firstWhere((d) => d.status != 'Completed');
          final prompt = find.byKey(ValueKey('driveDonorPrompt-${drive.id}'));
          await tester.scrollUntilVisible(
            prompt,
            240,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(prompt, findsOneWidget);
          expect(find.text('Join this drive'), findsNothing);
          expect(find.textContaining('On the list'), findsNothing);
          await tester.tap(prompt);
          expect(hubOpened, 2);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('donor keeps all three tabs and can join a drive', (
      tester,
    ) async {
      size(tester, const Size(360, 800));
      final donor = repo.userById('USR-001')!;
      await tester.pumpWidget(requestsHarness(donor, onOpenDonorHub: () {}));
      await tester.pumpAndSettle();

      expect(find.text('Your requests'), findsOneWidget);
      expect(find.text('Other requests'), findsOneWidget);
      expect(find.text('Drives'), findsOneWidget);
      expect(find.text('Donate'), findsNothing);
      expect(segmentedStrip(), findsOneWidget);

      await tester.tap(find.text('Drives'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('drivesRegisterPrompt')), findsNothing);
      expect(find.text('Blood drives you can join'), findsOneWidget);
      expect(find.text('Register as a donor to join'), findsNothing);
      expect(find.text('Join this drive'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group('Home polish', () {
    testWidgets('category chips stay on one scrollable row on a phone', (
      tester,
    ) async {
      size(tester, const Size(360, 800));
      final user = repo.userById('USR-001')!;
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: DiscoverPage(user: user)),
        ),
      );
      await tester.pumpAndSettle();

      final strip = find.byKey(const ValueKey('discoverCategoryStrip'));
      expect(strip, findsOneWidget);
      final stripRect = tester.getRect(strip);
      expect(stripRect.height, lessThan(56));
      final labels = ContentCategory.values.map((c) => c.label).toList();
      final tops = <double>[];
      for (final label in labels) {
        final chip = find.descendant(of: strip, matching: find.text(label));
        expect(chip, findsOneWidget, reason: label);
        tops.add(tester.getRect(chip).top);
      }
      for (final top in tops) {
        expect(top, closeTo(tops.first, 1));
      }

      // The overflowing chips scroll sideways instead of wrapping.
      final stories = find.descendant(
        of: strip,
        matching: find.text('Stories'),
      );
      final stripScroll = tester
          .state<ScrollableState>(
            find.descendant(of: strip, matching: find.byType(Scrollable)),
          )
          .position;
      expect(stripScroll.maxScrollExtent, greaterThan(0));
      await tester.drag(strip, const Offset(-900, 0));
      await tester.pumpAndSettle();
      expect(stripScroll.pixels, greaterThan(0));
      expect(tester.getRect(stories).right, lessThanOrEqualTo(360));
      expect(tester.getRect(stories).top, closeTo(tops.first, 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Book a slot and Learn more share a row with a clear gap', (
      tester,
    ) async {
      size(tester, const Size(360, 900));
      final user = repo.userById('USR-001')!;
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: DiscoverPage(user: user)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Learn more'));
      await tester.pumpAndSettle();
      final book = find.ancestor(
        of: find.text('Book a slot'),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      );
      final learn = find.ancestor(
        of: find.text('Learn more'),
        matching: find.byWidgetPredicate((w) => w is OutlinedButton),
      );
      expect(book, findsOneWidget);
      expect(learn, findsOneWidget);
      final bookRect = tester.getRect(book);
      final learnRect = tester.getRect(learn);
      expect(learnRect.left - bookRect.right, closeTo(TabangSpace.lg, 0.6));
      expect(bookRect.width, closeTo(learnRect.width, 1));
      expect(bookRect.top, closeTo(learnRect.top, 0.6));
      expect(bookRect.height, closeTo(learnRect.height, 0.6));
      expect(tester.takeException(), isNull);
    });

    testWidgets('wide visit planner leaves the same gap beside the title', (
      tester,
    ) async {
      size(tester, const Size(1100, 1600));
      final user = repo.userById('USR-001')!;
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: DiscoverPage(user: user)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Plan your donation visit'));
      await tester.pumpAndSettle();
      final book = find.ancestor(
        of: find.text('Book a slot'),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      );
      final learn = find.ancestor(
        of: find.text('Learn more'),
        matching: find.byWidgetPredicate((w) => w is OutlinedButton),
      );
      final bookRect = tester.getRect(book);
      final learnRect = tester.getRect(learn);
      expect(learnRect.left - bookRect.right, closeTo(TabangSpace.lg, 0.6));
      expect(bookRect.top, closeTo(learnRect.top, 0.6));
      expect(tester.takeException(), isNull);
    });
  });

  group('Staff rail and Overview hand-off', () {
    Widget adminShell(AppUser user, {bool railPinned = true}) => MaterialApp(
      theme: TabangTheme.light,
      home: AdminShell(
        user: user,
        themeMode: ThemeMode.light,
        onThemeModeChanged: (_) {},
        railPinned: railPinned,
      ),
    );

    testWidgets('Operations hairline shows in expanded and slim rails', (
      tester,
    ) async {
      size(tester, const Size(1280, 900));
      final staff = repo.userById('USR-010')!;
      Finder hairline() => find.byWidgetPredicate(
        (w) => w is Divider && w.color == Colors.white24,
      );
      Finder heading() => find.byWidgetPredicate(
        (w) =>
            w is Text &&
            w.data == 'Operations' &&
            w.style?.color == Colors.white70,
      );

      // Only the rail's own hairline, not dividers inside the page body.
      List<Rect> railHairlines() => hairline()
          .evaluate()
          .map((e) => tester.getRect(find.byElementPredicate((x) => x == e)))
          .where((r) => r.right <= 280 && (r.height - 1).abs() < 0.01)
          .toList();

      await tester.pumpWidget(adminShell(staff, railPinned: true));
      await tester.pumpAndSettle();
      final expanded = railHairlines();
      expect(expanded, hasLength(1));
      expect(heading(), findsOneWidget);
      expect(
        tester.getRect(heading()).left,
        greaterThanOrEqualTo(expanded.single.left),
      );
      expect(expanded.single.top, lessThan(tester.getRect(heading()).top));

      await tester.pumpWidget(adminShell(staff, railPinned: false));
      await tester.pumpAndSettle();
      expect(railHairlines(), hasLength(1));
      expect(heading(), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'Overview request row opens Inventory Requests on that request',
      (tester) async {
        size(tester, const Size(1400, 1000));
        final staff = repo.userById('USR-010')!;
        await tester.pumpWidget(adminShell(staff));
        await tester.pumpAndSettle();
        await startPastIntro(tester);

        final cards = tester
            .widgetList<RequestListCard>(find.byType(RequestListCard))
            .where((c) => c.onTapHint == 'Open this request in Inventory')
            .toList();
        expect(cards, isNotEmpty);
        final target = cards.first;
        final cardFinder = find.byWidget(target);
        await tester.ensureVisible(cardFinder);
        await tester.pumpAndSettle();
        await tester.tap(cardFinder);
        await tester.pumpAndSettle();

        expect(find.byType(InventoryManagementPage), findsOneWidget);
        final selectedTab = tester.widget<Semantics>(
          find
              .ancestor(
                of: find.byKey(const ValueKey('inventoryTab-1')),
                matching: find.byType(Semantics),
              )
              .first,
        );
        expect(selectedTab.properties.selected, isTrue);
        final highlighted = tester
            .widgetList<RequestListCard>(find.byType(RequestListCard))
            .where((c) => c.highlighted)
            .map((c) => c.request.id)
            .toList();
        expect(highlighted, contains(target.request.id));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('Open request queue icon lands on the Requests tab', (
      tester,
    ) async {
      size(tester, const Size(1400, 1000));
      final staff = repo.userById('USR-010')!;
      await tester.pumpWidget(adminShell(staff));
      await tester.pumpAndSettle();
      await startPastIntro(tester);

      final open = find.byTooltip('Open request queue');
      await tester.ensureVisible(open);
      await tester.pumpAndSettle();
      await tester.tap(open);
      await tester.pumpAndSettle();

      expect(find.byType(InventoryManagementPage), findsOneWidget);
      final selectedTab = tester.widget<Semantics>(
        find
            .ancestor(
              of: find.byKey(const ValueKey('inventoryTab-1')),
              matching: find.byType(Semantics),
            )
            .first,
      );
      expect(selectedTab.properties.selected, isTrue);
      final highlighted = tester
          .widgetList<RequestListCard>(find.byType(RequestListCard))
          .where((c) => c.highlighted);
      expect(highlighted, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });

  group('Donor Hub registration guide', () {
    testWidgets('community guide is a short outline with drop-down details', (
      tester,
    ) async {
      size(tester, const Size(360, 800));
      final community = repo.userById('USR-038')!;
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: DonorHubPage(user: community)),
        ),
      );
      await tester.pumpAndSettle();

      // Headline and four compact drop-down headers, not a wall of text.
      expect(find.text('Become a volunteer donor'), findsOneWidget);
      expect(find.text('Why your donation matters'), findsOneWidget);
      expect(find.text('Your safety comes first'), findsOneWidget);
      expect(find.text('Unsure if you can donate?'), findsOneWidget);
      expect(find.text('Your first visit, step by step'), findsOneWidget);
      expect(find.text('Your capabilities'), findsOneWidget);
      expect(find.byKey(const ValueKey('donorWhyCard')), findsOneWidget);
      expect(find.byKey(const ValueKey('donorSafetyCard')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('donorEligibilityCard')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('donorVisitCard')), findsOneWidget);
      expect(find.byKey(const ValueKey('donorCapabilities')), findsOneWidget);
      // The four reassurance tiles sit in one tidy grid and all stay visible.
      for (final label in [
        'Staff-verified',
        'Nickname only',
        'You control availability',
        'Clinical screening',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('Four reasons your arm matters.'), findsOneWidget);
      expect(
        find.text('Trained staff, sterile equipment and no pressure.'),
        findsOneWidget,
      );
      expect(
        find.text('Many what-ifs only mean a short wait.'),
        findsOneWidget,
      );
      expect(
        find.text('Five simple steps at the chapter, and what to bring.'),
        findsOneWidget,
      );

      // Details stay folded until asked for.
      expect(find.text('One donation, up to three lives'), findsNothing);
      expect(find.text('The quick health check decides'), findsNothing);
      expect(find.text('Having "this or that" is common'), findsNothing);
      expect(find.text('What to bring'), findsNothing);

      // What registering adds is visible straight away.
      expect(find.text('Available now'), findsOneWidget);
      expect(find.text('Unlocks after verification'), findsOneWidget);
      final start = find.byKey(const ValueKey('startDonorRegistration'));
      expect(start, findsOneWidget);
      await tester.ensureVisible(start);
      await tester.pumpAndSettle();
      expect(find.text('Start donor registration'), findsOneWidget);

      // Opening "Why" shows only that section's points.
      final why = find.byKey(const ValueKey('donorWhyToggle'));
      await tester.ensureVisible(why);
      await tester.tap(why);
      await tester.pumpAndSettle();
      expect(find.text('One donation, up to three lives'), findsOneWidget);
      expect(find.text('Blood cannot be made in a factory'), findsOneWidget);
      expect(find.text('Having "this or that" is common'), findsNothing);
      expect(find.text('What to bring'), findsNothing);

      // Opening "Safety" shows the reassurance and privacy notes.
      final safety = find.byKey(const ValueKey('donorSafetyToggle'));
      await tester.ensureVisible(safety);
      await tester.tap(safety);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Only your nickname, blood type and availability'),
        findsOneWidget,
      );
      expect(find.text('The quick health check decides'), findsNothing);

      // Opening "Unsure if you can donate?" reassures instead of listing
      // reasons someone cannot give blood.
      final eligibility = find.byKey(const ValueKey('donorEligibilityToggle'));
      await tester.ensureVisible(eligibility);
      await tester.tap(eligibility);
      await tester.pumpAndSettle();
      expect(find.text('Having "this or that" is common'), findsOneWidget);
      expect(find.text('The quick health check decides'), findsOneWidget);
      expect(find.text('Not your day? You can try again'), findsOneWidget);
      expect(find.textContaining('Send your interest anyway'), findsNothing);
      expect(find.text('What to bring'), findsNothing);

      // Opening "First visit" shows the steps and what to bring.
      final visit = find.byKey(const ValueKey('donorVisitToggle'));
      await tester.ensureVisible(visit);
      await tester.tap(visit);
      await tester.pumpAndSettle();
      expect(find.text('What to bring'), findsOneWidget);
      expect(find.text('Valid government or school ID'), findsOneWidget);

      // A section folds back to its one-line teaser.
      await tester.ensureVisible(why);
      await tester.tap(why);
      await tester.pumpAndSettle();
      expect(find.text('One donation, up to three lives'), findsNothing);
      expect(find.text('Why your donation matters'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'donor reopens the registration guide and sees Voluntary Donor',
      (tester) async {
        size(tester, const Size(420, 900));
        final donor = repo.userById('USR-001')!;
        await tester.pumpWidget(
          MaterialApp(
            theme: TabangTheme.light,
            home: Scaffold(body: DonorHubPage(user: donor)),
          ),
        );
        await tester.pumpAndSettle();

        final entry = find.byKey(const ValueKey('donorHubInstructions'));
        expect(entry, findsOneWidget);
        expect(find.text('Donor registration'), findsOneWidget);
        await tester.ensureVisible(entry);
        await tester.pumpAndSettle();
        await tester.tap(entry);
        await tester.pumpAndSettle();

        expect(find.byType(DonorInstructionsPage), findsOneWidget);
        expect(find.text('Donor registration'), findsWidgets);
        final banner = find.byKey(const ValueKey('donorPositionBanner'));
        expect(banner, findsOneWidget);
        expect(
          find.descendant(
            of: banner,
            matching: find.text('You are a Voluntary Donor'),
          ),
          findsOneWidget,
        );
        expect(find.text('Why your donation matters'), findsOneWidget);
        expect(find.text('Your safety comes first'), findsOneWidget);
        expect(find.text('Unsure if you can donate?'), findsOneWidget);
        expect(find.text('Your first visit, step by step'), findsOneWidget);
        expect(find.text('Your capabilities'), findsOneWidget);
        expect(find.text('Your position now'), findsOneWidget);
        expect(find.text('Still available'), findsOneWidget);
        expect(find.text('Unlocks after verification'), findsNothing);
        expect(
          find.textContaining('You are now a Voluntary Donor'),
          findsOneWidget,
        );
        // Sections arrive folded but can be opened for a refresher.
        expect(find.text('What to bring'), findsNothing);
        final visit = find.byKey(const ValueKey('donorVisitToggle'));
        await tester.ensureVisible(visit);
        await tester.tap(visit);
        await tester.pumpAndSettle();
        expect(find.text('What to bring'), findsOneWidget);
        expect(find.text('Valid government or school ID'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('startDonorRegistration')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);

        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(DonorInstructionsPage), findsNothing);
        expect(find.byType(DonorHubPage), findsOneWidget);
      },
    );

    testWidgets(
      'newly signed-up donor still sees the guide while verification is '
      'pending',
      (tester) async {
        size(tester, const Size(420, 900));
        final applicant = repo.submitDonorApplication(
          userId: 'USR-038',
          hasExistingCard: false,
        );
        expect(applicant, isNotNull);
        final donor = repo.userById('USR-038')!;
        expect(donor.role, UserRole.donor);
        expect(donor.bloodCardVerified, isFalse);

        await tester.pumpWidget(
          MaterialApp(
            theme: TabangTheme.light,
            home: Scaffold(body: DonorHubPage(user: donor)),
          ),
        );
        await tester.pumpAndSettle();
        final entry = find.byKey(const ValueKey('donorHubInstructions'));
        expect(entry, findsOneWidget);
        await tester.ensureVisible(entry);
        await tester.pumpAndSettle();
        await tester.tap(entry);
        await tester.pumpAndSettle();

        final banner = find.byKey(const ValueKey('donorPositionBanner'));
        expect(banner, findsOneWidget);
        expect(
          find.descendant(
            of: banner,
            matching: find.text('You are a Voluntary Donor'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: banner,
            matching: find.text('Pending staff verification'),
          ),
          findsOneWidget,
        );
        expect(find.text('Your position now'), findsOneWidget);
        expect(find.text('Your first visit, step by step'), findsOneWidget);
        expect(find.text('Your safety comes first'), findsOneWidget);
        expect(find.text('Unsure if you can donate?'), findsOneWidget);
        final eligibility = find.byKey(
          const ValueKey('donorEligibilityToggle'),
        );
        await tester.ensureVisible(eligibility);
        await tester.tap(eligibility);
        await tester.pumpAndSettle();
        expect(find.text('The quick health check decides'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('startDonorRegistration')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
