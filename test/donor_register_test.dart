import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabang/core/donor_register_export.dart';
import 'package:tabang/core/models.dart';
import 'package:tabang/core/repository.dart';
import 'package:tabang/screens/admin/donor_register_page.dart';
import 'package:tabang/screens/admin/operations_workspace_page.dart';
import 'package:tabang/theme.dart';
import 'package:tabang/widgets/common.dart';
import 'package:tabang/widgets/digos_vector_map.dart';
import 'package:tabang/widgets/tabang_pdf_preview_page.dart';

/// Register export files written to the Downloads folder (or the working
/// directory when there is none, which is where desktop downloads go).
List<String> _registerExportFiles() {
  final dirs = <Directory>[Directory.current];
  final home =
      Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
  if (home != null && home.isNotEmpty) {
    final downloads = Directory('$home${Platform.pathSeparator}Downloads');
    if (downloads.existsSync()) dirs.add(downloads);
  }
  return [
    for (final dir in dirs)
      ...dir
          .listSync()
          .whereType<File>()
          .map((file) => file.path)
          .where(
            (path) =>
                path.contains('tabang-donor-register-') &&
                (path.endsWith('.csv') ||
                    path.endsWith('.xlsx') ||
                    path.endsWith('.pdf')),
          ),
  ];
}

/// Lets a real file download started from the widget tree finish inside the
/// fake-async test zone. Each file write takes several real IO round trips,
/// and the fake zone only advances microtasks when the tester pumps, so pump
/// and real-time delays are alternated until the export settles.
Future<void> _finishExport(
  WidgetTester tester, {
  bool Function()? until,
}) async {
  for (var i = 0; i < 120; i++) {
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    if (until != null && until()) break;
  }
  await tester.pumpAndSettle();
}

/// Open the shared preview first. Its platform rasterizer stays pending here.
Future<void> _openDownloads(WidgetTester tester) async {
  final button = find.byKey(const ValueKey('registerExportPrint'));
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
  await tester.tap(find.byKey(const ValueKey('pdfPreviewDownload')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
}

Future<void> _downloadAs(WidgetTester tester, String format) async {
  await _openDownloads(tester);
  final option = find.byKey(ValueKey('previewDownload-$format'));
  await tester.tap(option);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
  await tester.pageBack();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
}

/// Removes export files written by a test without hiding a failed assertion
/// behind a Windows file lock.
void _removeNewExportFiles(List<String> filesBefore) {
  for (final path in _registerExportFiles()) {
    if (filesBefore.contains(path)) continue;
    try {
      File(path).deleteSync();
    } on FileSystemException {
      // The OS still holds the handle; the file is regenerated test output.
    }
  }
}

/// Small RFC 4180 reader for asserting on generated CSV in both directions.
List<List<String>> parseCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  var cell = StringBuffer();
  var inQuotes = false;
  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        cell.write(ch);
      }
    } else if (ch == '"') {
      inQuotes = true;
    } else if (ch == ',') {
      row.add(cell.toString());
      cell = StringBuffer();
    } else if (ch == '\r' && i + 1 < text.length && text[i + 1] == '\n') {
      row.add(cell.toString());
      cell = StringBuffer();
      rows.add(row);
      row = [];
      i++;
    } else {
      cell.write(ch);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) {
    row.add(cell.toString());
    rows.add(row);
  }
  return rows;
}

int _excelSerial(DateTime date) => DateTime.utc(
  date.year,
  date.month,
  date.day,
).difference(DateTime.utc(1899, 12, 30)).inDays;

