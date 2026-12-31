import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/pdf_export.dart';
import 'tabang_pdf_preview_page.dart';

/// Shared entry points for the confidential PDF forms.
///
/// Every form opens [TabangPdfPreviewPage] first. The preview shows the exact
/// document that will print and keeps the two outputs as separate actions:
/// **Print** opens the platform print dialog and **Save PDF** downloads the
/// file. A form whose required fields are incomplete opens as preview only,
/// with a banner naming exactly what is missing. Nothing prints half a record.

/// Opens the blood-unit record in the PDF preview; Print and Save PDF unlock
/// when storage location and the other required fields are present.
Future<void> openBloodUnitPdf(BuildContext context, BloodUnit unit) {
  return printOrPreviewTabangForm(
    context,
    source: ExportSource.unit,
    title: 'TABANG Blood Unit Record',
    subtitle: 'Individual inventory record · confidential staff document',
    fields: bloodUnitRecordFields(unit),
    barcodeData: unit.barcode,
    fileName: 'tabang-blood-unit-${unit.barcode}.pdf',
    previewTitle: 'Blood unit · ${unit.barcode}',
  );
}

/// Fields printed for a staff request record. A request that has a booked slot
/// is exported as the booked-slot packet, which requires the slot time.
List<TabangPdfField> requestRecordFields(
  BloodRequest request, {
  AppUser? requester,
  bool bookedSlot = false,
}) {
  final base = bookedSlot
      ? bookedSlotDetailPdfFields(request, requester: requester)
      : bloodRequestDetailPdfFields(request, requester: requester);
  final missing = missingRequiredTabangPdfFields(base);
  return [
    ...base,
    TabangPdfField(
      'Missing / follow-up',
      missing.isEmpty ? 'None' : missing.join(', '),
      requiredForExport: false,
    ),
  ];
}

/// Opens the request record (or booked-slot record) in the PDF preview; Print
/// and Save PDF unlock when a required attachment or requester detail is
/// present.
Future<void> openBloodRequestPdf(
  BuildContext context,
  BloodRequest request, {
  AppUser? requester,
  bool bookedSlot = false,
}) {
  final fields = requestRecordFields(
    request,
    requester: requester,
    bookedSlot: bookedSlot,
  );
  return printOrPreviewTabangForm(
    context,
    source: bookedSlot ? ExportSource.slot : ExportSource.request,
    title: 'TABANG Blood Request Record',
    subtitle: bookedSlot
        ? 'Request ${request.id} · Booked slot · Staff copy'
        : 'Request ${request.id} · Staff copy',
    fields: fields,
    fileName: bookedSlot
        ? 'tabang-booked-slot-${request.id}.pdf'
        : 'tabang-request-${request.id}.pdf',
    previewTitle: bookedSlot
        ? 'Booked slot · ${request.id}'
        : 'Request ${request.id}',
  );
}

/// Opens the member-profile form in the PDF preview; Print and Save PDF unlock
/// when required identity fields are present.
Future<void> openMemberProfilePdf(BuildContext context, AppUser user) {
  return printOrPreviewTabangForm(
    context,
    source: ExportSource.profile,
    title: 'TABANG Member Profile',
    subtitle: 'Member-provided account information. This document is not a medical clearance or donor eligibility certificate.',
    fields: memberProfilePdfFields(user),
    fileName: 'tabang-member-profile-${user.id}.pdf',
    previewTitle: 'Member profile · ${user.alias}',
  );
}

/// Label for a record's print button: the preview unlocks Print and Save PDF
/// when the form is complete and shows a preview-only document when it is not.
String printOrPreviewLabel(
  List<TabangPdfField> fields, {
  String ready = 'Print',
}) => tabangPdfReady(fields) ? ready : 'Preview PDF';

/// True when the blood-unit record has every required field.
bool bloodUnitPdfReady(BloodUnit unit) =>
    tabangPdfReady(bloodUnitPdfFields(unit));

/// Button label for the blood-unit record.
String bloodUnitPrintLabel(BloodUnit unit) =>
    printOrPreviewLabel(bloodUnitPdfFields(unit));

/// True when the request (or booked-slot) record has every required field.
bool bloodRequestPdfReady(
  BloodRequest request, {
  AppUser? requester,
  bool bookedSlot = false,
}) => tabangPdfReady(
  bookedSlot
      ? bookedSlotDetailPdfFields(request, requester: requester)
      : bloodRequestDetailPdfFields(request, requester: requester),
);

/// Button label for the request (or booked-slot) record.
String bloodRequestPrintLabel(
  BloodRequest request, {
  AppUser? requester,
  bool bookedSlot = false,
}) => printOrPreviewLabel(
  bookedSlot
      ? bookedSlotDetailPdfFields(request, requester: requester)
      : bloodRequestDetailPdfFields(request, requester: requester),
);

/// True when the member-profile form has every required field.
bool memberProfilePdfReady(AppUser user) =>
    tabangPdfReady(memberProfilePdfFields(user));

/// Button label for the member-profile form.
String memberProfilePrintLabel(AppUser user) =>
    printOrPreviewLabel(memberProfilePdfFields(user));

/// Opens [TabangPdfPreviewPage] for a form built from [fields]. Print and
/// Save PDF are separate actions on the preview and unlock when every required
/// field is present; otherwise the page is preview only.
///
/// [fields] is also what the preview renders, so the printed document, the
/// preview and the "missing" reason always come from the same field list.
Future<void> printOrPreviewTabangForm(
  BuildContext context, {
  required String title,
  required List<TabangPdfField> fields,
  required String fileName,
  required String previewTitle,
  ExportSource source = ExportSource.draft,
  String? subtitle,
  String? barcodeData,
}) async {
  final missing = missingRequiredTabangPdfFields(fields);
  final name = tabangExportFileName(
    fileName
        .replaceFirst(RegExp(r'^tabang-'), '')
        .replaceFirst(RegExp(r'\.pdf$'), ''),
    DateTime.now(),
  );
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => TabangPdfPreviewPage(
        title: previewTitle,
        source: source,
        fileName: name,
        canPrint: missing.isEmpty,
        previewOnlyReason: missing.isEmpty
            ? null
            : 'Missing required information: ${missing.join(', ')}.',
        buildBytes: (paper) => buildTabangFormPdfBytes(
          paper: paper,
          title: title,
          fields: fields,
          subtitle: subtitle,
          barcodeData: barcodeData,
        ),
      ),
    ),
  );
}
