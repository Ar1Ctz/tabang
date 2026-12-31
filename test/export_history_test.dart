import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabang/core/models.dart';
import 'package:tabang/core/repository.dart';
import 'package:tabang/screens/shared/profile_page.dart';
import 'package:tabang/theme.dart';
import 'package:tabang/screens/admin/donor_register_page.dart';
import 'package:tabang/widgets/tabang_pdf_preview_page.dart';

import '../server/actions.dart';

void main() {
  final repo = TabangRepository.instance;
  setUp(repo.resetForTesting);

  test('private exports do not cross members or reach staff after reload', () {
    final members = repo.users
        .where((u) => !u.role.isAdminSide)
        .take(2)
        .toList();
    final staff = repo.userById('USR-010')!;
    for (final user in members) {
      repo.currentUser = user;
      expect(
        repo.logDocumentExport(
          source: ExportSource.profile,
          action: ExportAction.print,
          fileName: 'profile.pdf',
          paper: PrintPaper.a5,
          landscape: true,
        ),
        isTrue,
      );
      expect(repo.staffExports, isEmpty);
    }
    repo.currentUser = staff;
    repo.logDocumentExport(
      source: ExportSource.inventory,
      action: ExportAction.download,
      fileName: 'inventory.pdf',
      paper: PrintPaper.legal,
      landscape: false,
    );
    repo.logRegisterExport(
      format: RegisterExportFormat.pdf,
      fileName: 'record.pdf',
      rowCount: 1,
      paper: PrintPaper.tabloid,
      landscape: false,
    );
    final snapshot = repo.exportState();
    repo.resetForTesting();
    repo.loadState(snapshot, userId: staff.id);
    expect(repo.staffExports.length, 2);
    expect(repo.registerExports.single.layoutLabel, 'Tabloid · Portrait');
    expect(repo.viewFor(staff)['personalExports'], isEmpty);
    for (final member in members) {
      final payload = repo.viewFor(member);
      expect(payload['registerExports'], isEmpty);
      final personal = payload['personalExports'] as List;
      expect(personal.single['exportedById'], member.id);
      expect(personal.single['action'], 'print');
    }
  });

  testWidgets(
    'My exports filters by actor; staff report links replay saved rows or identify current data',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final staff = repo.userById('USR-010')!;
      final other = repo.userById('USR-011')!;
      final at = DateTime(2026, 12, 30, 12, 1, 15, 234, 567);
      final name = tabangExportFileName('Stock summary', at);
      expect(name, 'tabang-stock-summary-2026-12-30-120115-234567.pdf');
      repo.currentUser = other;
      repo.logDocumentExport(
        source: ExportSource.stock,
        action: ExportAction.print,
        fileName: 'TABANG-summary.pdf',
        paper: PrintPaper.a4,
        landscape: false,
      );
      repo.currentUser = staff;
      final archived = ReportSnapshot(at, [
        ['A+', for (final _ in BloodComponent.values) '0', '0'],
      ]);
      applyCommand(repo, staff, 'logDocumentExport', {
        'userId': staff.id,
        'source': 'stock',
        'action': 'download',
        'fileName': name,
        'paper': 'tabloid',
        'landscape': true,
        'reportSnapshot': archived.toJson(),
      });
      final state = repo.exportState();
      repo.loadState(state, userId: staff.id);
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: DonorRegisterPage(user: staff)),
        ),
      );
      final mine = find.text('My exports');
      await tester.ensureVisible(mine);
      await tester.pumpAndSettle();
      await tester.tap(mine);
      await tester.pumpAndSettle();
      expect(find.text('TABANG-summary.pdf'), findsNothing);
      expect(find.text(name), findsOneWidget);
      Future<TabangPdfPreviewPage> open(String file) async {
        final link = find.text(file);
        await tester.ensureVisible(link);
        await tester.pumpAndSettle();
        await tester.tap(link);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        return tester.widget<TabangPdfPreviewPage>(
          find.byType(TabangPdfPreviewPage),
        );
      }

      final replay = await open(name);
      expect(replay.reportSnapshot!.rows, archived.rows);
      expect(replay.fileName, name);
      expect(replay.initialPaper, PrintPaper.tabloid);
      expect(replay.initialLandscape, isTrue);
      await tester.pageBack();
      await tester.pumpAndSettle();
      final all = find.text('All staff');
      await tester.ensureVisible(all);
      await tester.pumpAndSettle();
      await tester.tap(all);
      await tester.pumpAndSettle();
      final legacy = await open('TABANG-summary.pdf');
      expect(legacy.title, contains('Current data'));
      expect(legacy.reportSnapshot!.rows.length, BloodType.values.length);
      expect(repo.staffExports.length, 2);
      await tester.pump(const Duration(minutes: 21));
    },
  );

  test('API rejects forged ownership, staff categories and unknown paper', () {
    final member = repo.users.firstWhere((u) => !u.role.isAdminSide);
    repo.currentUser = member;
    for (final invalid in [
      {'userId': 'USR-010'},
      {'source': 'inventory'},
      {'paper': 'unknown'},
    ]) {
      expect(
        () => applyCommand(repo, member, 'logDocumentExport', {
          'userId': member.id,
          'source': 'profile',
          'fileName': 'profile.pdf',
          'action': 'download',
          'paper': 'letter',
          'landscape': false,
          ...invalid,
        }),
        throwsA(anything),
      );
    }
    expect(repo.personalExports, isEmpty);
  });

  testWidgets(
    'member profile shows personal actions without attachment names',
    (tester) async {
      final member = repo.users.firstWhere((u) => !u.role.isAdminSide);
      repo.currentUser = member;
      repo.logDocumentExport(
        source: ExportSource.attachment,
        action: ExportAction.print,
        fileName: 'private-file.pdf',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: ProfilePage(user: member)),
        ),
      );
      await tester.pump();
      expect(find.text('My export history'), findsOneWidget);
      expect(find.text('Print requested · Original PDF'), findsOneWidget);
      expect(find.text('private-file.pdf'), findsNothing);
      expect(repo.personalExports.single.fileName, 'Request attachment.pdf');
    },
  );
}