void main() {
  final repo = TabangRepository.instance;

  setUp(repo.resetForTesting);
  tearDown(() => repo.currentUser = null);

  group('Donor register ledger', () {
    test('seeds one deterministic ledger in step with donor accounts', () {
      final register = repo.donationRegister;
      expect(register, isNotEmpty);

      final expectedCount = repo.users
          .where(
            (u) =>
                u.role == UserRole.donor &&
                u.lastDonationDate != null &&
                u.totalDonations > 0,
          )
          .fold<int>(0, (sum, u) => sum + u.totalDonations.clamp(1, 60));
      expect(register.length, expectedCount);

      // Newest first, globally and per donor.
      for (var i = 1; i < register.length; i++) {
        expect(
          register[i - 1].donatedAt.isBefore(register[i].donatedAt),
          isFalse,
        );
      }

      final byDonor = <String, List<DonationRegisterEntry>>{};
      for (final entry in register) {
        expect(entry.id, matches(RegExp(r'^DON-REG-\d{4}$')));
        expect(entry.donorNumber, matches(RegExp(r'^PRC8002-26\d{6}$')));
        expect(entry.donorNumber.length, 16);
        expect(entry.sex, anyOf('F', 'M'));
        expect(entry.remarks, 'NR');
        expect(entry.site, isNotEmpty);
        expect(entry.age, isNotNull);
        expect(entry.age!, greaterThanOrEqualTo(18));
        expect(entry.bloodType.label, isNotEmpty);
        expect(entry.component.code, isNotEmpty);
        expect(
          entry.siteKind,
          entry.site == 'Chapter walk-in'
              ? DonationSiteKind.walkIn
              : DonationSiteKind.drive,
        );
        expect(entry.address, endsWith('Digos City, Davao del Sur'));
        expect(entry.contact, isNotEmpty);
        byDonor.putIfAbsent(entry.donorId, () => []).add(entry);
      }

      // Donor numbers are stable per donor and unique across donors.
      final numbers = <String>{};
      for (final donor in byDonor.entries) {
        final donorNumber = donor.value.first.donorNumber;
        expect(donor.value.every((e) => e.donorNumber == donorNumber), isTrue);
        expect(numbers.add(donorNumber), isTrue);
      }

      // Ascending class/count codes, last row matching the donor account.
      for (final donor in byDonor.entries) {
        final rowsAsc = donor.value.reversed.toList();
        for (var i = 0; i < rowsAsc.length; i++) {
          expect(rowsAsc[i].statusCode, donationCountCode(i + 1));
          if (i == 0) {
            expect(rowsAsc[i].donorClass, 'NEW');
          } else {
            final gap = rowsAsc[i].donatedAt
                .difference(rowsAsc[i - 1].donatedAt)
                .inDays;
            expect(
              rowsAsc[i].donorClass,
              gap <= 365 ? 'REGULAR' : 'NON-REGULAR',
            );
          }
        }
        final user = repo.userById(donor.key)!;
        final latest = donor.value.first;
        expect(latest.donatedAt, user.lastDonationDate);
        expect(latest.bloodType, user.bloodType);
        if (user.lastDonationComponent != null) {
          expect(latest.component, user.lastDonationComponent);
        }

        // History reads like a real donor: every visit is on or after the
        // account registration date, at least 84 days apart, and no donor
        // could have been under 18 at their first donation.
        final oldestFirst = donor.value.reversed.toList();
        expect(
          oldestFirst.first.donatedAt.isBefore(user.registeredOn),
          isFalse,
          reason: donor.key,
        );
        for (var i = 1; i < oldestFirst.length; i++) {
          final gap = oldestFirst[i].donatedAt
              .difference(oldestFirst[i - 1].donatedAt)
              .inDays;
          expect(gap, greaterThanOrEqualTo(84), reason: donor.key);
        }
      }

      // One visit per calendar day across the whole chapter, and no two
      // accounts share a full name.
      final visitDays = <String>{};
      for (final entry in register) {
        final day =
            '${entry.donatedAt.year}-${entry.donatedAt.month}-${entry.donatedAt.day}';
        expect(visitDays.add(day), isTrue, reason: day);
      }
      final names = repo.users
          .map((u) => u.fullName.trim().toLowerCase())
          .toList();
      expect(names.toSet().length, names.length);
    });

    test(
      'register rows stay 1:1 with the linked donor account after edits',
      () {
        final donorId = repo.users
            .where(
              (u) =>
                  u.role == UserRole.donor &&
                  (u.totalDonations) > 1 &&
                  u.lastDonationDate != null &&
                  u.birthDate != null,
            )
            .map((u) => u.id)
            .first;
        final account = repo.userById(donorId)!;
        final before = repo.donationRegister
            .where((e) => e.donorId == donorId)
            .toList();
        expect(before.length, account.totalDonations);
        expect(before.length, greaterThan(1));

        final newBirth = DateTime(
          account.birthDate!.year - 2,
          account.birthDate!.month,
          account.birthDate!.day,
        );
        repo.updateUser(
          account.copyWith(
            lastName: 'Zamora',
            phone: '+63 917 555 0142',
            barangay: 'Barangay Tres de Mayo',
            birthDate: newBirth,
          ),
        );

        final after = repo.donationRegister
            .where((e) => e.donorId == donorId)
            .toList();
        expect(after.length, before.length);
        expect(after.map((e) => e.id).toSet(), before.map((e) => e.id).toSet());
        for (final row in after) {
          expect(row.donorName, startsWith('ZAMORA, '));
          expect(row.contact, '+63 917 555 0142');
          expect(
            row.address,
            'Barangay Tres de Mayo, Digos City, Davao del Sur',
          );
          expect(row.bloodType, account.bloodType);
          expect(row.sex, before.first.sex);
          // Age is recomputed for each donation date, not copied once.
          var expectedAge =
              row.donatedAt.year -
              newBirth.year -
              (row.donatedAt.month < newBirth.month ||
                      (row.donatedAt.month == newBirth.month &&
                          row.donatedAt.day < newBirth.day)
                  ? 1
                  : 0);
          expect(row.age, expectedAge);
          // Donation facts are kept as recorded.
          final old = before.firstWhere((e) => e.id == row.id);
          expect(row.donatedAt, old.donatedAt);
          expect(row.component, old.component);
          expect(row.site, old.site);
          expect(row.donorNumber, old.donorNumber);
          expect(row.statusCode, old.statusCode);
          expect(row.donorClass, old.donorClass);
        }

        // The same edit is what the back-end snapshot exports.
        final exported = (repo.exportState()['donationRegister'] as List)
            .whereType<Map>()
            .where((row) => row['donorId'] == donorId)
            .toList();
        expect(exported.length, before.length);
        for (final row in exported) {
          expect(row['donorName'], startsWith('ZAMORA, '));
          expect(row['contact'], '+63 917 555 0142');
          expect(
            row['address'],
            'Barangay Tres de Mayo, Digos City, Davao del Sur',
          );
        }

        // Other donors' rows are untouched.
        final others = repo.donationRegister
            .where((e) => e.donorId != donorId)
            .toList();
        expect(others.any((e) => e.donorName.startsWith('ZAMORA, ')), isFalse);
      },
    );

    test('count codes follow 1ST, 1X…12X, then MULTIPLE', () {
      expect(donationCountCode(1), '1ST');
      expect(donationCountCode(2), '1X');
      expect(donationCountCode(3), '2X');
      expect(donationCountCode(12), '11X');
      expect(donationCountCode(13), '12X');
      expect(donationCountCode(14), 'MULTIPLE');
      expect(donationCountCode(40), 'MULTIPLE');
    });

    test('recording a donation appends a ledger row for a new donor', () {
      repo.currentUser = repo.userById('USR-010');
      final before = repo.donationRegister.length;
      final first = DateTime(2026, 11, 2, 9, 30);
      repo.recordDonation(
        'USR-008',
        at: first,
        component: BloodComponent.platelets,
      );

      expect(repo.donationRegister.length, before + 1);
      final created = repo.donationRegister.firstWhere(
        (e) => e.donorId == 'USR-008',
      );
      expect(created.statusCode, '1ST');
      expect(created.donorClass, 'NEW');
      expect(created.donatedAt, first);
      expect(created.component, BloodComponent.platelets);
      expect(created.site, 'Chapter walk-in');
      expect(created.siteKind, DonationSiteKind.walkIn);
      expect(created.remarks, 'NR');
      expect(created.donorNumber, matches(RegExp(r'^PRC8002-26\d{6}$')));
      expect(repo.userById('USR-008')!.totalDonations, 1);
      expect(repo.userById('USR-008')!.lastDonationDate, first);

      // A second donation inside 365 days becomes 1X / REGULAR.
      final second = first.add(const Duration(days: 120));
      repo.recordDonation('USR-008', at: second);
      var rows = repo.donationRegister
          .where((e) => e.donorId == 'USR-008')
          .toList();
      expect(rows.length, 2);
      expect(rows.first.donatedAt, second);
      expect(rows.first.statusCode, '1X');
      expect(rows.first.donorClass, 'REGULAR');
      expect(rows.first.component, BloodComponent.platelets);
      expect(rows.last.statusCode, '1ST');
      expect(rows.last.donorClass, 'NEW');
      expect(rows.first.donorNumber, created.donorNumber);

      // A third donation after a long gap becomes 2X / NON-REGULAR.
      final third = second.add(const Duration(days: 400));
      repo.recordDonation(
        'USR-008',
        at: third,
        component: BloodComponent.wholeBlood,
      );
      rows = repo.donationRegister
          .where((e) => e.donorId == 'USR-008')
          .toList();
      expect(rows.length, 3);
      expect(rows[0].statusCode, '2X');
      expect(rows[0].donorClass, 'NON-REGULAR');
      expect(rows[1].statusCode, '1X');
      expect(rows[1].donorClass, 'REGULAR');
      expect(rows[2].statusCode, '1ST');
      expect(rows[2].donorClass, 'NEW');
      expect(repo.userById('USR-008')!.totalDonations, 3);
    });

    test('recording on an existing donor extends the same donor number', () {
      repo.currentUser = repo.userById('USR-010');
      final seeded = repo.users.firstWhere(
        (u) =>
            u.role == UserRole.donor &&
            u.totalDonations >= 2 &&
            u.lastDonationDate != null &&
            u.id != 'USR-008',
      );
      final prior = repo.donationRegister
          .where((e) => e.donorId == seeded.id)
          .toList();
      final donorNumber = prior.first.donorNumber;
      final oldTotal = seeded.totalDonations;
      final at = seeded.lastDonationDate!.add(const Duration(days: 60));

      repo.recordDonation(seeded.id, at: at);
      final rows = repo.donationRegister
          .where((e) => e.donorId == seeded.id)
          .toList();
      expect(rows.length, oldTotal + 1);
      expect(rows.first.donatedAt, at);
      expect(rows.first.donorNumber, donorNumber);
      expect(rows.first.statusCode, donationCountCode(oldTotal + 1));
      expect(rows.first.donorClass, 'REGULAR');
      expect(repo.userById(seeded.id)!.totalDonations, oldTotal + 1);
    });

    test('correcting the donation window updates the latest row only', () {
      repo.currentUser = repo.userById('USR-010');
      final first = DateTime(2026, 11, 2, 9, 30);
      repo.recordDonation('USR-008', at: first);
      final corrected = first.subtract(const Duration(days: 14));
      repo.updateDonationWindow(
        'USR-008',
        lastDonationDate: corrected,
        component: BloodComponent.packedRbc,
      );
      final rows = repo.donationRegister
          .where((e) => e.donorId == 'USR-008')
          .toList();
      expect(rows.length, 1);
      expect(rows.single.donatedAt, corrected);
      expect(rows.single.component, BloodComponent.packedRbc);
      expect(rows.single.statusCode, '1ST');
      expect(rows.single.donorClass, 'NEW');
      expect(repo.userById('USR-008')!.totalDonations, 1);
      expect(repo.userById('USR-008')!.lastDonationDate, corrected);

      // On a seeded multi-donation donor the row count stays the same and
      // the count/class columns are recomputed against the new date.
      final donor = repo.users.firstWhere(
        (u) =>
            u.role == UserRole.donor &&
            u.totalDonations >= 2 &&
            u.lastDonationDate != null,
      );
      final countBefore = repo.donationRegister
          .where((e) => e.donorId == donor.id)
          .length;
      final moved = donor.lastDonationDate!.add(const Duration(days: 5));
      repo.updateDonationWindow(
        donor.id,
        lastDonationDate: moved,
        component: BloodComponent.plasma,
      );
      final after = repo.donationRegister
          .where((e) => e.donorId == donor.id)
          .toList();
      expect(after.length, countBefore);
      expect(after.first.donatedAt, moved);
      expect(after.first.component, BloodComponent.plasma);
      expect(after.first.statusCode, donationCountCode(countBefore));
      expect(repo.userById(donor.id)!.totalDonations, donor.totalDonations);
    });
  });

  group('Register exports and back-end state', () {
    test('only chapter staff can log an export', () {
      expect(
        repo.logRegisterExport(
          format: RegisterExportFormat.pdf,
          fileName: 'tabang-donor-register-test.pdf',
          rowCount: 3,
          scope: 'All records',
        ),
        isFalse,
      );
      expect(repo.registerExports, isEmpty);

      repo.currentUser = repo.userById('USR-001');
      expect(
        repo.logRegisterExport(
          format: RegisterExportFormat.excel,
          fileName: 'tabang-donor-register-test.xlsx',
          rowCount: 3,
          scope: 'All records',
        ),
        isFalse,
      );
      expect(repo.registerExports, isEmpty);

      repo.currentUser = repo.userById('USR-010');
      expect(
        repo.logRegisterExport(
          format: RegisterExportFormat.excel,
          fileName: 'tabang-donor-register-a.xlsx',
          rowCount: 42,
          scope: 'All records',
        ),
        isTrue,
      );
      expect(
        repo.logRegisterExport(
          format: RegisterExportFormat.csv,
          fileName: 'tabang-donor-register-b.csv',
          rowCount: 7,
          scope: 'This month',
        ),
        isTrue,
      );
      expect(repo.registerExports.length, 2);
      final latest = repo.registerExports.first;
      expect(latest.id, 'REG-EXP-0002');
      expect(latest.format, RegisterExportFormat.csv);
      expect(latest.exportedById, 'USR-010');
      expect(latest.exportedByAlias, repo.userById('USR-010')!.alias);
      expect(latest.rowCount, 7);
      expect(latest.scope, 'This month');
      expect(latest.fileName, 'tabang-donor-register-b.csv');
      expect(repo.registerExports.last.id, 'REG-EXP-0001');
      expect(repo.registerExports.last.format, RegisterExportFormat.excel);
    });

    test('register and export history round-trip through the snapshot', () {
      repo.currentUser = repo.userById('USR-010');
      repo.recordDonation(
        'USR-008',
        at: DateTime(2026, 12, 1, 8),
        component: BloodComponent.plasma,
      );
      repo.logRegisterExport(
        format: RegisterExportFormat.pdf,
        fileName: 'tabang-donor-register-snap.pdf',
        rowCount: repo.donationRegister.length,
        scope: 'All records',
      );
      final state = repo.exportState();
      final registerBefore = jsonEncode(state['donationRegister']);
      final exportsBefore = jsonEncode(state['registerExports']);
      final nextRegister = state['nextRegister'];
      final nextExport = state['nextRegisterExport'];

      repo.resetForTesting();
      expect(repo.donationRegister.any((e) => e.donorId == 'USR-008'), isFalse);
      expect(repo.registerExports, isEmpty);

      repo.loadState(state, userId: 'USR-010');
      expect(
        jsonEncode(repo.exportState()['donationRegister']),
        registerBefore,
      );
      expect(jsonEncode(repo.exportState()['registerExports']), exportsBefore);
      expect(repo.exportState()['nextRegister'], nextRegister);
      expect(repo.exportState()['nextRegisterExport'], nextExport);
      expect(
        repo.donationRegister.any(
          (e) => e.donorId == 'USR-008' && e.component == BloodComponent.plasma,
        ),
        isTrue,
      );
      expect(
        repo.registerExports.single.fileName,
        'tabang-donor-register-snap.pdf',
      );

      repo.currentUser = repo.userById('USR-010');
      repo.logRegisterExport(
        format: RegisterExportFormat.csv,
        fileName: 'tabang-donor-register-next.csv',
        rowCount: 1,
        scope: 'All records',
      );
      expect(repo.registerExports.first.id, 'REG-EXP-0002');
    });

    test('snapshots saved before the register existed regenerate it', () {
      final state = repo.exportState();
      final seededCount = repo.donationRegister.length;
      state.remove('donationRegister');
      state.remove('registerExports');
      state.remove('nextRegister');
      state.remove('nextRegisterExport');

      repo.resetForTesting();
      repo.loadState(state);
      expect(repo.donationRegister.length, seededCount);
      expect(repo.registerExports, isEmpty);
      final ids = repo.donationRegister.map((e) => e.id).toSet();
      expect(ids.length, repo.donationRegister.length);
    });

    test('community views never receive the register or export history', () {
      repo.currentUser = repo.userById('USR-010');
      repo.logRegisterExport(
        format: RegisterExportFormat.csv,
        fileName: 'tabang-donor-register-private.csv',
        rowCount: 5,
        scope: 'All records',
      );
      final staff = repo.userById('USR-010')!;
      final donor = repo.userById('USR-001')!;
      final community = repo.userById('USR-009')!;

      final staffView = repo.viewFor(staff);
      expect(staffView['donationRegister'], isA<List<dynamic>>());
      expect((staffView['donationRegister'] as List).isNotEmpty, isTrue);
      expect((staffView['registerExports'] as List).length, 1);
      expect(staffView['nextRegister'], isA<int>());

      for (final viewer in [donor, community]) {
        final view = repo.viewFor(viewer);
        expect(view['donationRegister'], isEmpty);
        expect(view['registerExports'], isEmpty);
        expect(view['nextRegister'], 1);
        expect(view['nextRegisterExport'], 1);
      }
    });

    test('export history stores captured row ids and round-trips them', () {
      repo.currentUser = repo.userById('USR-010');
      final ids = repo.donationRegister.take(4).map((e) => e.id).toList();
      expect(
        repo.logRegisterExport(
          format: RegisterExportFormat.csv,
          fileName: 'tabang-donor-register-picked.csv',
          rowCount: ids.length,
          scope: 'Selected rows (4)',
          rowIds: ids,
        ),
        isTrue,
      );
      final record = repo.registerExports.single;
      expect(record.rowIds, ids);
      expect(record.scope, 'Selected rows (4)');
      expect(() => record.rowIds.add('DON-REG-9999'), throwsUnsupportedError);

      final state = repo.exportState();
      final encoded = (state['registerExports'] as List).single as Map;
      expect(encoded['rowIds'], ids);
      final before = jsonEncode(state['registerExports']);
      repo.resetForTesting();
      repo.loadState(state, userId: 'USR-010');
      expect(jsonEncode(repo.exportState()['registerExports']), before);
      final restored = repo.registerExports.single;
      expect(restored.rowIds, ids);
      expect(restored.rowCount, 4);
      expect(restored.scope, 'Selected rows (4)');
    });

    test('records saved before row snapshots load with no captured rows', () {
      repo.currentUser = repo.userById('USR-010');
      repo.logRegisterExport(
        format: RegisterExportFormat.pdf,
        fileName: 'tabang-donor-register-legacy.pdf',
        rowCount: 9,
        scope: 'All records',
      );
      final state = repo.exportState();
      for (final item in state['registerExports'] as List) {
        (item as Map).remove('rowIds');
      }
      repo.resetForTesting();
      repo.loadState(state, userId: 'USR-010');
      final legacy = repo.registerExports.single;
      expect(legacy.rowIds, isEmpty);
      expect(legacy.rowCount, 9);
      expect(legacy.scope, 'All records');
      expect(legacy.format, RegisterExportFormat.pdf);
      expect(legacy.exportedByAlias, isNotEmpty);
    });
  });

  group('Paper and spreadsheet outputs', () {
    test('CSV keeps A–AC order, quotes cells, guards formulas and phones', () {
      final base = repo.donationRegister.first;
      final tricky = base.copyWith(
        id: 'REG-999999',
        donorName: 'Cruz, Ana "AJ"',
        address: '=HYPERLINK("http://example.test")',
        contact: '+63 900 000 0000',
        site: 'Drive & Fair',
      );
      final rows = [tricky, ...repo.donationRegister.take(2)];
      final csv = buildDonorRegisterCsv(rows);
      expect(csv.endsWith('\r\n'), isTrue);
      final parsed = parseCsv(csv);
      expect(parsed.length, rows.length + 1);
      expect(parsed.first, donationRegisterColumns);
      // The shared contract has 29 columns; A–M stay the visit format and the
      // remaining columns are the linked account's current details.
      expect(RegisterColumn.values.length, 29);
      expect(donationRegisterColumns.length, 29);
      expect(parsed.first.first, 'Date');
      expect(parsed.first[12], 'Contact');
      expect(parsed.first.last, 'Suspension reason');
      for (final row in parsed) {
        expect(row.length, 29);
      }
      final first = parsed[1];
      expect(
        first[RegisterColumn.date.index],
        formatRegisterDate(tricky.donatedAt),
      );
      expect(first[RegisterColumn.donorName.index], 'Cruz, Ana "AJ"');
      // Leading "=" is neutralised with an apostrophe inside the quoted cell.
      expect(first[RegisterColumn.address.index], startsWith("'=HYPERLINK"));
      expect(first[RegisterColumn.contact.index], '+63 900 000 0000');
      expect(first[RegisterColumn.site.index], 'Drive & Fair');
      // The joined account is written with the row, not persisted twice.
      final account = base.account!;
      expect(first[RegisterColumn.alias.index], account.alias);
      expect(first[RegisterColumn.role.index], account.role.label);
      expect(first[RegisterColumn.status.index], account.status.label);
      expect(first[RegisterColumn.email.index], account.email);
      expect(
        first[RegisterColumn.registered.index],
        formatRegisterDate(account.registeredOn),
      );
      expect(
        first[RegisterColumn.weight.index],
        account.weightKg == null ? '' : account.weightKg!.toStringAsFixed(0),
      );
      // Seeded phone numbers starting with +63 stay verbatim.
      expect(parsed[2][RegisterColumn.contact.index], startsWith('+63'));
      expect(parsed[2][RegisterColumn.alias.index], isNotEmpty);
      expect(csv, contains('"Cruz, Ana ""AJ"""'));

      final minusFormula = base.copyWith(contact: '-2+3');
      final guarded = parseCsv(buildDonorRegisterCsv([minusFormula]));
      expect(guarded[1][RegisterColumn.contact.index], "'-2+3");
      final numericMinus = base.copyWith(contact: '-63 900');
      final guardedMinus = parseCsv(buildDonorRegisterCsv([numericMinus]))[1];
      expect(guardedMinus[RegisterColumn.contact.index], "'-63 900");
      // The contact allowance is about the text, not the column, so the
      // account's contacts obey it as well.
      for (final entry in repo.donationRegister) {
        final cells = parseCsv(buildDonorRegisterCsv([entry]))[1];
        expect(cells.length, 29);
        final phone = cells[RegisterColumn.contact.index];
        if (phone.startsWith('+63')) {
          expect(phone, entry.contact);
        } else if (phone.isNotEmpty && '=+-@'.contains(phone[0])) {
          expect(phone, startsWith("'"));
        }
      }

      final bytes = buildDonorRegisterCsvBytes(rows);
      expect(bytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
      expect(utf8.decode(bytes.sublist(3)), csv);
    });

    test('XLSX is a valid stored ZIP with the Donors sheet A–AC', () {
      final base = repo.donationRegister.first;
      final tricky = base.copyWith(
        id: 'REG-999998',
        donorName: 'Reyes, Bea <QA> & "Co"',
        site: 'Clinic <Drive>',
        siteKind: DonationSiteKind.walkIn,
      );
      final entries = [tricky, ...repo.donationRegister.take(2)];
      final bytes = buildDonorRegisterXlsxBytes(
        entries,
        generatedAt: DateTime(2026, 12, 28, 10, 15),
      );
      expect(bytes.sublist(0, 4), [0x50, 0x4B, 0x03, 0x04]);
      // End of central directory signature is present near the tail.
      final tail = bytes.sublist(bytes.length - 22);
      expect(tail.sublist(0, 4), [0x50, 0x4B, 0x05, 0x06]);
      final text = utf8.decode(bytes, allowMalformed: true);
      for (final part in [
        '[Content_Types].xml',
        '_rels/.rels',
        'xl/workbook.xml',
        'xl/_rels/workbook.xml.rels',
        'xl/styles.xml',
        'xl/worksheets/sheet1.xml',
      ]) {
        expect(text, contains(part));
      }
      expect(text, contains('<sheet name="Donors" sheetId="1" r:id="rId1"/>'));
      expect(text, contains('<pane ySplit="1" topLeftCell="A2"'));
      final lastRow = entries.length + 1;
      // Column 29 is AC; the range grows with the shared column contract.
      expect(text, contains('<dimension ref="A1:AC$lastRow"/>'));
      expect(text, contains('<autoFilter ref="A1:AC$lastRow"/>'));
      expect(text, isNot(contains('A1:M$lastRow')));
      expect(text, contains('orientation="landscape"'));
      // Header cells are styled inline strings in row 1, one per column.
      expect(text, contains('r="A1" s="1" t="inlineStr"'));
      expect(text, contains('>Date</t>'));
      expect(text, contains('>Donor name</t>'));
      expect(text, contains('>Contact</t>'));
      expect(text, contains('r="AC1" s="1" t="inlineStr"'));
      expect(text, contains('>Suspension reason</t>'));
      // Escaped free-text cells and real date serials.
      expect(text, contains('Reyes, Bea &lt;QA&gt; &amp; &quot;Co&quot;'));
      expect(text, contains('Clinic &lt;Drive&gt;'));
      final serial = DateTime.utc(
        base.donatedAt.year,
        base.donatedAt.month,
        base.donatedAt.day,
      ).difference(DateTime.utc(1899, 12, 30)).inDays;
      expect(text, contains('<c r="A2" s="3"><v>$serial</v></c>'));
      // Drive rows use green fill style 5, walk-in rows blue style 6.
      expect(text, contains('r="H2" s="6" t="inlineStr"'));
      final driveRow = entries.indexWhere(
        (e) => e.siteKind == DonationSiteKind.drive,
      );
      if (driveRow >= 0) {
        final ref = 'H${driveRow + 2}';
        expect(text, contains('r="$ref" s="5" t="inlineStr"'));
      }
      // Joined account columns share the row: N alias, O role, P status,
      // Q email, R registered date serial, S birth date serial, T weight.
      final account = base.account!;
      expect(text, contains('>${account.alias}</t>'));
      expect(text, contains('>${account.role.label}</t>'));
      expect(text, contains('>${account.status.label}</t>'));
      expect(text, contains('>${account.email}</t>'));
      expect(text, contains('r="N2"'));
      expect(text, contains('r="O2"'));
      expect(text, contains('r="P2"'));
      expect(text, contains('r="Q2"'));
      expect(
        text,
        contains(
          '<c r="R2" s="3"><v>${_excelSerial(account.registeredOn)}</v></c>',
        ),
      );
      expect(text, contains('<c r="T2" s="4"><v>${account.weightKg}</v></c>'));
      // 29 width entries, one per column.
      for (final (i, column) in RegisterColumn.values.indexed) {
        expect(
          text,
          contains(
            '<col min="${i + 1}" max="${i + 1}" width="${column.excelWidth}" customWidth="1"/>',
          ),
        );
      }
      expect(
        text,
        contains('<numFmt numFmtId="164" formatCode="mm/dd/yyyy"/>'),
      );
      expect(text, contains('FFB3261E'));
      expect(text, contains('FF00B050'));
      expect(text, contains('FF00B0F0'));
    });

    test('PDF builds a landscape register with synthetic data', () async {
      final rows = repo.donationRegister.take(4).toList();
      final bytes = await buildDonorRegisterPdfBytes(
        rows,
        scope: 'All records',
        generatedAt: DateTime(2026, 12, 28, 10, 15),
      );
      expect(bytes.length, greaterThan(1000));
      expect(latin1.decode(bytes.sublist(0, 5)), '%PDF-');
      final tail = latin1.decode(
        bytes.sublist(bytes.length - 32 > 0 ? bytes.length - 32 : 0),
      );
      expect(tail, contains('%%EOF'));

      // Empty scope still produces a readable document.
      final empty = await buildDonorRegisterPdfBytes(const []);
      expect(latin1.decode(empty.sublist(0, 5)), '%PDF-');
    });

    test('file names and dates are standardised', () {
      final at = DateTime(2026, 12, 28, 9, 5);
      expect(formatRegisterDate(at), '12/28/2026');
      expect(
        registerExportFileName(RegisterExportFormat.pdf, at: at),
        'tabang-donor-register-2026-12-28-090500-000000.pdf',
      );
      expect(
        registerExportFileName(RegisterExportFormat.excel, at: at),
        'tabang-donor-register-2026-12-28-090500-000000.xlsx',
      );
      expect(
        registerExportFileName(RegisterExportFormat.csv, at: at),
        'tabang-donor-register-2026-12-28-090500-000000.csv',
      );
    });
  });

  group('Donor register page', () {
    Future<void> render(WidgetTester tester, Widget screen, Size size) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: screen),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('renders metrics, progress, ledger and history on desktop', (
      tester,
    ) async {
      repo.currentUser = repo.userById('USR-010');
      final staff = repo.currentUser!;
      repo.logRegisterExport(
        format: RegisterExportFormat.pdf,
        fileName: 'tabang-donor-register-first.pdf',
        rowCount: 12,
        scope: 'All records',
      );
      repo.logRegisterExport(
        format: RegisterExportFormat.excel,
        fileName: 'tabang-donor-register-second.xlsx',
        rowCount: 4,
        scope: 'This month',
      );
      final total = repo.donationRegister.length;
      final donors = repo.donationRegister.map((e) => e.donorId).toSet().length;
      final firstTime = repo.donationRegister
          .where((e) => e.donorClass == 'NEW')
          .length;

      await render(
        tester,
        DonorRegisterPage(user: staff),
        const Size(1280, 1000),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Donor register'), findsOneWidget);
      expect(find.byKey(const ValueKey('donorRegisterHelp')), findsOneWidget);
      expect(find.byKey(const ValueKey('registerExportPrint')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('registerExportDownload')),
        findsNothing,
      );
      // The old labelled buttons are gone: the header carries icons only.
      expect(find.text('Print / PDF'), findsNothing);
      expect(find.text('Excel'), findsNothing);
      expect(find.text('CSV'), findsNothing);
      expect(find.text('Donation log'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('registerView-visits')),
          matching: find.text('Donations'),
        ),
        findsOneWidget,
      );
      expect(find.text('Export history'), findsOneWidget);
      expect(find.text('Register progress'), findsOneWidget);
      expect(find.text('Last 6 months'), findsOneWidget);
      expect(find.text('Donor classes'), findsOneWidget);
      expect(find.text('Usable units by blood type'), findsOneWidget);
      expect(
        find.text(
          'Bags on hand, same as Blood Bank and staff Inventory. '
          '${repo.availableUnits.length} usable of ${repo.units.length} unit '
          'records.',
        ),
        findsOneWidget,
      );
      // Stock panel reads the same inventory counts staff see.
      for (final type in BloodType.values) {
        expect(
          find.descendant(
            of: find.byKey(ValueKey('registerUnitCount-${type.label}')),
            matching: find.text('${repo.unitsOfType(type)}'),
          ),
          findsOneWidget,
          reason: type.label,
        );
      }
      expect(
        find.text('Tap a marked heading to filter or sort.'),
        findsOneWidget,
      );
      expect(find.textContaining('Columns A–M'), findsNothing);
      expect(find.textContaining('exports use'), findsNothing);

      String metricText(String key) => tester
          .widgetList<Text>(
            find.descendant(
              of: find.byKey(ValueKey('registerMetric$key')),
              matching: find.byType(Text),
            ),
          )
          .map((text) => text.data ?? '')
          .firstWhere((data) => RegExp(r'^\d+$').hasMatch(data));
      expect(metricText('Total'), '$total');
      expect(metricText('Donors'), '$donors');
      expect(metricText('Exports'), '2');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('registerMetricTotal')),
          matching: find.text(
            '$firstTime first-time · ${repo.donationRegister.where((e) => e.donorClass == 'REGULAR').length} regular',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('registerMetricDonors')),
          matching: find.text(
            '$donors of ${repo.donors.length} donor accounts',
          ),
        ),
        findsOneWidget,
      );

      // Visit-detail headings and at least the latest ledger row are built.
      // The account columns live in their own view, not as 29 squeezed cells.
      for (final column in RegisterView.visits.columns) {
        expect(find.text(column.label), findsWidgets, reason: column.label);
      }
      expect(find.text('Alias'), findsNothing);
      expect(
        find.byKey(ValueKey('registerRow-${repo.donationRegister.first.id}')),
        findsOneWidget,
      );

      // History newest first, with file names and row counts.
      expect(
        find.byKey(const ValueKey('registerExport-REG-EXP-0002')),
        findsOneWidget,
      );
      expect(find.text('tabang-donor-register-second.xlsx'), findsOneWidget);
      expect(find.text('Excel · 4 rows · This month'), findsOneWidget);
      expect(find.text('tabang-donor-register-first.pdf'), findsOneWidget);
      expect(find.text('PDF · 12 rows · All records'), findsOneWidget);
      final newest = tester.getTopLeft(
        find.byKey(const ValueKey('registerExport-REG-EXP-0002')),
      );
      final older = tester.getTopLeft(
        find.byKey(const ValueKey('registerExport-REG-EXP-0001')),
      );
      expect(newest.dy, lessThan(older.dy));
    });

    /// Opens the sort/filter menu of a register column heading.
    Future<void> openColumn(WidgetTester tester, String name) async {
      final header = find.byKey(ValueKey('registerCol-$name'));
      await tester.ensureVisible(header);
      await tester.pumpAndSettle();
      await tester.tap(header);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
    }

    Future<void> closeColumn(WidgetTester tester) async {
      final close = find.byKey(const ValueKey('registerColumnMenuClose'));
      await tester.ensureVisible(close);
      await tester.pumpAndSettle();
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
    }

    testWidgets(
      'phone column menu fits its contents and respects the keyboard',
      (tester) async {
        repo.currentUser = repo.userById('USR-010');
        await render(
          tester,
          DonorRegisterPage(user: repo.currentUser!),
          const Size(375, 812),
        );
        expect(find.text('Select this page (25)'), findsOneWidget);
        await openColumn(tester, 'donorName');
        final sheet = find.byType(BottomSheet);
        final field = find.byKey(const ValueKey('registerColumnSearch'));
        final bounds = tester.getRect(sheet);
        expect(bounds.bottom, closeTo(812, 1));
        expect(bounds.height, lessThan(450));
        expect(bounds.bottom - tester.getBottomLeft(field).dy, lessThan(128));
        await tester.tap(field);
        tester.view.viewInsets = const FakeViewPadding(bottom: 500);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        expect(tester.getBottomLeft(field).dy, lessThanOrEqualTo(312));
        expect(tester.takeException(), isNull);
        await closeColumn(tester);
      },
    );

    testWidgets(
      'column heading checklist filters rows and Clear filters resets them',
      (tester) async {
        repo.currentUser = repo.userById('USR-010');
        final staff = repo.currentUser!;
        final filesBefore = _registerExportFiles();
        addTearDown(() => _removeNewExportFiles(filesBefore));
        await render(
          tester,
          DonorRegisterPage(user: staff),
          const Size(1280, 1400),
        );
        final all = repo.donationRegister;

        // Class → NEW from the Class heading checklist.
        final newRows = all.where((e) => e.donorClass == 'NEW').toList();
        expect(newRows, isNotEmpty);
        expect(newRows.length, lessThan(all.length));
        await openColumn(tester, 'donorClass');
        // The option counts ignore the column's own filter, so New still
        // shows how many rows picking it would leave.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('registerColOption-donorClass-NEW')),
            matching: find.text('${newRows.length}'),
          ),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey('registerColOption-donorClass-NEW')),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await closeColumn(tester);
        expect(find.text('${newRows.length} rows'), findsOneWidget);
        expect(find.widgetWithText(StatusPill, 'Class: NEW'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('registerClearFilters')),
          findsOneWidget,
        );
        final otherRow = all.firstWhere((e) => e.donorClass != 'NEW');
        expect(
          find.byKey(ValueKey('registerRow-${otherRow.id}')),
          findsNothing,
        );

        // Blood type checklist narrows the remaining rows further.
        final typeCounts = <BloodType, int>{};
        for (final entry in newRows) {
          typeCounts[entry.bloodType] = (typeCounts[entry.bloodType] ?? 0) + 1;
        }
        final topType = typeCounts.entries
            .reduce((a, b) => a.value >= b.value ? a : b)
            .key;
        final both = newRows.where((e) => e.bloodType == topType).toList();
        await openColumn(tester, 'bloodType');
        await tester.tap(
          find.byKey(ValueKey('registerColOption-bloodType-${topType.label}')),
        );
        await tester.pumpAndSettle();
        await closeColumn(tester);
        expect(find.text('${both.length} rows'), findsOneWidget);
        expect(
          find.widgetWithText(StatusPill, 'Blood type: ${topType.label}'),
          findsOneWidget,
        );
        expect(find.widgetWithText(StatusPill, 'Class: NEW'), findsOneWidget);

        // Exporting logs the active filters as its scope and the filtered
        // rows in the order shown. CSV is chosen from the Download menu.
        await _downloadAs(tester, 'csv');
        await _finishExport(tester, until: () => repo.staffExports.isNotEmpty);
        expect(tester.takeException(), isNull);
        final logged = repo.registerExports.first;
        expect(logged.format, RegisterExportFormat.csv);
        expect(logged.scope, 'Blood type: ${topType.label} · Class: NEW');
        expect(logged.rowCount, both.length);
        expect(logged.rowIds, both.map((e) => e.id).toList());
        expect(logged.scope.length, lessThanOrEqualTo(120));

        // Clear filters restores the full register and removes the pills.
        final clear = find.byKey(const ValueKey('registerClearFilters'));
        await tester.ensureVisible(clear);
        await tester.pumpAndSettle();
        await tester.tap(clear);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('${all.length} rows'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('registerClearFilters')),
          findsNothing,
        );
        expect(
          find.byKey(ValueKey('registerRow-${otherRow.id}')),
          findsOneWidget,
        );
        expect(find.byType(StatusPill), findsWidgets);
        expect(find.widgetWithText(StatusPill, 'Class: NEW'), findsNothing);
      },
    );

    testWidgets(
      'search box looks in donor name, donor number, barangay and contact',
      (tester) async {
        repo.currentUser = repo.userById('USR-010');
        final staff = repo.currentUser!;
        await render(
          tester,
          DonorRegisterPage(user: staff),
          const Size(1280, 1400),
        );
        final all = repo.donationRegister;
        final search = find.byKey(const ValueKey('registerSearch'));
        await tester.ensureVisible(search);
        await tester.pumpAndSettle();

        bool matches(DonationRegisterEntry entry, String query) {
          final haystack =
              '${entry.donorName} ${entry.donorNumber} ${entry.address} '
                      '${entry.contact}'
                  .toLowerCase();
          return query
              .toLowerCase()
              .split(RegExp(r'\s+'))
              .where((token) => token.isNotEmpty)
              .every(haystack.contains);
        }

        Finder shownRows() => find.byWidgetPredicate(
          (widget) =>
              widget.key is ValueKey<String> &&
              (widget.key! as ValueKey<String>).value.startsWith(
                'registerRow-',
              ),
        );

        Future<void> expectSearch(String query) async {
          await tester.enterText(search, query);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final expected = all.where((e) => matches(e, query)).toList();
          expect(expected, isNotEmpty, reason: query);
          expect(
            find.text(
              '${expected.length} ${expected.length == 1 ? 'row' : 'rows'}',
            ),
            findsOneWidget,
            reason: query,
          );
          expect(
            find.widgetWithText(StatusPill, 'Search "$query"'),
            findsOneWidget,
            reason: query,
          );
          expect(
            shownRows(),
            findsNWidgets(expected.length > 25 ? 25 : expected.length),
            reason: query,
          );
          expect(
            find.byKey(ValueKey('registerRow-${expected.first.id}')),
            findsOneWidget,
            reason: query,
          );
        }

        final sample = all.first;
        // Donor name, in any word order.
        final nameTokens = sample.donorName
            .replaceAll(',', ' ')
            .toLowerCase()
            .split(RegExp(r'\s+'))
            .where((token) => token.isNotEmpty)
            .toList();
        await expectSearch(nameTokens.reversed.join(' '));
        // Donor number.
        await expectSearch(sample.donorNumber);
        // Barangay (first part of the address).
        await expectSearch(sample.address.split(',').first.trim());
        // Contact number digits.
        final digits = sample.contact.replaceAll(RegExp(r'\D'), '');
        await expectSearch(digits.substring(digits.length - 4));

        // Clearing restores the full register.
        await tester.tap(find.byKey(const ValueKey('registerSearchClear')));
        await tester.pumpAndSettle();
        expect(find.text('${all.length} rows'), findsOneWidget);
        expect(find.textContaining('Search "'), findsNothing);
      },
    );

    testWidgets('column headings sort ascending and descending', (
      tester,
    ) async {
      repo.currentUser = repo.userById('USR-010');
      final staff = repo.currentUser!;
      await render(
        tester,
        DonorRegisterPage(user: staff),
        const Size(1280, 1400),
      );
      final all = repo.donationRegister;
      List<DonationRegisterEntry> byName({required bool ascending}) {
        final indexed = all.indexed.toList()
          ..sort((a, b) {
            final left = a.$2.donorName.toLowerCase();
            final right = b.$2.donorName.toLowerCase();
            final order = ascending
                ? left.compareTo(right)
                : right.compareTo(left);
            return order != 0 ? order : a.$1.compareTo(b.$1);
          });
        return [for (final item in indexed) item.$2];
      }

      double rowTop(String id) =>
          tester.getTopLeft(find.byKey(ValueKey('registerRow-$id'))).dy;

      String? rowNumber(String id) =>
          tester.widget<Text>(find.byKey(ValueKey('registerNumber-$id'))).data;
      final asc = byName(ascending: true);
      await openColumn(tester, 'donorName');
      await tester.tap(find.byKey(const ValueKey('registerSortAsc')));
      await tester.pumpAndSettle();
      await closeColumn(tester);
      expect(
        find.widgetWithText(StatusPill, 'Sorted by Donor name: A → Z'),
        findsOneWidget,
      );
      expect(rowTop(asc[0].id), lessThan(rowTop(asc[1].id)));
      expect(rowNumber(asc[0].id), '1');
      expect(rowNumber(asc[1].id), '2');
      expect(rowTop(asc[1].id), lessThan(rowTop(asc[2].id)));
      expect(
        tester
            .widget<Icon>(
              find.descendant(
                of: find.byKey(const ValueKey('registerCol-donorName')),
                matching: find.byIcon(Icons.arrow_upward_rounded),
              ),
            )
            .icon,
        Icons.arrow_upward_rounded,
      );

      // Flipping the direction reverses the order.
      final desc = byName(ascending: false);
      await openColumn(tester, 'donorName');
      await tester.tap(find.byKey(const ValueKey('registerSortDesc')));
      await tester.pumpAndSettle();
      await closeColumn(tester);
      expect(
        find.widgetWithText(StatusPill, 'Sorted by Donor name: Z → A'),
        findsOneWidget,
      );
      expect(rowTop(desc[0].id), lessThan(rowTop(desc[1].id)));
      expect(rowNumber(desc[0].id), '1');
      expect(rowNumber(desc[1].id), '2');
      expect(
        desc[0].donorName.toLowerCase(),
        greaterThanOrEqualTo(desc[1].donorName.toLowerCase()),
      );

      // Tapping the active direction again clears the sort.
      await openColumn(tester, 'donorName');
      await tester.tap(find.byKey(const ValueKey('registerSortDesc')));
      await tester.pumpAndSettle();
      await closeColumn(tester);
      expect(find.textContaining('Sorted by '), findsNothing);
      expect(rowTop(all.first.id), lessThan(rowTop(all[1].id)));
    });

    testWidgets(
      'column text search filters one column and clears from its menu',
      (tester) async {
        repo.currentUser = repo.userById('USR-010');
        final staff = repo.currentUser!;
        await render(
          tester,
          DonorRegisterPage(user: staff),
          const Size(1280, 1400),
        );
        final all = repo.donationRegister;
        final surname = all.first.donorName.split(',').first.toLowerCase();
        final expected = all
            .where((e) => e.donorName.toLowerCase().contains(surname))
            .toList();
        expect(expected.length, greaterThanOrEqualTo(1));

        await openColumn(tester, 'donorName');
        await tester.enterText(
          find.byKey(const ValueKey('registerColumnSearch')),
          surname,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('registerColumnFilterClear')),
          findsOneWidget,
        );
        await closeColumn(tester);
        expect(find.text('${expected.length} rows'), findsOneWidget);
        expect(
          find.widgetWithText(StatusPill, 'Donor name: $surname'),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('registerCol-donorName')),
            matching: find.byIcon(Icons.filter_alt_rounded),
          ),
          findsOneWidget,
        );

        // Reopening keeps the query; Clear empties the column filter.
        await openColumn(tester, 'donorName');
        expect(
          tester
              .widget<TextField>(
                find.byKey(const ValueKey('registerColumnSearch')),
              )
              .controller!
              .text,
          surname,
        );
        await tester.tap(
          find.byKey(const ValueKey('registerColumnFilterClear')),
        );
        await tester.pumpAndSettle();
        await closeColumn(tester);
        expect(find.text('${all.length} rows'), findsOneWidget);
        expect(
          find.widgetWithText(StatusPill, 'Donor name: $surname'),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('registerClearFilters')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'date column filters by MM, DD and YYYY parts in any combination',
      (tester) async {
        repo.currentUser = repo.userById('USR-010');
        final staff = repo.currentUser!;
        await render(
          tester,
          DonorRegisterPage(user: staff),
          const Size(1280, 1400),
        );
        final all = repo.donationRegister;
        String status(int count) => '$count rows';
        String boxText(WidgetTester tester, String key) => tester
            .widget<TextField>(find.byKey(ValueKey(key)))
            .controller!
            .text;

        // YYYY alone narrows to a whole year.
        final byYear = <int, int>{};
        for (final e in all) {
          byYear[e.donatedAt.year] = (byYear[e.donatedAt.year] ?? 0) + 1;
        }
        final year = byYear.entries
            .reduce((a, b) => a.value >= b.value ? a : b)
            .key;
        final yearRows = all.where((e) => e.donatedAt.year == year).toList();
        expect(yearRows.length, lessThan(all.length));
        expect(yearRows, isNotEmpty);

        await openColumn(tester, 'date');
        expect(
          find.byKey(const ValueKey('registerColumnSearch')),
          findsNothing,
        );
        await tester.enterText(
          find.byKey(const ValueKey('registerDateYear')),
          '$year',
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('registerColumnFilterClear')),
          findsOneWidget,
        );
        await closeColumn(tester);
        expect(find.text(status(yearRows.length)), findsOneWidget);
        expect(
          find.widgetWithText(StatusPill, 'Date: YYYY $year'),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('registerCol-date')),
            matching: find.byIcon(Icons.filter_alt_rounded),
          ),
          findsOneWidget,
        );
        final otherYear = all.firstWhere((e) => e.donatedAt.year != year);
        expect(
          find.byKey(ValueKey('registerRow-${otherYear.id}')),
          findsNothing,
        );

        // Adding MM narrows that year to one month; reopening keeps YYYY.
        final byMonth = <int, int>{};
        for (final e in yearRows) {
          byMonth[e.donatedAt.month] = (byMonth[e.donatedAt.month] ?? 0) + 1;
        }
        final month = byMonth.entries
            .reduce((a, b) => a.value >= b.value ? a : b)
            .key;
        final monthText = month.toString().padLeft(2, '0');
        final monthRows = yearRows
            .where((e) => e.donatedAt.month == month)
            .toList();
        await openColumn(tester, 'date');
        expect(boxText(tester, 'registerDateYear'), '$year');
        await tester.enterText(
          find.byKey(const ValueKey('registerDateMonth')),
          monthText,
        );
        await tester.pumpAndSettle();
        await closeColumn(tester);
        expect(find.text(status(monthRows.length)), findsOneWidget);
        expect(
          find.widgetWithText(StatusPill, 'Date: MM $monthText · YYYY $year'),
          findsOneWidget,
        );

        // Clear inside the menu empties all three boxes and every row returns.
        await openColumn(tester, 'date');
        await tester.tap(
          find.byKey(const ValueKey('registerColumnFilterClear')),
        );
        await tester.pumpAndSettle();
        expect(boxText(tester, 'registerDateMonth'), isEmpty);
        expect(boxText(tester, 'registerDateDay'), isEmpty);
        expect(boxText(tester, 'registerDateYear'), isEmpty);
        expect(
          find.byKey(const ValueKey('registerColumnFilterClear')),
          findsNothing,
        );

        // DD works on its own, and non-digits never reach the box.
        final byDay = <int, int>{};
        for (final e in all) {
          byDay[e.donatedAt.day] = (byDay[e.donatedAt.day] ?? 0) + 1;
        }
        final day = byDay.entries
            .reduce((a, b) => a.value >= b.value ? a : b)
            .key;
        final dayRows = all.where((e) => e.donatedAt.day == day).toList();
        expect(dayRows.length, lessThan(all.length));
        await tester.enterText(
          find.byKey(const ValueKey('registerDateDay')),
          '${day}x',
        );
        await tester.pumpAndSettle();
        expect(boxText(tester, 'registerDateDay'), '$day');
        await closeColumn(tester);
        expect(find.text(status(dayRows.length)), findsOneWidget);
        expect(
          find.widgetWithText(StatusPill, 'Date: DD $day'),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('registerClearFilters')),
          findsOneWidget,
        );

        // Clear filters on the page resets the date parts too.
        await tester.ensureVisible(
          find.byKey(const ValueKey('registerClearFilters')),
        );
        await tester.tap(find.byKey(const ValueKey('registerClearFilters')));
        await tester.pumpAndSettle();
        expect(find.text(status(all.length)), findsOneWidget);
        expect(find.textContaining('Date: '), findsNothing);
        await openColumn(tester, 'date');
        expect(boxText(tester, 'registerDateMonth'), isEmpty);
        expect(boxText(tester, 'registerDateDay'), isEmpty);
        expect(boxText(tester, 'registerDateYear'), isEmpty);
        await closeColumn(tester);
      },
    );

    testWidgets('renders without overflow on a phone and in dark mode', (
      tester,
    ) async {
      repo.currentUser = repo.userById('USR-010');
      final staff = repo.currentUser!;
      await render(
        tester,
        DonorRegisterPage(user: staff),
        const Size(390, 1000),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('registerSearch')), findsOneWidget);
      expect(find.byKey(const ValueKey('registerExportPrint')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('registerExportDownload')),
        findsNothing,
      );
      expect(
        find.text(
          'No exports yet. Print the register or download it as PDF, Excel or CSV and each output will be listed here.',
        ),
        findsOneWidget,
      );

      // Phone-width metric tiles land in two columns.
      final totalRect = tester.getRect(
        find.byKey(const ValueKey('registerMetricTotal')),
      );
      final donorsRect = tester.getRect(
        find.byKey(const ValueKey('registerMetricDonors')),
      );
      expect(totalRect.top, closeTo(donorsRect.top, 1));
      expect(donorsRect.left, greaterThan(totalRect.right));

      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.dark,
          home: Scaffold(body: DonorRegisterPage(user: staff)),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // A very small phone still lays out without overflow.
      tester.view.physicalSize = const Size(320, 900);
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: DonorRegisterPage(user: staff)),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('Register opens directly without a second tab row', (
      tester,
    ) async {
      final tiles = DigosVectorMap.tilesEnabled;
      DigosVectorMap.tilesEnabled = false;
      addTearDown(() => DigosVectorMap.tilesEnabled = tiles);
      repo.currentUser = repo.userById('USR-010');
      await render(
        tester,
        OperationsWorkspacePage(
          user: repo.currentUser!,
          initialSection: OperationSection.register,
        ),
        const Size(1280, 1000),
      );
      for (final size in [const Size(1280, 1000), const Size(360, 844)]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('registerSearch')), findsOneWidget);
        expect(find.text('Donor register'), findsOneWidget);
        expect(find.text('Register'), findsNothing);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('row selection, page select and pagination drive exports', (
      tester,
    ) async {
      repo.currentUser = repo.userById('USR-010');
      final staff = repo.currentUser!;
      final filesBefore = _registerExportFiles();
      addTearDown(() => _removeNewExportFiles(filesBefore));
      await render(
        tester,
        DonorRegisterPage(user: staff),
        const Size(1280, 1400),
      );
      final all = repo.donationRegister;
      final pageCount = (all.length + 24) ~/ 25;
      expect(pageCount, greaterThan(1));
      expect(find.text('Page 1 of $pageCount'), findsOneWidget);
      expect(find.text('Rows 1–25 of ${all.length}'), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(find.byKey(const ValueKey('registerPrevPage')))
            .onPressed,
        isNull,
      );
      Checkbox pageBox() => tester.widget<Checkbox>(
        find.byKey(const ValueKey('registerSelectPage')),
      );
      Checkbox rowBox(String id) =>
          tester.widget<Checkbox>(find.byKey(ValueKey('registerSelect-$id')));
      Future<void> toggleRow(String id) async {
        final box = find.byKey(ValueKey('registerSelect-$id'));
        await tester.ensureVisible(box);
        await tester.pumpAndSettle();
        await tester.tap(box);
        await tester.pumpAndSettle();
      }

      final first = all[0];
      final second = all[1];
      final inView = '${all.length} rows';
      final selectedTwo = '2 of ${all.length} rows selected';

      Finder rowNumber(String id) => find.byKey(ValueKey('registerNumber-$id'));
      expect(tester.widget<Text>(rowNumber(first.id)).data, '1');
      expect(tester.widget<Text>(rowNumber(second.id)).data, '2');
      expect(
        tester.getRect(rowNumber(first.id)).left,
        greaterThan(
          tester
              .getRect(find.byKey(ValueKey('registerSelect-${first.id}')))
              .right,
        ),
      );

      // Tick two rows.
      expect(pageBox().value, isFalse);
      await toggleRow(first.id);
      expect(tester.takeException(), isNull);
      expect(rowBox(first.id).value, isTrue);
      expect(find.text('1 of ${all.length} rows selected'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('registerClearSelection')),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(StatusPill, 'Selected rows (1)'),
        findsOneWidget,
      );
      expect(pageBox().value, isNull);
      await toggleRow(second.id);
      expect(find.text(selectedTwo), findsOneWidget);
      expect(
        find.widgetWithText(StatusPill, 'Selected rows (2)'),
        findsOneWidget,
      );

      // Header checkbox selects every row on the current page, then clears
      // them; rows off the page stay untouched until Select all is used.
      await tester.ensureVisible(
        find.byKey(const ValueKey('registerSelectPage')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('registerSelectPage')));
      await tester.pumpAndSettle();
      expect(pageBox().value, isTrue);
      expect(find.text('25 of ${all.length} rows selected'), findsOneWidget);
      expect(
        find.widgetWithText(StatusPill, 'Selected rows (25)'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('registerSelectAll')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('registerSelectPage')));
      await tester.pumpAndSettle();
      expect(pageBox().value, isFalse);
      expect(find.text(inView), findsOneWidget);
      expect(
        find.byKey(const ValueKey('registerClearSelection')),
        findsNothing,
      );

      // Selecting a page keeps rows from earlier pages, and Select all picks
      // every row in view across pages.
      await toggleRow(first.id);
      final next = find.byKey(const ValueKey('registerNextPage'));
      await tester.ensureVisible(next);
      await tester.pumpAndSettle();
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.text('Page 2 of $pageCount'), findsOneWidget);
      expect(find.text('Rows 26–50 of ${all.length}'), findsOneWidget);
      expect(find.byKey(ValueKey('registerRow-${all.first.id}')), findsNothing);
      expect(find.byKey(ValueKey('registerRow-${all[25].id}')), findsOneWidget);
      expect(tester.widget<Text>(rowNumber(all[25].id)).data, '26');
      expect(rowBox(all[25].id).value, isFalse);
      expect(find.text('1 of ${all.length} rows selected'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('registerSelectPage')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('registerSelectPage')));
      await tester.pumpAndSettle();
      expect(pageBox().value, isTrue);
      expect(find.text('26 of ${all.length} rows selected'), findsOneWidget);
      final prev = find.byKey(const ValueKey('registerPrevPage'));
      await tester.ensureVisible(prev);
      await tester.pumpAndSettle();
      await tester.tap(prev);
      await tester.pumpAndSettle();
      expect(find.text('Page 1 of $pageCount'), findsOneWidget);
      expect(rowBox(first.id).value, isTrue);
      expect(pageBox().value, isNull);

      // Select all in view covers every matching row.
      await tester.ensureVisible(
        find.byKey(const ValueKey('registerSelectAll')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('registerSelectAll')));
      await tester.pumpAndSettle();
      expect(
        find.text('${all.length} of ${all.length} rows selected'),
        findsOneWidget,
      );
      expect(find.text('Page 1 of $pageCount'), findsOneWidget);

      // Clear, then export exactly two selected rows.
      await tester.ensureVisible(
        find.byKey(const ValueKey('registerClearSelection')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('registerClearSelection')));
      await tester.pumpAndSettle();
      expect(find.text(inView), findsOneWidget);
      await toggleRow(first.id);
      await toggleRow(second.id);
      expect(find.text(selectedTwo), findsOneWidget);
      await _downloadAs(tester, 'csv');
      await _finishExport(tester, until: () => repo.staffExports.isNotEmpty);
      expect(tester.takeException(), isNull);
      final logged = repo.registerExports.single;
      expect(logged.format, RegisterExportFormat.csv);
      expect(logged.rowCount, 2);
      expect(logged.scope, 'Selected rows (2)');
      expect(logged.rowIds, [first.id, second.id]);
      expect(logged.exportedById, 'USR-010');
      expect(
        find.text('Exported 2 rows as CSV · logged in export history.'),
        findsOneWidget,
      );
      final written = _registerExportFiles().toSet().difference(
        filesBefore.toSet(),
      );
      expect(written.length, 1);
      final parsed = parseCsv(File(written.single).readAsStringSync());
      expect(parsed.length, 3);
      expect(parsed[1][1], first.donorName);
      expect(parsed[2][1], second.donorName);
    });

    testWidgets(
      'export history groups by day, filters formats and previews outputs',
      (tester) async {
        repo.currentUser = repo.userById('USR-010');
        final staff = repo.currentUser!;
        final filesBefore = _registerExportFiles();
        addTearDown(() => _removeNewExportFiles(filesBefore));
        final all = repo.donationRegister;
        final capturedA = all.take(3).map((e) => e.id).toList();
        final capturedB = [all[4].id, all[6].id];
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final yesterday = today.subtract(const Duration(days: 1));
        final olderDay = today.subtract(const Duration(days: 3));
        DateTime at(DateTime day, int hour, int minute) =>
            DateTime(day.year, day.month, day.day, hour, minute);

        void log(
          RegisterExportFormat format,
          String name,
          int rows,
          String scope, {
          List<String> rowIds = const [],
        }) {
          expect(
            repo.logRegisterExport(
              format: format,
              fileName: name,
              rowCount: rows,
              scope: scope,
              rowIds: rowIds,
            ),
            isTrue,
          );
        }

        // 01–04 today, 05–07 yesterday, 08–10 three days ago.
        log(
          RegisterExportFormat.csv,
          'tabang-donor-register-01.csv',
          3,
          'Selected rows (3)',
          rowIds: capturedA,
        );
        log(
          RegisterExportFormat.excel,
          'tabang-donor-register-02.xlsx',
          2,
          'All records · O+',
          rowIds: capturedB,
        );
        log(
          RegisterExportFormat.pdf,
          'tabang-donor-register-03.pdf',
          3,
          'All records',
          rowIds: capturedA,
        );
        log(
          RegisterExportFormat.csv,
          'tabang-donor-register-04.csv',
          12,
          'All records',
        );
        log(
          RegisterExportFormat.excel,
          'tabang-donor-register-05.xlsx',
          2,
          'All records',
          rowIds: [all[2].id, 'DON-REG-9999'],
        );
        log(
          RegisterExportFormat.pdf,
          'tabang-donor-register-06.pdf',
          2,
          'This month',
          rowIds: capturedB,
        );
        log(
          RegisterExportFormat.csv,
          'tabang-donor-register-07.csv',
          2,
          'All records · RBC',
          rowIds: capturedB,
        );
        log(
          RegisterExportFormat.pdf,
          'tabang-donor-register-08.pdf',
          3,
          'Regular',
          rowIds: capturedA,
        );
        log(
          RegisterExportFormat.excel,
          'tabang-donor-register-09.xlsx',
          3,
          'All records',
          rowIds: capturedA,
        );
        log(
          RegisterExportFormat.csv,
          'tabang-donor-register-10.csv',
          2,
          'All records',
          rowIds: capturedB,
        );

        final state = repo.exportState();
        final times = <String, DateTime>{
          'REG-EXP-0001': at(today, 0, 2),
          'REG-EXP-0002': at(today, 0, 3),
          'REG-EXP-0003': at(today, 0, 4),
          'REG-EXP-0004': at(today, 0, 5),
          'REG-EXP-0005': at(yesterday, 11, 0),
          'REG-EXP-0006': at(yesterday, 12, 0),
          'REG-EXP-0007': at(yesterday, 13, 0),
          'REG-EXP-0008': at(olderDay, 9, 0),
          'REG-EXP-0009': at(olderDay, 10, 0),
          'REG-EXP-0010': at(olderDay, 11, 0),
        };
        for (final item in state['registerExports'] as List) {
          final row = item as Map;
          row['exportedAt'] = times[row['id']]!.toIso8601String();
          if (row['id'] == 'REG-EXP-0004') row.remove('rowIds');
        }
        repo.resetForTesting();
        repo.loadState(state);
        repo.currentUser = repo.userById('USR-010');

        await render(
          tester,
          DonorRegisterPage(user: staff),
          const Size(1280, 1700),
        );
        expect(tester.takeException(), isNull);

        Finder tile(String id) => find.byKey(ValueKey('registerExport-$id'));
        Finder dayHeader(DateTime day) => find.byKey(
          ValueKey('registerExportDay-${day.year}-${day.month}-${day.day}'),
        );

        // Format summary chips.
        expect(find.text('All 10'), findsOneWidget);
        expect(find.text('PDF 3'), findsOneWidget);
        expect(find.text('Excel 3'), findsOneWidget);
        expect(find.text('CSV 4'), findsOneWidget);

        // Collapsed history shows the latest 8 outputs grouped by day.
        expect(
          find.text('Showing the latest 8 of 10 tracked outputs.'),
          findsOneWidget,
        );
        for (final id in ['04', '03', '02', '01', '07', '06', '05', '10']) {
          expect(tile('REG-EXP-00$id'), findsOneWidget, reason: id);
        }
        for (final id in ['08', '09']) {
          expect(tile('REG-EXP-00$id'), findsNothing, reason: id);
        }
        expect(find.text('Today · ${formatDate(today)}'), findsOneWidget);
        expect(
          find.text('Yesterday · ${formatDate(yesterday)}'),
          findsOneWidget,
        );
        expect(find.text(formatDate(olderDay)), findsOneWidget);
        expect(find.text('4 outputs'), findsOneWidget);
        expect(find.text('3 outputs'), findsOneWidget);
        expect(find.text('1 output'), findsOneWidget);
        expect(dayHeader(today), findsOneWidget);
        expect(dayHeader(yesterday), findsOneWidget);
        expect(dayHeader(olderDay), findsOneWidget);
        expect(
          tester.getTopLeft(dayHeader(today)).dy,
          lessThan(tester.getTopLeft(dayHeader(yesterday)).dy),
        );
        expect(
          tester.getTopLeft(dayHeader(yesterday)).dy,
          lessThan(tester.getTopLeft(dayHeader(olderDay)).dy),
        );
        expect(
          tester.getTopLeft(tile('REG-EXP-0004')).dy,
          lessThan(tester.getTopLeft(tile('REG-EXP-0001')).dy),
        );
        // The legacy record is marked as having no row snapshot.
        expect(
          find.descendant(
            of: tile('REG-EXP-0004'),
            matching: find.text('No row snapshot'),
          ),
          findsOneWidget,
        );

        // Show all expands the list; Show latest collapses it again.
        final toggle = find.byKey(const ValueKey('registerHistoryToggle'));
        await tester.ensureVisible(toggle);
        await tester.pumpAndSettle();
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(find.text('Showing all 10 tracked outputs.'), findsOneWidget);
        expect(find.text('Show latest'), findsOneWidget);
        expect(tile('REG-EXP-0008'), findsOneWidget);
        expect(tile('REG-EXP-0009'), findsOneWidget);
        await tester.ensureVisible(toggle);
        await tester.pumpAndSettle();
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(tile('REG-EXP-0008'), findsNothing);
        expect(tile('REG-EXP-0009'), findsNothing);

        // Format filter shows only PDF outputs.
        final pdfChip = find.byKey(const ValueKey('registerHistoryFilter-pdf'));
        await tester.ensureVisible(pdfChip);
        await tester.pumpAndSettle();
        await tester.tap(pdfChip);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (final id in ['03', '06']) {
          expect(tile('REG-EXP-00$id'), findsOneWidget, reason: id);
        }
        for (final id in ['01', '02', '04', '05', '07']) {
          expect(tile('REG-EXP-00$id'), findsNothing, reason: id);
        }
        expect(toggle, findsNothing);
        expect(find.text('Today · ${formatDate(today)}'), findsOneWidget);
        final allChip = find.byKey(const ValueKey('registerHistoryFilter-all'));
        await tester.ensureVisible(allChip);
        await tester.pumpAndSettle();
        await tester.tap(allChip);
        await tester.pumpAndSettle();
        expect(toggle, findsOneWidget);

        // Legacy record: explanatory dialog without a download action.
        await tester.ensureVisible(tile('REG-EXP-0004'));
        await tester.pumpAndSettle();
        await tester.tap(tile('REG-EXP-0004'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final dialog = find.byType(Dialog);
        expect(dialog, findsOneWidget);
        expect(
          find.descendant(
            of: dialog,
            matching: find.text(
              'This output was logged before row snapshots were kept, so the '
              'rows it contained were not saved and cannot be previewed. '
              'Export the register again to keep a previewable copy.',
            ),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('registerExportAgain')), findsNothing);
        expect(
          find.descendant(of: dialog, matching: find.text('All records')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey('registerExportPreviewClose')),
        );
        await tester.pumpAndSettle();
        expect(dialog, findsNothing);

        // Excel record with a captured row that is gone: preview lists the
        // remaining row, notes the missing one and can download again.
        await tester.ensureVisible(tile('REG-EXP-0005'));
        await tester.pumpAndSettle();
        await tester.tap(tile('REG-EXP-0005'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(dialog, findsOneWidget);
        expect(
          find.descendant(
            of: dialog,
            matching: find.text('tabang-donor-register-05.xlsx'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: dialog, matching: find.text('Export preview')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: dialog,
            matching: find.text(
              '1 of 2 captured rows are no longer on the register and are left '
              'out of this preview.',
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: dialog,
            matching: find.byKey(ValueKey('registerRow-${all[2].id}')),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: dialog, matching: find.text('All records')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('registerExportAgain')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('registerExportAgain')));
        await _finishExport(
          tester,
          until: () => repo.staffExports.length >= 11,
        );
        expect(tester.takeException(), isNull);
        expect(dialog, findsNothing);
        expect(repo.registerExports.length, 11);
        final again = repo.registerExports.first;
        expect(again.format, RegisterExportFormat.excel);
        expect(again.rowIds, [all[2].id]);
        expect(again.rowCount, 1);
        expect(again.scope, 'All records');
        expect(again.fileName, endsWith('.xlsx'));
        expect(again.id, 'REG-EXP-0011');
        final written = _registerExportFiles().toSet().difference(
          filesBefore.toSet(),
        );
        expect(written.length, 1);
        expect(written.single, endsWith(again.fileName));
        expect(
          find.text('Exported 1 row as Excel · logged in export history.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('register PDF download uses the chosen paper and orientation', (
      tester,
    ) async {
      repo.currentUser = repo.userById('USR-010');
      final filesBefore = _registerExportFiles();
      addTearDown(() => _removeNewExportFiles(filesBefore));
      await render(
        tester,
        DonorRegisterPage(user: repo.currentUser!),
        const Size(1280, 1400),
      );
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
      }

      await tap(find.byKey(const ValueKey('registerExportPrint')));
      await tap(find.byKey(const ValueKey('pdfPaper')));
      await tap(find.text('Tabloid').last);
      await tap(find.byKey(const ValueKey('pdfOrientation')));
      await tap(find.text('Portrait').last);
      await tap(find.byKey(const ValueKey('pdfPreviewDownload')));
      expect(repo.registerExports, isEmpty);
      await tap(find.byKey(const ValueKey('previewDownload-pdf')));
      await tester.pageBack();
      await _finishExport(tester, until: () => repo.staffExports.isNotEmpty);
      expect(repo.registerExports.single.format, RegisterExportFormat.pdf);
      expect(repo.registerExports.single.paper, PrintPaper.tabloid);
      expect(repo.registerExports.single.landscape, isFalse);
      expect(repo.registerExports.single.action, ExportAction.download);
      final file = _registerExportFiles()
          .toSet()
          .difference(filesBefore.toSet())
          .single;
      expect(
        latin1.decode(File(file).readAsBytesSync()),
        contains('/MediaBox[0 0 792 1224]'),
      );
      await tester.pump(const Duration(minutes: 21));
    });

    testWidgets('tapping a PDF output opens the PDF preview', (tester) async {
      repo.currentUser = repo.userById('USR-010');
      final staff = repo.currentUser!;
      final captured = repo.donationRegister.take(2).toList();
      repo.logRegisterExport(
        format: RegisterExportFormat.pdf,
        fileName: 'tabang-donor-register-preview.pdf',
        paper: PrintPaper.tabloid,
        landscape: false,
        action: ExportAction.download,
        rowCount: 2,
        scope: 'Selected rows (2)',
        rowIds: captured.map((e) => e.id).toList(),
      );
      await render(
        tester,
        DonorRegisterPage(user: staff),
        const Size(1280, 1200),
      );
      final tile = find.byKey(const ValueKey('registerExport-REG-EXP-0001'));
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      expect(find.byType(TabangPdfPreviewPage), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(TabangPdfPreviewPage),
          matching: find.text('Donor register'),
        ),
        findsOneWidget,
      );
      expect(find.text('Portrait'), findsOneWidget);
      expect(find.text('Tabloid'), findsOneWidget);
      expect(find.byKey(const ValueKey('pdfPaper')), findsOneWidget);
      // No Excel/CSV preview dialog for a PDF output.
      expect(find.byType(Dialog), findsNothing);
      // Let the printing package's font-cache timer elapse so the test zone
      // ends with no pending timers.
      await tester.pump(const Duration(minutes: 21));
    });

    testWidgets('sort labels match how Donor No., blood type and component '
        'are ordered', (tester) async {
      repo.currentUser = repo.userById('USR-010');
      await render(
        tester,
        DonorRegisterPage(user: repo.currentUser!),
        const Size(1280, 1400),
      );

      await openColumn(tester, 'donorNumber');
      expect(find.text('Low → High'), findsOneWidget);
      expect(find.text('High → Low'), findsOneWidget);
      expect(find.text('A → Z'), findsNothing);
      await closeColumn(tester);

      await openColumn(tester, 'bloodType');
      expect(find.text('O- → AB+'), findsOneWidget);
      expect(find.text('AB+ → O-'), findsOneWidget);
      await closeColumn(tester);

      // Component ordering is alphabetical, so the A → Z labels are true.
      await openColumn(tester, 'component');
      expect(find.text('A → Z'), findsOneWidget);
      expect(find.text('Z → A'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('registerSortAsc')));
      await tester.pumpAndSettle();
      await closeColumn(tester);
      expect(find.text('Sorted by Component: A → Z'), findsOneWidget);
    });

    testWidgets(
      'single print icon opens the combined download and print preview',
      (tester) async {
        repo.currentUser = repo.userById('USR-010');
        await render(
          tester,
          DonorRegisterPage(user: repo.currentUser!),
          const Size(1280, 1400),
        );
        final actions = find.byKey(const ValueKey('registerExportActions'));
        expect(actions, findsOneWidget);
        // Same card as the Donation log heading.
        final logCard = find.ancestor(
          of: find.text('Donation log'),
          matching: find.byType(SurfaceCard),
        );
        expect(logCard, findsOneWidget);
        expect(find.descendant(of: logCard, matching: actions), findsOneWidget);

        final print = find.byKey(const ValueKey('registerExportPrint'));
        expect(
          find.byKey(const ValueKey('registerExportDownload')),
          findsNothing,
        );
        expect(tester.widget<IconButton>(print).tooltip, 'Print or download');
        final search = tester.getRect(
          find.byKey(const ValueKey('registerSearch')),
        );
        expect(tester.getRect(print).left, greaterThanOrEqualTo(search.right));
        expect(tester.getCenter(print).dy, closeTo(search.center.dy, 2));
        expect(tester.getSize(print), const Size.square(42));
        await _openDownloads(tester);
        expect(find.text('Save PDF'), findsNothing);
        for (final format in RegisterExportFormat.values) {
          expect(
            find.byKey(ValueKey('previewDownload-${format.name}')),
            findsOneWidget,
          );
        }
        final y = tester
            .getCenter(find.byKey(const ValueKey('pdfPreviewPrintButton')))
            .dy;
        for (final key in [
          'pdfPaper',
          'pdfOrientation',
          'pdfPreviewDownload',
        ]) {
          expect(tester.getCenter(find.byKey(ValueKey(key))).dy, closeTo(y, 2));
        }
        await tester.tapAt(const Offset(8, 8));
        await tester.pump(const Duration(minutes: 21));
        expect(repo.registerExports, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Register column menus follow the data', () {
    Future<void> render(WidgetTester tester, Size size) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      repo.currentUser = repo.userById('USR-010');
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: DonorRegisterPage(user: repo.currentUser!)),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tapKey(WidgetTester tester, String key) async {
      final target = find.byKey(ValueKey(key));
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Future<void> closeMenu(WidgetTester tester) async {
      await tapKey(tester, 'registerColumnMenuClose');
      expect(find.byType(BottomSheet), findsNothing);
    }

    testWidgets('columns without a meaningful order open without a Sort '
        'section', (tester) async {
      await render(tester, const Size(1280, 1400));

      // Filter-only columns: Sex, Contact and Barangay would only offer
      // "A → Z"/"Z → A" labels that say nothing about the choice.
      for (final column in [
        RegisterColumn.sex,
        RegisterColumn.contact,
        RegisterColumn.address,
        RegisterColumn.donorClass,
      ]) {
        expect(column.order, RegisterOrder.none, reason: column.label);
        await tapKey(tester, 'registerCol-${column.name}');
        expect(find.text('Sort'), findsNothing, reason: column.label);
        // Barangay / Address reuses the shared searchable picker, which has
        // its own Barangay heading instead of the Filter section.
        if (column != RegisterColumn.address) {
          expect(find.text('Filter'), findsOneWidget, reason: column.label);
        }
        expect(find.byKey(const ValueKey('registerSortAsc')), findsNothing);
        expect(find.byKey(const ValueKey('registerSortDesc')), findsNothing);
        expect(find.text('A → Z'), findsNothing, reason: column.label);
        expect(find.text('Z → A'), findsNothing, reason: column.label);
        if (column != RegisterColumn.address) {
          await closeMenu(tester);
        } else {
          // The barangay column reuses the app's shared searchable picker.
          await tester.tapAt(const Offset(8, 8));
          await tester.pumpAndSettle();
        }
      }

      // Columns with a real order keep it.
      for (final column in [
        RegisterColumn.donorName,
        RegisterColumn.donorNumber,
        RegisterColumn.bloodType,
        RegisterColumn.component,
        RegisterColumn.count,
        RegisterColumn.date,
        RegisterColumn.alias,
      ]) {
        expect(column.order, isNot(RegisterOrder.none), reason: column.label);
      }
    });

    testWidgets('Remarks is a plain heading while every row is NR, and '
        'becomes filterable once another remark exists', (tester) async {
      await render(tester, const Size(1280, 1400));
      final all = repo.donationRegister;
      expect(all.map((e) => e.remarks).toSet(), {'NR'});
      expect(
        find.byKey(const ValueKey('registerLabel-remarks')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('registerCol-remarks')), findsNothing);

      // A visit with another remark makes the column worth filtering. It is
      // still not sortable: the order of remark codes is not alphabetical.
      final first = all.first;
      final state = repo.exportState();
      (state['donationRegister'] as List).whereType<Map>().firstWhere(
        (row) => row['id'] == first.id,
      )['remarks'] = 'DEFERRED';
      repo.loadState(jsonDecode(json.encode(state)));
      expect(repo.donationRegister.first.remarks, 'DEFERRED');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tapKey(tester, 'registerCol-remarks');
      expect(find.text('Sort'), findsNothing);
      expect(find.byKey(const ValueKey('registerSortAsc')), findsNothing);
      expect(
        find.byKey(const ValueKey('registerColOption-remarks-NR')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('registerColOption-remarks-DEFERRED')),
        findsOneWidget,
      );
      await tapKey(tester, 'registerColOption-remarks-DEFERRED');
      await closeMenu(tester);
      expect(find.text('1 row'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(ValueKey('registerRow-${first.id}')),
          matching: find.text('DEFERRED'),
        ),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(StatusPill, 'Remarks: DEFERRED'),
        findsOneWidget,
      );
    });

    testWidgets('Contact searches by phone digits and has no sort', (
      tester,
    ) async {
      await render(tester, const Size(1280, 1400));
      final all = repo.donationRegister;
      final sample = all.firstWhere(
        (e) => RegExp(r'^\+63 ').hasMatch(e.contact),
      );
      final digits = sample.contact.replaceAll(RegExp(r'\D'), '');
      final expected = all
          .where(
            (e) => e.contact.replaceAll(RegExp(r'\D'), '').contains(digits),
          )
          .toList();
      expect(expected, isNotEmpty);

      await tapKey(tester, 'registerCol-contact');
      final field = find.byKey(const ValueKey('registerColumnSearch'));
      expect(tester.widget<TextField>(field).keyboardType, TextInputType.phone);
      expect(find.text('Sort'), findsNothing);
      expect(find.byKey(const ValueKey('registerSortAsc')), findsNothing);

      // Formatted the way a person types it: spaces and punctuation are
      // ignored, only the digits matter.
      final typed =
          '${digits.substring(0, 4)} ${digits.substring(4, 7)} '
          '${digits.substring(7)}';
      await tester.enterText(field, typed);
      await tester.pumpAndSettle();
      await closeMenu(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('${expected.length} rows'), findsOneWidget);
      expect(
        find.widgetWithText(StatusPill, 'Contact: $typed'),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey('registerRow-${expected.first.id}')),
        findsOneWidget,
      );
      for (final other in all.where((e) => !expected.contains(e))) {
        expect(
          find.byKey(ValueKey('registerRow-${other.id}')),
          findsNothing,
          reason: other.contact,
        );
      }

      // Letters in the same box fall back to matching the stored text, so
      // "N/A" still finds contacts recorded as not available.
      await tapKey(tester, 'registerCol-contact');
      await tester.enterText(
        find.byKey(const ValueKey('registerColumnSearch')),
        'n/a',
      );
      await tester.pumpAndSettle();
      await closeMenu(tester);
      final na = all.where((e) => e.contact.toLowerCase().contains('n/a'));
      expect(find.text('${na.length} rows'), findsOneWidget);
      for (final row in na) {
        expect(find.byKey(ValueKey('registerRow-${row.id}')), findsOneWidget);
      }
    });

    testWidgets('Barangay reuses the shared searchable picker with canonical '
        'barangays and faceted counts', (tester) async {
      await render(tester, const Size(1280, 1400));
      final all = repo.donationRegister;
      String barangayOf(DonationRegisterEntry e) {
        final raw = (e.account?.barangay ?? e.address.split(',').first)
            .trim()
            .replaceFirst(RegExp(r'^barangay\s+', caseSensitive: false), '');
        return DigosBarangays.canonical(raw) ?? raw;
      }

      final counts = <String, int>{};
      for (final entry in all) {
        final b = barangayOf(entry);
        counts[b] = (counts[b] ?? 0) + 1;
      }
      final picked = counts.entries
          .reduce((a, b) => a.value >= b.value ? a : b)
          .key;
      expect(picked, isNotNull);

      await tapKey(tester, 'registerCol-address');
      final picker = find.byKey(const ValueKey('registerBarangayPicker'));
      expect(picker, findsOneWidget);
      // It is the existing dropdown sheet, not a register-only menu.
      expect(find.text('Barangay'), findsOneWidget);
      expect(find.text('Filter'), findsNothing);
      expect(find.text('Sort'), findsNothing);
      expect(find.text('A → Z'), findsNothing);
      // Same search box the barangay dropdown shows past its threshold.
      final search = find.descendant(
        of: picker,
        matching: find.byType(TextField),
      );
      expect(search, findsOneWidget);

      await tester.enterText(search, 'all bar');
      await tester.pumpAndSettle();
      final allOption = find.descendant(
        of: picker,
        matching: find.text('All barangays'),
      );
      expect(allOption, findsOneWidget);
      await tester.tap(allOption);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('${all.length} rows'), findsOneWidget);
      expect(find.byKey(const ValueKey('registerClearFilters')), findsNothing);

      await tapKey(tester, 'registerCol-address');
      expect(
        find.byKey(const ValueKey('registerBarangayPicker')),
        findsOneWidget,
      );
      // Every canonical barangay is offered by name, and the first one
      // (Aplaya) is above the fold, like the existing dropdown list.
      final inSheet = find.byKey(const ValueKey('registerBarangayPicker'));
      expect(
        find.descendant(of: inSheet, matching: find.text('Aplaya')),
        findsOneWidget,
      );
      await tester.enterText(
        find.descendant(of: inSheet, matching: find.byType(TextField)),
        picked,
      );
      await tester.pumpAndSettle();
      // Match the option row, not the text typed into the search box.
      final option = find.descendant(
        of: inSheet,
        matching: find.widgetWithText(InkWell, picked),
      );
      expect(option, findsOneWidget);
      await tester.tap(option);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      final expected = all.where((e) => barangayOf(e) == picked).toList();
      expect(expected, isNotEmpty);
      expect(find.text('${expected.length} rows'), findsOneWidget);
      expect(
        find.widgetWithText(StatusPill, 'Barangay: $picked'),
        findsOneWidget,
      );
      for (final row in expected) {
        expect(find.byKey(ValueKey('registerRow-${row.id}')), findsOneWidget);
      }
      for (final other in all.where((e) => barangayOf(e) != picked)) {
        expect(find.byKey(ValueKey('registerRow-${other.id}')), findsNothing);
      }

      // Opening again keeps the chosen barangay and counts other filters,
      // not its own selection.
      await tapKey(tester, 'registerCol-address');
      final again = find.byKey(const ValueKey('registerBarangayPicker'));
      expect(
        find.descendant(of: again, matching: find.text(picked)),
        findsWidgets,
      );
      await tester.enterText(
        find.descendant(of: again, matching: find.byType(TextField)),
        'All barangays',
      );
      await tester.pumpAndSettle();
      // Match the option row, not the same words typed into the search box.
      final allRow = find.descendant(
        of: again,
        matching: find.widgetWithText(InkWell, 'All barangays'),
      );
      expect(
        find.descendant(of: again, matching: find.text('${all.length}')),
        findsOneWidget,
      );
      await tester.tap(allRow);
      await tester.pumpAndSettle();
      expect(find.text('${all.length} rows'), findsOneWidget);
      expect(find.byKey(const ValueKey('registerClearFilters')), findsNothing);
    });

    testWidgets('rows with a linked account show account views and open the '
        'donor record from the name', (tester) async {
      await render(tester, const Size(1280, 1400));
      final all = repo.donationRegister;
      final entry = all.firstWhere((e) => e.account != null);
      final account = entry.account!;

      // Visits view keeps account columns out of the table.
      expect(find.byKey(const ValueKey('registerCol-alias')), findsNothing);
      await tapKey(tester, 'registerView-account');
      expect(tester.takeException(), isNull);
      for (final column in RegisterView.account.columns) {
        expect(
          find.byKey(ValueKey('registerLabel-${column.name}')),
          findsOneWidget,
          reason: '${column.label} heading',
        );
      }
      expect(find.text(account.email), findsWidgets);
      expect(find.text(account.role.label), findsWidgets);
      expect(find.text(account.status.label), findsWidgets);
      // Visit-only columns leave with their view.
      expect(
        find.byKey(const ValueKey('registerLabel-bloodType')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('registerLabel-component')),
        findsNothing,
      );

      await tapKey(tester, 'registerView-eligibility');
      for (final column in RegisterView.eligibility.columns) {
        expect(
          find.byKey(ValueKey('registerLabel-${column.name}')),
          findsWidgets,
          reason: '${column.label} heading',
        );
      }
      expect(
        find.byKey(const ValueKey('registerLabel-warnings')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('registerCol-eligibility')),
        findsNothing,
      );
      expect(find.text(account.email), findsNothing);

      // A name tap opens the same read-only donor record staff use elsewhere.
      await tapKey(tester, 'registerView-account');
      final nameCell = find.descendant(
        of: find.byKey(ValueKey('registerRow-${entry.id}')),
        matching: find.text(entry.donorName),
      );
      await tester.ensureVisible(nameCell);
      await tester.pumpAndSettle();
      await tester.tap(nameCell);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final dialog = find.byType(AlertDialog);
      expect(dialog, findsOneWidget);
      expect(
        find.descendant(of: dialog, matching: find.text(account.email)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.text(entry.donorNumber)),
        findsWidgets,
      );
    });

    testWidgets('account columns read the live account, not a second stored '
        'copy, and exports carry the joined details', (tester) async {
      final entry = repo.donationRegister.firstWhere(
        (e) =>
            e.account != null &&
            (e.account!.role == UserRole.donor ||
                e.account!.role == UserRole.user),
      );
      final before = entry.account!;
      final rawBefore = Map<String, dynamic>.from(
        (repo.exportState()['donationRegister'] as List)
            .whereType<Map>()
            .firstWhere((row) => row['id'] == entry.id),
      );
      expect(rawBefore.containsKey('account'), isFalse);

      repo.updateUser(
        before.copyWith(
          alias: 'R9Alias',
          email: 'r9.account@tabang.app',
          weightKg: 61.5,
        ),
      );
      final after = repo.donationRegister.firstWhere((e) => e.id == entry.id);
      expect(after.account, isNotNull);
      expect(after.account!.alias, 'R9Alias');
      expect(after.account!.email, 'r9.account@tabang.app');
      expect(RegisterColumn.alias.text(after), 'R9Alias');
      expect(RegisterColumn.email.text(after), 'r9.account@tabang.app');
      expect(RegisterColumn.weight.text(after), '61.5');
      // The persisted snapshot still has one row, with no account copy inside.
      final state = repo.exportState();
      final persisted = (state['donationRegister'] as List)
          .whereType<Map>()
          .where((row) => row['id'] == entry.id)
          .toList();
      expect(persisted, hasLength(1));
      expect(persisted.single.containsKey('account'), isFalse);
      expect(persisted.single['donorName'], isNot('R9Alias'));

      final csv = parseCsv(buildDonorRegisterCsv([after]))[1];
      expect(csv[RegisterColumn.alias.index], 'R9Alias');
      expect(csv[RegisterColumn.email.index], 'r9.account@tabang.app');
      expect(csv[RegisterColumn.weight.index], '61.5');
      for (final cell in csv) {
        expect(cell, isNot(contains('Instance of')));
      }

      await render(tester, const Size(1280, 1400));
      await tapKey(tester, 'registerView-account');
      final row = find.byKey(ValueKey('registerRow-${entry.id}'));
      expect(
        find.descendant(of: row, matching: find.text('R9Alias')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text('61.5')),
        findsOneWidget,
      );
    });
  });

  group('Register rows without a donor account', () {
    test('stay exportable with safe fallbacks and no joined details', () {
      final base = repo.donationRegister.firstWhere((e) => e.account != null);
      final orphan = DonationRegisterEntry(
        id: 'REG-ORPHAN-1',
        donorId: 'USR-MISSING-999',
        donatedAt: base.donatedAt,
        donorName: 'LEGACY, RECORD ONLY',
        age: 41,
        sex: 'M',
        donorNumber: base.donorNumber,
        bloodType: base.bloodType,
        component: base.component,
        site: base.site,
        siteKind: base.siteKind,
        remarks: 'NR',
        statusCode: '1ST',
        donorClass: 'NEW',
        address: base.address,
        contact: base.contact,
      );
      // Joining in memory never invents an account.
      expect(
        repo.donationRegister.any(
          (e) => !e.id.startsWith('DON-REG-') || e.account == null,
        ),
        isFalse,
      );
      expect(orphan.account, isNull);

      final csvRow = parseCsv(buildDonorRegisterCsv([orphan]))[1];
      expect(csvRow.length, 29);
      expect(csvRow[RegisterColumn.donorName.index], 'LEGACY, RECORD ONLY');
      expect(csvRow[RegisterColumn.address.index], base.address);
      expect(csvRow[RegisterColumn.contact.index], base.contact);
      for (final column in RegisterView.account.columns) {
        if (column == RegisterColumn.date ||
            column == RegisterColumn.donorName ||
            column == RegisterColumn.donorNumber ||
            column == RegisterColumn.contact ||
            column == RegisterColumn.address) {
          expect(csvRow[column.index], isNotEmpty, reason: column.label);
        } else {
          expect(csvRow[column.index], isEmpty, reason: column.label);
        }
      }
      expect(RegisterColumn.role.text(orphan), isEmpty);
      expect(RegisterColumn.eligibility.text(orphan), isEmpty);
      expect(RegisterColumn.donorName.text(orphan), 'LEGACY, RECORD ONLY');

      // The spreadsheet leaves unlinked cells empty instead of writing a
      // placeholder, and still writes the visit columns.
      final xlsx = utf8.decode(
        buildDonorRegisterXlsxBytes([orphan]),
        allowMalformed: true,
      );
      expect(xlsx, contains('<dimension ref="A1:AC2"/>'));
      expect(xlsx, contains('LEGACY, RECORD ONLY'));
      expect(xlsx, isNot(contains('r="N2"')));
      expect(xlsx, isNot(contains('r="O2"')));
      expect(xlsx, isNot(contains('r="AA2"')));
      expect(xlsx, isNot(contains('r="AB2"')));
    });

    test('PDF prints the visit ledger and an account appendix linked by '
        'Donor No.', () async {
      final rows = repo.donationRegister.take(4).toList();
      final bytes = await buildDonorRegisterPdfBytes(
        rows,
        scope: 'All records',
        generatedAt: DateTime(2026, 12, 28, 10, 15),
      );
      final raw = latin1.decode(bytes);
      expect(latin1.decode(bytes.sublist(0, 5)), '%PDF-');
      // Three appendix tables are added as their own page range, so the
      // document is longer than the one-page visit ledger alone.
      final single = await buildDonorRegisterPdfBytes(
        const [],
        scope: 'No rows',
        generatedAt: DateTime(2026, 12, 28, 10, 15),
      );
      expect(bytes.length, greaterThan(single.length));
      // The appendix uses the same Donor No. the ledger rows carry.
      expect(raw, contains('Current account details'));
      expect(raw, contains('Donor record'));
      expect(raw, contains('Screening and account notes'));
    });
  });

  testWidgets('column headings and a row counter stay visible when nothing '
      'matches the search', (tester) async {
    repo.currentUser = repo.userById('USR-010');
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 1400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: TabangTheme.light,
        home: Scaffold(body: DonorRegisterPage(user: repo.currentUser!)),
      ),
    );
    await tester.pumpAndSettle();
    final total = repo.donationRegister.length;
    final counter = find.byKey(const ValueKey('registerRowCounter'));
    expect(counter, findsOneWidget);
    expect(
      find.descendant(of: counter, matching: find.text('$total rows')),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const ValueKey('registerSearch')),
      'zzz-no-such-donor',
    );
    await tester.pumpAndSettle();
    // No rows, but the columns stay on screen and the counter reads 0 rows.
    expect(find.byKey(const ValueKey('registerRow-')), findsNothing);
    for (final column in RegisterView.visits.columns) {
      expect(
        find.byKey(ValueKey('registerLabel-${column.name}')),
        findsOneWidget,
        reason: '${column.label} heading stays',
      );
    }
    expect(
      find.text('No donations match your search or filters.'),
      findsOneWidget,
    );
    expect(
      find.descendant(of: counter, matching: find.text('0 rows')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  group('Custom table columns', () {
    test('CSV, XLSX and PDF outputs honour the chosen column subset', () async {
      final rows = repo.donationRegister.take(3).toList();
      const picked = [RegisterColumn.donorName, RegisterColumn.bloodType];
      expect(donationRegisterRow(rows.first, columns: picked).length, 2);

      final csvRows = parseCsv(buildDonorRegisterCsv(rows, columns: picked));
      expect(csvRows.first, ['Donor name', 'Blood type']);
      expect(csvRows.length, 4);
      expect(csvRows[1].length, 2);

      final xlsx = utf8.decode(
        buildDonorRegisterXlsxBytes(rows, columns: picked),
        allowMalformed: true,
      );
      // Two columns, header row + three visits.
      expect(xlsx, contains('<dimension ref="A1:B4"/>'));
      expect(xlsx, contains('>Donor name<'));
      expect(xlsx, contains('>Blood type<'));
      expect(xlsx, isNot(contains('>Contact<')));

      final pdf = await buildDonorRegisterPdfBytes(
        rows,
        columns: picked,
        generatedAt: DateTime(2026, 12, 28, 10, 15),
      );
      expect(latin1.decode(pdf.sublist(0, 5)), '%PDF-');

      // Column names round-trip through the snapshot format.
      expect(registerColumnNames(picked), ['donorName', 'bloodType']);
      expect(readRegisterColumns(['bloodType', 'bogus', 'donorName']), [
        RegisterColumn.donorName,
        RegisterColumn.bloodType,
      ]);
      expect(readRegisterColumns(null), isNull);
    });

    testWidgets(
      'crimson Columns follows the evenly spaced views and the picker '
      'highlights selected columns',
      (tester) async {
        final staff = repo.userById('USR-010')!;
        repo.currentUser = staff;
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1400, 1100);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: TabangTheme.light,
            home: Scaffold(body: DonorRegisterPage(user: staff)),
          ),
        );
        await tester.pumpAndSettle();

        final columnsButton = find.byKey(
          const ValueKey('registerColumnsButton'),
        );
        expect(columnsButton, findsOneWidget);
        final buttonRect = tester.getRect(columnsButton);
        final print = tester.getRect(
          find.byKey(const ValueKey('registerExportPrint')),
        );
        expect(buttonRect.top, greaterThan(print.bottom));
        final strip = [
          for (final view in RegisterView.values)
            tester.getRect(find.byKey(ValueKey('registerView-${view.name}'))),
          buttonRect,
        ];
        for (var i = 1; i < strip.length; i++) {
          expect(strip[i].center.dy, closeTo(strip.first.center.dy, 0.5));
          expect(
            strip[i].left - strip[i - 1].right,
            closeTo(TabangSpace.md, 0.5),
          );
        }

        // Crimson text and a tinted crimson fill, not the neutral outline.
        final button = tester.widget<OutlinedButton>(columnsButton);
        final fg = button.style?.foregroundColor?.resolve(<WidgetState>{});
        final bg = button.style?.backgroundColor?.resolve(<WidgetState>{});
        expect(fg, TabangColors.crimson);
        expect(bg, isNot(Colors.transparent));
        expect(bg!.r, greaterThan(bg.g));

        // The picker tints the ticked rows and keeps the rest plain.
        await tester.ensureVisible(columnsButton);
        await tester.pumpAndSettle();
        await tester.tap(columnsButton);
        await tester.pumpAndSettle();
        Color rowColor(String name) {
          final row = find.byKey(ValueKey('registerColumnOption-$name'));
          final material = tester.widget<Material>(
            find.ancestor(of: row, matching: find.byType(Material)).first,
          );
          return material.color!;
        }

        expect(rowColor('donorName').a, greaterThan(0));
        expect(rowColor('donorName').r, greaterThan(rowColor('donorName').g));
        // Untick one column: its row goes plain.
        final nameRow = find.byKey(
          const ValueKey('registerColumnOption-donorName'),
        );
        await tester.tap(nameRow);
        await tester.pump();
        expect(rowColor('donorName').a, 0);
        expect(rowColor('bloodType').a, greaterThan(0));
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        tester.view.physicalSize = const Size(360, 800);
        await tester.pumpAndSettle();
        final first = tester.getRect(
          find.byKey(const ValueKey('registerView-visits')),
        );
        final last = tester.getRect(
          find.byKey(const ValueKey('registerView-eligibility')),
        );
        final wrapped = tester.getRect(columnsButton);
        expect(wrapped.top, greaterThan(first.bottom));
        if (wrapped.top >= last.bottom) {
          expect(wrapped.left, closeTo(first.left, 0.5));
          expect(
            wrapped.top - last.bottom,
            greaterThanOrEqualTo(TabangSpace.sm),
          );
        } else {
          expect(wrapped.left - last.right, closeTo(TabangSpace.md, 0.5));
        }
        expect(wrapped.right, lessThanOrEqualTo(360));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'a staff member picks their own table columns and resets them',
      (tester) async {
        final staff = repo.userById('USR-010')!;
        repo.currentUser = staff;
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1400, 1100);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: TabangTheme.light,
            home: Scaffold(body: DonorRegisterPage(user: staff)),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('registerLabel-contact')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('registerView-custom')), findsNothing);

        await tester.ensureVisible(
          find.byKey(const ValueKey('registerColumnsButton')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('registerColumnsButton')));
        await tester.pumpAndSettle();
        // Only an admin may touch the chapter default.
        expect(
          find.byKey(const ValueKey('registerColumnsSetDefault')),
          findsNothing,
        );
        for (final name in ['contact', 'address']) {
          final option = find.byKey(ValueKey('registerColumnOption-$name'));
          await tester.ensureVisible(option);
          await tester.pumpAndSettle();
          await tester.tap(option);
          await tester.pump();
        }
        await tester.tap(find.byKey(const ValueKey('registerColumnsApply')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('registerLabel-contact')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('registerLabel-address')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('registerLabel-donorName')),
          findsOneWidget,
        );
        final custom = tester.widget<ChoiceChip>(
          find.byKey(const ValueKey('registerView-custom')),
        );
        expect(custom.selected, isTrue);
        expect(find.text('Custom columns'), findsOneWidget);
        final personal = repo.registerColumnsFor(staff.id)!;
        expect(personal, hasLength(11));
        expect(personal.contains(RegisterColumn.contact), isFalse);
        // A staff member never changes the chapter default.
        expect(repo.registerDefaultColumns, isNull);
        expect(tester.takeException(), isNull);

        // The built-in view still shows every visit column on demand.
        await tester.tap(find.byKey(const ValueKey('registerView-visits')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('registerLabel-contact')),
          findsOneWidget,
        );

        // Reset clears the personal pick and the table returns to Donations.
        await tester.tap(find.byKey(const ValueKey('registerView-custom')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('registerColumnsButton')));
        await tester.pumpAndSettle();
        final reset = find.byKey(const ValueKey('registerColumnsReset'));
        expect(reset, findsOneWidget);
        await tester.ensureVisible(reset);
        await tester.pumpAndSettle();
        await tester.tap(reset);
        await tester.pumpAndSettle();
        expect(repo.registerColumnsFor(staff.id), isNull);
        expect(
          tester
              .widget<ChoiceChip>(
                find.byKey(const ValueKey('registerView-visits')),
              )
              .selected,
          isTrue,
        );
        expect(find.byKey(const ValueKey('registerView-custom')), findsNothing);
        expect(
          find.byKey(const ValueKey('registerLabel-contact')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('an admin saves the default table for staff who have not '
        'picked their own columns', (tester) async {
      final admin = repo.userById('USR-011')!;
      repo.currentUser = admin;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1400, 1100);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: DonorRegisterPage(user: admin)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('registerColumnsButton')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('registerColumnsButton')));
      await tester.pumpAndSettle();
      for (final name in ['contact', 'address']) {
        final option = find.byKey(ValueKey('registerColumnOption-$name'));
        await tester.ensureVisible(option);
        await tester.pumpAndSettle();
        await tester.tap(option);
        await tester.pump();
      }
      final setDefault = find.byKey(
        const ValueKey('registerColumnsSetDefault'),
      );
      expect(setDefault, findsOneWidget);
      await tester.ensureVisible(setDefault);
      await tester.pumpAndSettle();
      await tester.tap(setDefault);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('registerColumnsApply')));
      await tester.pumpAndSettle();

      final defaults = repo.registerDefaultColumns;
      expect(defaults, isNotNull);
      expect(defaults!.contains(RegisterColumn.contact), isFalse);
      expect(defaults.contains(RegisterColumn.donorName), isTrue);

      // Another staff member without a personal pick opens on the chapter
      // default table.
      final staff = repo.userById('USR-010')!;
      repo.signIn(staff);
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: DonorRegisterPage(user: staff)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Chapter default'), findsOneWidget);
      expect(find.byKey(const ValueKey('registerLabel-contact')), findsNothing);
      expect(
        find.byKey(const ValueKey('registerLabel-donorName')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      // The snapshot keeps both the default and the admin's own pick, and a
      // reload restores them.
      final snapshot = repo.exportState();
      expect(snapshot['registerDefaultColumns'], isA<List<dynamic>>());
      expect(snapshot['registerUserColumns'], isA<Map<String, dynamic>>());
      repo.resetForTesting();
      repo.loadState(snapshot);
      expect(repo.registerDefaultColumns, defaults);
      expect(repo.registerColumnsFor(admin.id), isNotNull);
    });
  });
}
