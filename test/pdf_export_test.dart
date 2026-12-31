import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabang/core/models.dart';
import 'package:tabang/core/pdf_export.dart';
import 'package:tabang/core/repository.dart';
import 'package:tabang/theme.dart';
import 'package:tabang/widgets/print_report.dart';

/// Smallest valid RGBA PNG (1x1) used to exercise the image-to-PDF path.
final Uint8List _tinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChw'
  'GA60e6kgAAAABJRU5ErkJggg==',
);

BloodUnit _unit({
  String storageBay = 'Freezer A · Shelf 2',
  String? reservationNote,
}) {
  final now = DateTime.now();
  return BloodUnit(
    barcode: 'TAB-RBC-0001',
    bloodType: BloodType.oNeg,
    component: BloodComponent.packedRbc,
    storageBay: storageBay,
    status: UnitStatus.available,
    collectedOn: now.subtract(const Duration(days: 3)),
    expiresOn: now.add(const Duration(days: 30)),
    reservationNote: reservationNote,
  );
}

BloodRequest _request({DateTime? scheduledFor}) {
  return BloodRequest(
    id: 'REQ-1001',
    requesterId: 'usr-1',
    patientAlias: 'Patient A-17',
    bloodType: BloodType.aPos,
    component: BloodComponent.wholeBlood,
    unitsNeeded: 2,
    hospital: 'Digos District Hospital',
    barangay: 'Aplaya',
    urgency: RequestUrgency.critical,
    createdAt: DateTime(2026, 12, 20, 9, 30),
    scheduledFor: scheduledFor,
  );
}

AppUser _user({
  String firstName = 'Mira',
  String lastName = 'Sample',
  UserRole role = UserRole.user,
  BloodType? bloodType,
}) {
  return AppUser(
    id: 'usr-1',
    firstName: firstName,
    lastName: lastName,
    alias: 'MiraSample',
    email: 'mira@example.test',
    phone: '09999999999',
    barangay: 'Aplaya',
    role: role,
    registeredOn: DateTime(2026, 12, 1),
    bloodType: bloodType,
    totalDonations: role == UserRole.donor ? 3 : 0,
    bloodCardVerified: role == UserRole.donor,
  );
}

