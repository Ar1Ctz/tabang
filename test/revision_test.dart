import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:tabang/core/account_api.dart';
import 'package:tabang/core/models.dart';
import 'package:tabang/core/notifications.dart';
import 'package:tabang/core/repository.dart';
import 'package:tabang/main.dart';
import 'package:tabang/screens/auth/login_screen.dart';
import 'package:tabang/screens/donor/discover_page.dart';
import 'package:tabang/screens/donor/donor_shell.dart';
import 'package:tabang/screens/donor/find_donor_page.dart';
import 'package:tabang/screens/donor/requests_page.dart';
import 'package:tabang/screens/shared/about_help_page.dart';
import 'package:tabang/screens/shared/profile_page.dart';
import 'package:tabang/theme.dart';
import 'package:tabang/widgets/common.dart';
import 'package:tabang/widgets/digos_map_pane.dart';
import 'package:tabang/widgets/digos_vector_map.dart';
import 'package:tabang/widgets/notification_bell.dart';
import 'package:tabang/widgets/onboarding.dart';
import 'package:tabang/widgets/print_report.dart';

void main() {
  final repo = TabangRepository.instance;
  setUp(repo.resetForTesting);
  void size(WidgetTester tester, Size size) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
  }

  /// Clears the shell's first-open guides the way a reader who wants the tips
  /// would: start the welcome guide (keeping tab tips on) and acknowledge the
  /// landing tab's pointing bubble.
  Future<void> startPastIntro(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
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

  Widget donorShell(AppUser user) => MaterialApp(
    theme: TabangTheme.light,
    home: DonorShell(
      user: user,
      themeMode: ThemeMode.light,
      onThemeModeChanged: (_) {},
    ),
  );

  testWidgets(
    'New member can choose, cancel or confirm an avatar before Home',
    (tester) async {
      size(tester, const Size(360, 740));
      final user = repo.register(
        firstName: 'Mira',
        lastName: 'Sample',
        alias: 'MiraStudy',
        email: 'mira@example.test',
        phone: '09999999999',
        barangay: 'Aplaya',
        role: UserRole.user,
      );
      repo.signIn(user);
      await tester.pumpWidget(const TabangApp());
      await tester.pumpAndSettle();
      expect(find.text('Get started'), findsOneWidget);
      await tester.tap(find.text('Choose avatar or upload photo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Upload photo'));
      await tester.pumpAndSettle();
      expect(find.text('Upload your own photo?'), findsOneWidget);
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      expect(repo.currentUser!.photoAsset, isNull);
      await tester.tap(find.text('Choose avatar or upload photo'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Avatar 2'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use picture'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save and continue'));
      await tester.tap(find.text('Save and continue'));
      await tester.pumpAndSettle();
      expect(repo.currentUser!.photoAsset, endsWith('avatar_002.png'));
      expect(repo.currentUser!.onboardingCompleted, isTrue);
      expect(find.text('Get started'), findsNothing);

      // Saving lands on the shell, which introduces itself: the short welcome
      // guide first, then a small pointing bubble for the Home tab (not a
      // modal popup). Each is dismissed once.
      expect(find.text('Welcome, MiraStudy'), findsOneWidget);
      expect(find.text('Start exploring'), findsOneWidget);
      await tester.tap(find.text('Start exploring'));
      await tester.pumpAndSettle();
      expect(find.text('TUTORIAL · HOME'), findsOneWidget);
      expect(find.text('Quick tip'), findsNothing);
      expect(find.text('Got it'), findsOneWidget);
      expect(find.byKey(const ValueKey('tabTipSkip')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('tabTipGotIt')));
      await tester.pumpAndSettle();
      expect(find.text('TUTORIAL · HOME'), findsNothing);
      expect(repo.hasSeenTabTour(user.id, 'welcome'), isTrue);
      expect(repo.hasSeenTabTour(user.id, 'tab:home'), isTrue);
      // Other tabs stay unmarked until they are visited.
      expect(repo.hasSeenTabTour(user.id, 'tab:community'), isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Community blood chips filter heat counts and request list together',
    (tester) async {
      size(tester, const Size(1320, 1200));
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(
            body: FindDonorPage(user: repo.users.first, onOpenRequests: (_) {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tab = find
          .descendant(
            of: find.byType(SegmentedButton<int>),
            matching: find.text('Requests'),
          )
          .first;
      await tester.tap(tab);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<DigosVectorMap>(find.byType(DigosVectorMap))
            .controller
            .camera
            .zoom,
        greaterThan(13),
      );
      final type = repo.communityRequests.first.bloodType;
      for (final filter in [
        type,
        BloodType.values.firstWhere(
          (t) => repo.communityRequests.every((r) => r.bloodType != t),
        ),
        null,
      ]) {
        final chip = find
            .descendant(
              of: find.byKey(const ValueKey('mapChipScrollbar')),
              matching: find.text(filter?.label ?? 'ALL'),
            )
            .first;
        await tester.ensureVisible(chip);
        await tester.pumpAndSettle();
        await tester.tap(chip);
        await tester.pumpAndSettle();
        final counts = tester
            .widget<DigosMapPane>(find.byType(DigosMapPane))
            .requestCounts!;
        final expected = repo.communityRequests.where(
          (r) => filter == null || r.bloodType == filter,
        );
        expect(
          counts.values.fold(0, (int total, n) => total + n),
          expected.length,
        );
        expect(
          find.text('Open in Requests'),
          expected.isEmpty ? findsNothing : findsWidgets,
        );
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Guide opens searchable FAQ with answers collapsed', (
    tester,
  ) async {
    size(tester, const Size(360, 780));
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: const Scaffold(body: AboutHelpPage()),
      ),
    );
    await tester.pumpAndSettle();
    // FAQ is its own segment beside Guides and About; the old "Read quick
    // answers" banner was removed when the Guides top was simplified.
    await tester.tap(find.text('FAQ'));
    await tester.pumpAndSettle();
    // The old Help Desk banner is gone; the FAQ now opens straight into the
    // feedback card and topic categories.
    expect(find.text('Help Desk'), findsNothing);
    expect(find.textContaining('Still stuck?'), findsOneWidget);
    expect(find.text('Frequently asked questions'), findsNothing);
    await tester.enterText(find.byType(TextField).first, 'Which areas');
    await tester.pumpAndSettle();
    const title = 'Which areas does TABANG cover?';
    await tester.ensureVisible(find.text(title));
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
    expect(find.textContaining('Only Digos City'), findsOneWidget);
    // Answers are plain text: the highlighter spans were removed at the
    // reader's request, so no span carries a background wash or raw markers.
    final answer = tester.widget<Text>(find.textContaining('Only Digos City'));
    expect(answer.data, contains('Only Digos City'));
    expect(answer.textSpan, isNull);
    expect(find.textContaining('**'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Guide steps are separate plain tiles, not raw markers', (
    tester,
  ) async {
    size(tester, const Size(420, 900));
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: const Scaffold(body: AboutHelpPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Help Desk'), findsNothing);
    await tester.ensureVisible(find.text('Donating blood'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Donating blood'));
    await tester.pumpAndSettle();
    // Steps read as plain sentences and the tip is plain text — the old
    // highlighter spans are gone, and no raw markers leak through.
    expect(
      find.textContaining(
        'sleep well, eat a normal meal within four hours, drink water',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('**'), findsNothing);
    expect(find.textContaining('12 weeks between donations'), findsOneWidget);
    final step = tester.widget<Text>(
      find.textContaining(
        'sleep well, eat a normal meal within four hours, drink water',
      ),
    );
    expect(step.textSpan, isNull);
    expect(tester.takeException(), isNull);
  });

  test(
    'Tab tours are remembered per account and survive a state round-trip',
    () {
      final user = repo.userById('USR-001')!;
      expect(repo.hasSeenTabTour(user.id, 'tab:community'), isFalse);
      repo.markTabTourSeen(user.id, 'tab:community');
      expect(repo.hasSeenTabTour(user.id, 'tab:community'), isTrue);
      // Another account is unaffected.
      expect(repo.hasSeenTabTour('USR-002', 'tab:community'), isFalse);
      final snapshot = jsonEncode(repo.exportState());
      expect(snapshot, contains('"tours"'));
      repo.resetForTesting();
      expect(repo.hasSeenTabTour(user.id, 'tab:community'), isFalse);
      repo.loadState(jsonDecode(snapshot));
      expect(repo.hasSeenTabTour(user.id, 'tab:community'), isTrue);
      expect(repo.hasSeenTabTour('USR-002', 'tab:community'), isFalse);
    },
  );

  test('Every shell tab has a quick tip for its role', () {
    final donor = repo.userById('USR-001')!;
    final staff = repo.users.firstWhere((u) => u.role.isAdminSide);
    for (final key in [
      'home',
      'bloodbank',
      'community',
      'requests',
      'messages',
      'donor_hub',
    ]) {
      expect(tabTourFor(donor, key), isNotNull, reason: key);
    }
    for (final key in ['overview', 'operations', 'messages', 'users']) {
      expect(tabTourFor(staff, key), isNotNull, reason: key);
    }
    expect(tabTourFor(donor, 'unknown'), isNull);
    expect(tabTourFor(staff, 'home'), isNull);
  });

  testWidgets(
    'Tab tip is a pointing bubble with More details, shown once per account',
    (tester) async {
      size(tester, const Size(420, 800));
      final user = repo.userById('USR-001')!;
      final tour = tabTourFor(user, 'community')!;
      expect(tour.points, isNotEmpty);
      TabTipHandle? handle;
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () {
                    handle?.dismiss();
                    handle = showTabTip(
                      context,
                      user: user,
                      key: 'community',
                      anchor: const Rect.fromLTWH(40, 720, 80, 60),
                    );
                  },
                  child: const Text('Visit tab'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Visit tab'));
      await tester.pumpAndSettle();
      // A bubble anchored to the tab, not a modal dialog.
      expect(find.text('TUTORIAL · COMMUNITY'), findsOneWidget);
      expect(find.text('Quick tip'), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      expect(find.text(tour.body), findsOneWidget);
      expect(find.text(tour.points.first), findsNothing);
      await tester.tap(find.text('More details'));
      await tester.pumpAndSettle();
      expect(find.text('Show less'), findsOneWidget);
      expect(find.text(tour.points.first), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('tabTipGotIt')));
      await tester.pumpAndSettle();
      expect(find.text('TUTORIAL · COMMUNITY'), findsNothing);
      expect(handle!.isClosed, isTrue);
      expect(repo.hasSeenTabTour(user.id, 'tab:community'), isTrue);

      // Second visit: no bubble, and the other tabs stay untouched.
      await tester.tap(find.text('Visit tab'));
      await tester.pumpAndSettle();
      expect(handle, isNull);
      expect(find.text('TUTORIAL · COMMUNITY'), findsNothing);
      expect(repo.hasSeenTabTour(user.id, 'tab:home'), isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Skip tips turns off every remaining tab tip at once', (
    tester,
  ) async {
    size(tester, const Size(420, 800));
    final user = repo.userById('USR-001')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => showTabTip(
                  context,
                  user: user,
                  key: 'community',
                  anchor: const Rect.fromLTWH(40, 720, 80, 60),
                ),
                child: const Text('Visit tab'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Visit tab'));
    await tester.pumpAndSettle();
    expect(find.text('TUTORIAL · COMMUNITY'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tabTipSkip')));
    await tester.pumpAndSettle();
    expect(find.text('TUTORIAL · COMMUNITY'), findsNothing);
    for (final key in tabTourKeysFor(user)) {
      expect(repo.hasSeenTabTour(user.id, 'tab:$key'), isTrue, reason: key);
    }
    // Asking for a tip after skipping shows nothing.
    await tester.tap(find.text('Visit tab'));
    await tester.pumpAndSettle();
    expect(find.text('TUTORIAL · COMMUNITY'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Welcome guide Skip tips closes it and turns off every tab tip', (
    tester,
  ) async {
    size(tester, const Size(400, 800));
    final user = repo.register(
      firstName: 'Nico',
      lastName: 'Sample',
      alias: 'NicoStudy',
      email: 'nico@example.test',
      phone: '09999999997',
      barangay: 'Aplaya',
      role: UserRole.user,
    );
    repo.signIn(user);
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => showWelcomeGuide(context, user),
                child: const Text('Show guide'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Show guide'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome, NicoStudy'), findsOneWidget);
    expect(find.byKey(const ValueKey('welcomeSkipTips')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('welcomeSkipTips')));
    await tester.pumpAndSettle();
    expect(find.text('Welcome, NicoStudy'), findsNothing);
    expect(repo.hasSeenTabTour(user.id, 'welcome'), isTrue);
    for (final key in tabTourKeysFor(user)) {
      expect(repo.hasSeenTabTour(user.id, 'tab:$key'), isTrue, reason: key);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('About & Help replays any tab tip as a popup on request', (
    tester,
  ) async {
    size(tester, const Size(420, 900));
    final user = repo.userById('USR-001')!;
    repo.signIn(user);
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: const Scaffold(body: AboutHelpPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Tutorials'), findsOneWidget);
    final button = find.byKey(const ValueKey('tabTipOpen-Community'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    final tour = tabTourFor(user, 'community')!;
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('Tutorial'), findsOneWidget);
    expect(find.text(tour.body), findsOneWidget);
    await tester.tap(find.text('More details'));
    await tester.pumpAndSettle();
    expect(find.text(tour.points.first), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    // Replaying from About does not silently mark other tabs as seen.
    expect(repo.hasSeenTabTour(user.id, 'tab:community'), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Welcome guide marks the account introduced only when closed', (
    tester,
  ) async {
    size(tester, const Size(400, 800));
    final user = repo.register(
      firstName: 'Nora',
      lastName: 'Sample',
      alias: 'NoraStudy',
      email: 'nora@example.test',
      phone: '09999999998',
      barangay: 'Aplaya',
      role: UserRole.user,
    );
    repo.signIn(user);
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => showWelcomeGuide(context, user),
                child: const Text('Show guide'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Show guide'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome, NoraStudy'), findsOneWidget);
    expect(find.textContaining('quick things to know'), findsOneWidget);
    expect(find.text('Start exploring'), findsOneWidget);
    expect(find.textContaining('Frequently asked'), findsNothing);
    await tester.tap(find.text('Start exploring'));
    await tester.pumpAndSettle();
    expect(repo.hasSeenTabTour(user.id, 'welcome'), isTrue);
    expect(repo.userById(user.id)!.onboardingCompleted, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Startup respects reduced motion and ends when the session is ready',
    (tester) async {
      size(tester, const Size(360, 740));
      final loading = AccountApi.instance.loading;
      final previous = loading.value;
      addTearDown(() => loading.value = previous);
      loading.value = true;
      await tester.pumpWidget(const TabangApp());
      expect(find.bySemanticsLabel('Loading TABANG'), findsOneWidget);
      final logo = find.byType(TabangLogo);
      final ring = find.byType(RotationTransition);
      expect(logo, findsOneWidget);
      expect(
        tester.getCenter(logo),
        tester.getCenter(find.byType(CircularProgressIndicator)),
      );
      final pulse = find.ancestor(
        of: logo,
        matching: find.byType(ScaleTransition),
      );
      final ringWidget = tester.widget<CircularProgressIndicator>(
        find.byType(CircularProgressIndicator),
      );
      expect(ringWidget.value, 0.25);
      expect(ringWidget.padding, EdgeInsets.zero);
      expect(ringWidget.backgroundColor, isNotNull);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      final atStart = tester.widget<ScaleTransition>(pulse).scale.value;
      expect(atStart, 1);
      // Advance to the first beat, then to mid-cycle.
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        tester.widget<ScaleTransition>(pulse).scale.value,
        greaterThan(1.04),
      );
      final beat = tester.widget<ScaleTransition>(pulse).scale.value;
      await tester.pump(const Duration(milliseconds: 640));
      expect(tester.widget<ScaleTransition>(pulse).scale.value, lessThan(beat));
      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pump();
      expect(tester.widget<ScaleTransition>(pulse).scale.value, 1);
      expect(tester.widget<RotationTransition>(ring).turns.value, 0);
      loading.value = false;
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Loading TABANG'), findsNothing);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Demo accounts explain the selected role and unselect on retap', (
    tester,
  ) async {
    size(tester, const Size(400, 800));
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: LoginScreen(
          themeMode: ThemeMode.light,
          onThemeModeChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Offline'), findsOneWidget);
    // Phone widths call it an app; desktop widths keep the browser word.
    expect(
      find.textContaining('Refreshing or closing this app clears them.'),
      findsOneWidget,
    );
    expect(find.textContaining('closing this tab'), findsNothing);
    expect(find.textContaining('Demo mode'), findsNothing);
    final panel = tester.widget<Container>(
      find
          .descendant(
            of: find.byType(TabangNote),
            matching: find.byType(Container),
          )
          .first,
    );
    expect((panel.decoration! as BoxDecoration).color, const Color(0xFFF0F1F3));

    // Every role's details say what the account can do without naming the
    // role again: the highlighted button right above already names it.
    const roles = [
      ('Community', 'Community User Account', 'Browse updates and the map'),
      ('Recipient', 'Recipient Account', 'Post blood requests for a patient'),
      ('Donor', 'Donor Account', 'See requests that match your blood type'),
      (
        'Inactive donor',
        'Inactive Donor Account',
        'Resting or unavailable right now',
      ),
      ('Staff', 'Staff Account', 'Verify blood cards, record donations'),
      ('Admin', 'Admin Account', 'Run the chapter console'),
    ];
    for (var i = 0; i < roles.length; i++) {
      final (role, account, detail) = roles[i];
      final button = find.byKey(ValueKey('demoRole-$i'));
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(find.text(account), findsOneWidget, reason: role);
      expect(find.textContaining('Details filled in'), findsNothing);
      expect(find.textContaining(detail), findsOneWidget, reason: role);
      // The old copy repeated the role: "Community member — ...", "Donor —".
      expect(find.textContaining('$role —'), findsNothing, reason: role);
      expect(find.textContaining('· details filled in'), findsNothing);

      // Tapping the selected role again clears the selection and the form.
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.textContaining(detail), findsNothing, reason: role);
      expect(find.text(account), findsNothing, reason: role);
      expect(
        find.textContaining('Tap a role to fill in its details'),
        findsOneWidget,
      );
    }

    // Picking a role fills the form with that account's demo email.
    final donorRole = find.byKey(const ValueKey('demoRole-2'));
    await tester.ensureVisible(donorRole);
    await tester.pumpAndSettle();
    await tester.tap(donorRole);
    await tester.pumpAndSettle();
    expect(find.text('juan.delacruz@tabang.app'), findsOneWidget);
    await tester.tap(donorRole);
    await tester.pumpAndSettle();
    expect(find.text('juan.delacruz@tabang.app'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Offline note keeps the browser word on desktop widths', (
    tester,
  ) async {
    size(tester, const Size(1000, 800));
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: LoginScreen(
          themeMode: ThemeMode.light,
          onThemeModeChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Offline'), findsWidgets);
    expect(
      find.textContaining('Refreshing or closing this tab clears them.'),
      findsOneWidget,
    );
    expect(find.textContaining('closing this app'), findsNothing);
  });

  testWidgets(
    'Requests opens on Your requests and switches to Other requests',
    (tester) async {
      size(tester, const Size(1000, 1400));
      final donor = repo.userById('USR-001')!;
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: RequestsPage(user: donor)),
        ),
      );
      await tester.pumpAndSettle();

      // Your requests is the default view; another user's request is not here.
      expect(find.text('Your requests'), findsOneWidget);
      expect(find.text('Other requests'), findsOneWidget);
      expect(find.text('Patient 205'), findsNothing);

      await tester.tap(find.text('Other requests'));
      await tester.pumpAndSettle();
      expect(find.text('Patient 205'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Home visit planner spells out steps and opens a learn-more guide',
    (tester) async {
      size(tester, const Size(420, 1400));
      final user = repo.userById('USR-001')!;
      var helpOpened = 0;
      final openedTabs = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(
            body: DiscoverPage(
              user: user,
              onNavigate: openedTabs.add,
              onOpenHelp: () => helpOpened++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The help link moved from the sidebar into the Home actions.
      final help = find.text('Need a guide? About & Help');
      expect(help, findsOneWidget);
      await tester.tap(help);
      expect(helpOpened, 1);

      await tester.ensureVisible(find.text('Plan your donation visit'));
      await tester.pumpAndSettle();
      expect(
        find.text('Four simple things to do before you donate.'),
        findsOneWidget,
      );
      expect(find.text('Bring a valid ID'), findsOneWidget);
      expect(find.text('Eat a light meal and drink water'), findsOneWidget);
      expect(find.text('Allow about 45 minutes'), findsOneWidget);
      expect(find.text('Book a slot first'), findsOneWidget);

      final learnMore = find.text('Learn more');
      await tester.ensureVisible(learnMore);
      await tester.pumpAndSettle();
      await tester.tap(learnMore);
      await tester.pumpAndSettle();
      expect(find.text('What to expect at the Blood Bank'), findsOneWidget);
      expect(find.text('At the front desk'), findsOneWidget);
      expect(find.text('During the donation'), findsOneWidget);
      expect(find.text('After you donate'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.text('At the front desk'), findsNothing);

      final bookSlot = find.text('Book a slot');
      await tester.ensureVisible(bookSlot);
      await tester.pumpAndSettle();
      await tester.tap(bookSlot);
      expect(openedTabs, [1]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Drive dialog puts Map view beside Book appointment', (
    tester,
  ) async {
    size(tester, const Size(900, 1400));
    final user = repo.userById('USR-001')!;
    final openedTabs = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(
          body: DiscoverPage(user: user, onNavigate: openedTabs.add),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final details = find.text('Drive details').first;
    await tester.ensureVisible(details);
    await tester.pumpAndSettle();
    await tester.tap(details);
    await tester.pumpAndSettle();

    expect(find.text('View drives on map'), findsNothing);
    final mapButton = find.ancestor(
      of: find.text('Map view'),
      matching: find.byWidgetPredicate((w) => w is OutlinedButton),
    );
    final bookButton = find.ancestor(
      of: find.text('Book appointment'),
      matching: find.byWidgetPredicate((w) => w is FilledButton),
    );
    expect(mapButton, findsOneWidget);
    expect(bookButton, findsOneWidget);

    // Same row, map first, booking second.
    final mapRect = tester.getRect(mapButton);
    final bookRect = tester.getRect(bookButton);
    expect((mapRect.center.dy - bookRect.center.dy).abs(), lessThan(2));
    expect(mapRect.right, lessThanOrEqualTo(bookRect.left));

    // The header X replaces the old leading "Close" button.
    expect(find.byTooltip('Close'), findsOneWidget);
    await tester.tap(bookButton);
    await tester.pumpAndSettle();
    expect(openedTabs, [1]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Profile keeps privacy notes behind help buttons', (
    tester,
  ) async {
    size(tester, const Size(1000, 1400));
    final user = repo.userById('USR-001')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: ProfilePage(user: user)),
      ),
    );
    await tester.pumpAndSettle();

    // The long privacy paragraphs no longer sit inside the account cards.
    expect(find.textContaining('identity reveal in Messages'), findsNothing);
    expect(
      find.textContaining('real name and exact address are never shown'),
      findsNothing,
    );
    expect(find.textContaining('No real hospital'), findsNothing);
    expect(find.text('Account details'), findsOneWidget);
    expect(find.text('Privacy & data'), findsOneWidget);

    final tips = find.byIcon(Icons.help_outline);
    expect(tips, findsNWidgets(2));

    await tester.tap(tips.first);
    await tester.pumpAndSettle();
    expect(find.text('Profile & privacy'), findsOneWidget);
    expect(find.textContaining('identity reveal'), findsOneWidget);
    expect(find.textContaining('in line with RA 10173'), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.text('Profile & privacy'), findsNothing);

    await tester.ensureVisible(tips.last);
    await tester.pumpAndSettle();
    await tester.tap(tips.last);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('exact address are never shown'),
      findsOneWidget,
    );
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Sidebar bell drops its corner badge; compact bells keep it', (
    tester,
  ) async {
    size(tester, const Size(420, 800));
    NotificationReadStore.instance.resetForTesting();
    addTearDown(NotificationReadStore.instance.resetForTesting);
    final store = NotificationReadStore.instance;
    final user = repo.users.firstWhere(
      (u) => store.unreadCount(u.id, buildNotifications(u, repo)) > 0,
    );
    final unread = store.unreadCount(user.id, buildNotifications(user, repo));
    expect(unread, greaterThan(0));

    // Expanded sidebar row: the row already ends with one count pill, so the
    // bell icon beside it carries no badge of its own (no duplicate number).
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(
          body: SizedBox(
            width: 236,
            child: NotificationBellButton(
              user: user,
              onOpen: () {},
              expanded: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('notificationBell'));
    expect(row, findsOneWidget);
    final expandedBadge = tester.widget<Badge>(
      find.descendant(of: row, matching: find.byType(Badge)),
    );
    expect(expandedBadge.isLabelVisible, isFalse);
    final pill = tester.widget<CountBadge>(
      find.descendant(of: row, matching: find.byType(CountBadge)),
    );
    expect(pill.count, unread);
    expect(
      find.descendant(of: row, matching: find.text('$unread')),
      findsOneWidget,
    );
    expect(find.byTooltip('Notifications · $unread unread'), findsOneWidget);

    // Compact bell (phone header, collapsed rail): the corner badge is the
    // only count, and it is visible.
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(
          body: NotificationBellButton(user: user, onOpen: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final compact = find.byKey(const ValueKey('notificationBell'));
    final compactBadge = tester.widget<Badge>(
      find.descendant(of: compact, matching: find.byType(Badge)),
    );
    expect(compactBadge.isLabelVisible, isTrue);
    expect(
      find.descendant(of: compact, matching: find.byType(CountBadge)),
      findsNothing,
    );
    expect(
      find.descendant(of: compact, matching: find.text('$unread')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Phone header keeps help beside the title and New request full width below',
    (tester) async {
      size(tester, const Size(412, 880));
      final user = repo.userById('USR-038')!;
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: RequestsPage(user: user)),
        ),
      );
      await tester.pumpAndSettle();

      final button = find.byKey(const ValueKey('newRequestButton'));
      expect(button, findsOneWidget);
      final buttonRect = tester.getRect(button);
      final titleRect = tester.getRect(find.text('Blood requests'));
      final helpRect = tester.getRect(find.byTooltip('What is this?'));

      // The "?" stays beside the title, pinned to the right gutter (the
      // compact IconButton's tap box sits a few px inside the gutter).
      expect((helpRect.center.dy - titleRect.center.dy).abs(), lessThan(12));
      expect(helpRect.right, closeTo(412 - 16, 8));
      expect(titleRect.right, lessThanOrEqualTo(helpRect.left));

      // The action sits on its own row under the title row and spans the
      // content width instead of hanging off one side.
      expect(buttonRect.top, greaterThan(titleRect.bottom));
      expect(buttonRect.top, greaterThan(helpRect.bottom));
      expect(buttonRect.left, closeTo(16, 0.5));
      expect(buttonRect.right, closeTo(412 - 16, 0.5));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Desktop header keeps help and New request on the title row', (
    tester,
  ) async {
    size(tester, const Size(1000, 1400));
    final user = repo.userById('USR-038')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: RequestsPage(user: user)),
      ),
    );
    await tester.pumpAndSettle();

    final button = find.byKey(const ValueKey('newRequestButton'));
    expect(button, findsOneWidget);
    final buttonRect = tester.getRect(button);
    final titleRect = tester.getRect(find.text('Blood requests'));
    final helpRect = tester.getRect(find.byTooltip('What is this?'));

    // Both actions sit at the right of the title row, help then button.
    expect(titleRect.right, lessThanOrEqualTo(helpRect.left));
    expect(helpRect.right, lessThanOrEqualTo(buttonRect.left));
    expect(buttonRect.right, closeTo(1000 - 24, 0.5));
    expect(buttonRect.top, lessThan(titleRect.bottom));
    expect(buttonRect.bottom, greaterThan(titleRect.top));
    // Compact, not stretched across the row (the test font is wider than the
    // real one, so the label sets the width here).
    expect(buttonRect.width, lessThan(320));
    expect(buttonRect.width, lessThan((1000 - 48) / 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Drive dialog Map view hands the drive to the map callback', (
    tester,
  ) async {
    size(tester, const Size(900, 1400));
    final user = repo.userById('USR-001')!;
    final openedTabs = <int>[];
    final openedDrives = <BloodDrive>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(
          body: DiscoverPage(
            user: user,
            onNavigate: openedTabs.add,
            onOpenDriveMap: openedDrives.add,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final expected = repo.drives.firstWhere((d) => d.status != 'Completed');
    final details = find.text('Drive details').first;
    await tester.ensureVisible(details);
    await tester.pumpAndSettle();
    await tester.tap(details);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Map view'));
    await tester.pumpAndSettle();
    expect(find.text('Map view'), findsNothing);
    expect(openedDrives.map((d) => d.id), [expected.id]);
    expect(openedTabs, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Map view on a Home drive opens Community on Drives with the drive picked',
    (tester) async {
      size(tester, const Size(412, 880));
      final tiles = DigosVectorMap.tilesEnabled;
      DigosVectorMap.tilesEnabled = false;
      addTearDown(() => DigosVectorMap.tilesEnabled = tiles);
      final user = repo.userById('USR-001')!;
      repo.signIn(user);
      await tester.pumpWidget(donorShell(user));
      await tester.pumpAndSettle();
      await startPastIntro(tester);

      final drive = repo.drives.firstWhere((d) => d.status != 'Completed');
      final details = find.text('Drive details').first;
      await tester.ensureVisible(details);
      await tester.pumpAndSettle();
      await tester.tap(details);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Map view'));
      await tester.pumpAndSettle();

      // The shell switched to Community; the map is on its Drives tab.
      final page = find.byType(FindDonorPage);
      expect(page, findsOneWidget);
      expect(find.byType(DiscoverPage), findsNothing);
      final segmented = tester.widget<SegmentedButton<int>>(
        find.descendant(of: page, matching: find.byType(SegmentedButton<int>)),
      );
      expect(segmented.selected, {2});
      expect(find.text('Drives in ${drive.barangay}'), findsOneWidget);

      // The picked drive's card is highlighted and marked as selected.
      final badge = find.text('Selected on map');
      expect(badge, findsOneWidget);
      final card = find.ancestor(of: badge, matching: find.byType(SurfaceCard));
      expect(card, findsOneWidget);
      expect(tester.widget<SurfaceCard>(card).highlighted, isTrue);
      expect(
        find.descendant(of: card, matching: find.text(drive.title)),
        findsOneWidget,
      );

      // Only that drive's map pin is ringed and drawn on top.
      final pane = tester.widget<DigosMapPane>(
        find.descendant(of: page, matching: find.byType(DigosMapPane)),
      );
      final ringed = pane.drives.where((d) => d.highlighted).toList();
      expect(ringed.map((d) => d.title), [drive.title]);
      expect(find.byKey(const ValueKey('highlightedDrivePin')), findsOneWidget);
      expect(pane.controller.camera.zoom, greaterThan(14));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'A handed-off drive far down the Drives list is highlighted and scrolled into view',
    (tester) async {
      size(tester, const Size(1000, 560));
      final tiles = DigosVectorMap.tilesEnabled;
      DigosVectorMap.tilesEnabled = false;
      addTearDown(() => DigosVectorMap.tilesEnabled = tiles);
      final donor = repo.userById('USR-001')!;
      final last = repo.drives
          .where((d) => d.status != 'Completed')
          .toList()
          .last;
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(
            body: FindDonorPage(
              user: donor,
              focusDriveId: last.id,
              focusDriveToken: 1,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final badge = find.text('Selected on map');
      expect(badge, findsOneWidget);
      final card = find.ancestor(of: badge, matching: find.byType(SurfaceCard));
      expect(tester.widget<SurfaceCard>(card).highlighted, isTrue);
      expect(
        find.descendant(of: card, matching: find.text(last.title)),
        findsOneWidget,
      );
      expect(find.text('Drives in ${last.barangay}'), findsOneWidget);
      expect(find.byKey(const ValueKey('highlightedDrivePin')), findsOneWidget);

      // The card was scrolled into the visible part of the drives list.
      final list = find.ancestor(of: card, matching: find.byType(ListView));
      expect(list, findsOneWidget);
      final listRect = tester.getRect(list);
      final cardRect = tester.getRect(card);
      expect(cardRect.top, greaterThanOrEqualTo(listRect.top - 0.5));
      expect(cardRect.bottom, lessThanOrEqualTo(listRect.bottom + 0.5));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Open welcome guide then Start exploring returns Home and replays the tutorials',
    (tester) async {
      size(tester, const Size(412, 880));
      final tiles = DigosVectorMap.tilesEnabled;
      DigosVectorMap.tilesEnabled = false;
      addTearDown(() => DigosVectorMap.tilesEnabled = tiles);
      final user = repo.userById('USR-001')!;
      repo.signIn(user);
      await tester.pumpWidget(donorShell(user));
      await tester.pumpAndSettle();
      await startPastIntro(tester);
      expect(repo.hasSeenTabTour(user.id, 'tab:home'), isTrue);

      // Account menu → About & Help → Open welcome guide.
      await tester.tap(find.byTooltip('Account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('About & Help').last);
      await tester.pumpAndSettle();
      expect(find.byType(AboutHelpPage), findsOneWidget);
      final open = find.byKey(const ValueKey('openWelcomeGuide'));
      await tester.ensureVisible(open);
      await tester.pumpAndSettle();
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(find.text('Welcome, ${user.alias}'), findsOneWidget);

      await tester.tap(find.text('Start exploring'));
      await tester.pumpAndSettle();

      // Back on the shell's Home tab with the Home tutorial bubble again.
      expect(find.byType(AboutHelpPage), findsNothing);
      expect(find.text('Upcoming blood drives'), findsOneWidget);
      expect(find.text('TUTORIAL · HOME'), findsOneWidget);
      expect(repo.hasSeenTabTour(user.id, 'tab:home'), isFalse);
      expect(repo.hasSeenTabTour(user.id, 'tab:community'), isFalse);
      expect(repo.hasSeenTabTour(user.id, 'welcome'), isTrue);
      expect(repo.userById(user.id)!.onboardingCompleted, isTrue);

      // Other tabs show their tip again on the next visit.
      await tester.tap(find.byKey(const ValueKey('tabTipGotIt')));
      await tester.pumpAndSettle();
      expect(find.text('TUTORIAL · HOME'), findsNothing);
      expect(repo.hasSeenTabTour(user.id, 'tab:home'), isTrue);
      final community = find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Community'),
      );
      await tester.tap(community);
      await tester.pumpAndSettle();
      expect(find.text('TUTORIAL · COMMUNITY'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Open welcome guide only replays the tour when Start exploring is pressed',
    (tester) async {
      size(tester, const Size(420, 900));
      final user = repo.userById('USR-001')!;
      repo.signIn(user);
      repo.markTabTourSeen(user.id, 'welcome');
      var replayed = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(
            body: AboutHelpPage(onReplayTutorials: () => replayed++),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final open = find.byKey(const ValueKey('openWelcomeGuide'));
      expect(open, findsOneWidget);

      // Closing the guide with Skip tutorial stays on About & Help.
      await tester.ensureVisible(open);
      await tester.pumpAndSettle();
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(find.text('Welcome, ${user.alias}'), findsOneWidget);
      final skip = find.byKey(const ValueKey('welcomeSkipTips'));
      await tester.ensureVisible(skip);
      await tester.pumpAndSettle();
      await tester.tap(skip);
      await tester.pumpAndSettle();
      expect(replayed, 0);
      expect(find.byType(AboutHelpPage), findsOneWidget);

      // Start exploring asks the shell to replay the tutorials.
      await tester.ensureVisible(open);
      await tester.pumpAndSettle();
      await tester.tap(open);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start exploring'));
      await tester.pumpAndSettle();
      expect(replayed, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'A hairline separates the Home shortcuts from the story filters',
    (tester) async {
      size(tester, const Size(420, 1400));
      final user = repo.userById('USR-001')!;
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(
            body: DiscoverPage(
              user: user,
              onNavigate: (_) {},
              onOpenHelp: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      var shortcutsBottom = 0.0;
      for (final label in const [
        'View blood requests',
        'Find a donor',
        'Find a drive',
        'Need a guide? About & Help',
      ]) {
        final button = find.ancestor(
          of: find.text(label),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
        );
        expect(button, findsOneWidget, reason: label);
        final rect = tester.getRect(button);
        if (rect.bottom > shortcutsBottom) shortcutsBottom = rect.bottom;
      }
      final firstChip = tester.getRect(find.byType(ChoiceChip).first);
      final dividers = find.byType(Divider);
      final between = <Rect>[
        for (var i = 0; i < dividers.evaluate().length; i++)
          tester.getRect(dividers.at(i)),
      ].where((r) => r.top >= shortcutsBottom && r.bottom <= firstChip.top);
      expect(between, hasLength(1));
      final line = between.single;
      expect(line.left, closeTo(16, 0.5));
      expect(line.right, closeTo(420 - 16, 0.5));
      expect(line.height, 1);
      // Even 16 px gaps above and below the hairline.
      expect(line.top - shortcutsBottom, closeTo(16, 1.5));
      expect(firstChip.top - line.bottom, closeTo(16, 1.5));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Desktop visit planner lays the steps out in two columns without numbers',
    (tester) async {
      size(tester, const Size(1100, 1600));
      final user = repo.userById('USR-001')!;
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: DiscoverPage(user: user)),
        ),
      );
      await tester.pumpAndSettle();

      final title = find.text('Plan your donation visit');
      await tester.ensureVisible(title);
      await tester.pumpAndSettle();
      final card = find.ancestor(of: title, matching: find.byType(SurfaceCard));
      expect(card, findsOneWidget);
      // The old 1–4 number circles are gone; each step leads with an icon.
      for (final number in const ['1', '2', '3', '4']) {
        expect(
          find.descendant(of: card, matching: find.text(number)),
          findsNothing,
          reason: number,
        );
      }
      Finder inCard(Finder f) => find.descendant(of: card, matching: f);
      final step1 = tester.getRect(inCard(find.text('Bring a valid ID')));
      final step2 = tester.getRect(
        inCard(find.text('Eat a light meal and drink water')),
      );
      final step3 = tester.getRect(inCard(find.text('Allow about 45 minutes')));
      final step4 = tester.getRect(inCard(find.text('Book a slot first')));

      // 2 × 2 grid: steps 1–2 share the first row, steps 3–4 the second.
      expect((step1.top - step2.top).abs(), lessThan(2));
      expect((step3.top - step4.top).abs(), lessThan(2));
      expect(step3.top, greaterThan(step1.bottom));
      expect(step1.left, lessThan(step2.left));
      expect(step3.left, lessThan(step4.left));

      // Both actions share the heading row, to the right of the title.
      final book = find.ancestor(
        of: inCard(find.text('Book a slot')),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      );
      final learn = find.ancestor(
        of: inCard(find.text('Learn more')),
        matching: find.byWidgetPredicate((w) => w is OutlinedButton),
      );
      expect(book, findsOneWidget);
      expect(learn, findsOneWidget);
      final titleRect = tester.getRect(title);
      final bookRect = tester.getRect(book);
      final learnRect = tester.getRect(learn);
      expect(bookRect.left, greaterThan(titleRect.right));
      expect(bookRect.top, lessThan(titleRect.bottom));
      expect((bookRect.center.dy - learnRect.center.dy).abs(), lessThan(2));
      expect(bookRect.right, lessThanOrEqualTo(learnRect.left));
      expect(learnRect.right, lessThanOrEqualTo(tester.getRect(card).right));
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'Server state restores all collections and each PDF report renders',
    () async {
      final snapshot = repo.exportState();
      final data = jsonEncode(snapshot);
      repo.loadState(jsonDecode(data));
      expect(jsonEncode(repo.exportState()), data);
      for (final report in StudyReport.values) {
        final bytes = await buildReport(report, PdfPageFormat.a4, repo);
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
        expect(bytes.length, greaterThan(1000));
      }
    },
  );
}