bool _isPdf(Uint8List bytes) =>
    String.fromCharCodes(bytes.take(5)) == '%PDF-' && bytes.length > 1000;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PDF field rules (aligned with tabang-wbackend)', () {
    test('blood unit requires a real storage location and barcode', () {
      final ready = bloodUnitPdfFields(_unit());
      expect(tabangPdfReady(ready), isTrue);

      final unassigned = bloodUnitPdfFields(_unit(storageBay: 'Unassigned'));
      expect(missingRequiredTabangPdfFields(unassigned), ['Storage location']);

      final record = bloodUnitRecordFields(_unit(storageBay: ''));
      final followUp = record.firstWhere(
        (field) => field.label == 'Missing requirements / follow-up',
      );
      expect(followUp.requiredForExport, isFalse);
      expect(followUp.value, 'Storage location');
    });

    test('optional reservation note never blocks printing', () {
      final fields = bloodUnitPdfFields(
        _unit(storageBay: 'Unassigned', reservationNote: 'Held for REQ-1'),
      );
      expect(missingRequiredTabangPdfFields(fields), ['Storage location']);
    });

    test('member profile needs a full name and, for donors, a blood type', () {
      expect(
        missingRequiredTabangPdfFields(
          memberProfilePdfFields(_user(firstName: '  ')),
        ),
        contains('Member name'),
      );
      final donorWithoutType = missingRequiredTabangPdfFields(
        memberProfilePdfFields(_user(role: UserRole.donor)),
      );
      expect(donorWithoutType, ['Blood type']);

      final donor = _user(role: UserRole.donor, bloodType: BloodType.oNeg);
      expect(tabangPdfReady(memberProfilePdfFields(donor)), isTrue);

      // Community accounts are not asked for donor-only rows.
      final community = memberProfilePdfFields(
        _user(bloodType: BloodType.aPos),
      );
      expect(
        community.any((field) => field.label == 'Total recorded donations'),
        isFalse,
      );
      final bloodTypeField = community.firstWhere(
        (field) => field.label == 'Blood type',
      );
      expect(bloodTypeField.requiredForExport, isFalse);
      expect(tabangPdfReady(community), isTrue);
    });

    test('request detail needs the requester profile and every attachment', () {
      final request = _request();
      final missing = missingRequiredTabangPdfFields(
        bloodRequestDetailPdfFields(request),
      );
      expect(missing, contains('Requester full name'));
      expect(missing, contains('Requester email'));
      for (final kind in RequestDocuments.required) {
        expect(missing, contains('Required document: $kind'));
      }
      // Booked slot and attachments are optional on the base record.
      expect(missing, isNot(contains('Booked slot')));

      final requester = _user();
      final documents = [
        for (final kind in RequestDocuments.required)
          RequestDocument(
            kind: kind,
            fileName: '$kind.pdf',
            bytes: Uint8List.fromList([1, 2, 3]),
          ),
      ];
      final complete = bloodRequestDetailPdfFields(
        request,
        requester: requester,
        documents: documents,
      );
      expect(tabangPdfReady(complete), isTrue);
      final firstDoc = complete.firstWhere(
        (field) =>
            field.label ==
            'Required document: ${RequestDocuments.required.first}',
      );
      expect(firstDoc.value, '${RequestDocuments.required.first}.pdf');
    });

    test('booked-slot export requires an actual selected slot', () {
      final request = _request();
      expect(missingRequiredTabangPdfFields(bookedSlotPdfFields(request)), [
        'Booked slot',
      ]);
      final scheduled = _request(scheduledFor: DateTime(2026, 12, 28, 10));
      expect(tabangPdfReady(bookedSlotPdfFields(scheduled)), isTrue);
    });

    test('review packet keeps required documents blank until confirmed', () {
      final request = _request(scheduledFor: DateTime(2026, 12, 28, 10));
      const kind = RequestDocuments.doctorsForm;
      final documents = [
        for (final docKind in RequestDocuments.required)
          RequestDocument(
            kind: docKind,
            fileName: '$docKind.pdf',
            bytes: Uint8List.fromList([1]),
          ),
      ];
      final unreviewed = missingRequiredTabangPdfFields(
        bloodRequestReviewPacketFields(
          request,
          requester: _user(),
          documents: documents,
        ),
      );
      expect(
        unreviewed,
        containsAll(
          RequestDocuments.required.map((k) => 'Required document: $k'),
        ),
      );

      final partial = missingRequiredTabangPdfFields(
        bloodRequestReviewPacketFields(
          request,
          requester: _user(),
          documents: documents,
          reviewedDocumentKinds: {kind},
        ),
      );
      expect(partial, isNot(contains('Required document: $kind')));
      expect(
        partial,
        contains('Required document: ${RequestDocuments.required[1]}'),
      );

      final reviewed = bloodRequestReviewPacketFields(
        request,
        requester: _user(),
        documents: documents,
        reviewedDocumentKinds: RequestDocuments.required.toSet(),
      );
      expect(
        tabangPdfReady(reviewed),
        isTrue,
        reason: missingRequiredTabangPdfFields(reviewed).join(', '),
      );
    });
  });

  group('PDF documents render as valid PDF bytes', () {
    test('blood unit record carries the barcode and renders', () async {
      final bytes = await buildBloodUnitPdfBytes(_unit());
      expect(_isPdf(bytes), isTrue);
    });

    test('member profile renders for a donor and a community user', () async {
      final donor = _user(role: UserRole.donor, bloodType: BloodType.bNeg);
      expect(_isPdf(await buildMemberProfilePdfBytes(donor)), isTrue);
      expect(_isPdf(await buildMemberProfilePdfBytes(_user())), isTrue);
    });

    test('generic form renders with and without a barcode', () async {
      final bytes = await buildTabangFormPdfBytes(
        title: 'Blood request form',
        subtitle: 'Requester copy · Draft only',
        barcodeData: 'REQ-1001',
        fields: [
          const TabangPdfField('Patient reference', 'Patient A-17'),
          const TabangPdfField('Clinical note', '', requiredForExport: false),
        ],
      );
      expect(_isPdf(bytes), isTrue);
      final plain = await buildTabangFormPdfBytes(
        title: 'Plain form',
        fields: [const TabangPdfField('Request ID', 'REQ-1001')],
      );
      expect(_isPdf(plain), isTrue);
    });

    test('uploaded PNG attachments are wrapped in a one-page PDF', () async {
      final bytes = await buildImageAttachmentPdfBytes(
        bytes: _tinyPng,
        fileName: 'slip.png',
      );
      expect(_isPdf(bytes), isTrue);
    });

    test(
      'printing guards reject empty packets and unsupported files',
      () async {
        expect(
          () => printTabangPdfBytes(bytes: Uint8List(0), fileName: 'x.pdf'),
          throwsStateError,
        );
        await expectLater(
          printRequestDocumentPdf(
            bytes: Uint8List.fromList([1, 2, 3]),
            fileName: 'notes.txt',
          ),
          throwsUnsupportedError,
        );
      },
    );
  });

  group('Print report dialog', () {
    testWidgets('has Exit instead of Cancel, selectable cards and a Print '
        'action that fits a phone', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      addTearDown(tester.view.reset);

      final repo = TabangRepository.instance;
      repo.resetForTesting();
      final admin = repo.users.firstWhere((u) => u.role == UserRole.admin);
      repo.signIn(admin);

      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showPrintReport(context),
                  child: const Text('Open report'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open report'));
      await tester.pumpAndSettle();

      expect(find.text('Print report'), findsOneWidget);
      expect(find.text('Exit'), findsOneWidget);
      expect(find.text('Cancel'), findsNothing);
      expect(find.text('Print'), findsOneWidget);
      for (final report in StudyReport.values) {
        expect(find.text(report.title), findsOneWidget);
        expect(report.description, isNotEmpty);
      }

      // Selecting another report moves the check mark without closing.
      await tester.tap(
        find.byKey(const ValueKey('printReportOption-inventory')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('printReportConfirm')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('printReportExit')));
      await tester.pumpAndSettle();
      expect(find.text('Print report'), findsNothing);
      await tester.tap(find.text('Open report'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('printReportConfirm')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.byKey(const ValueKey('pdfPaper')), findsOneWidget);
      expect(find.byTooltip('Orientation: Portrait'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('pdfPreviewSaveButton')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
