import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/pdf_export.dart';
import '../core/repository.dart';
import '../theme.dart';
import 'common.dart';
import 'print_actions.dart';
import 'tabang_dropdown.dart';

/// Shared recipient request dialog.
///
/// Submission is a formal request, not an instant reservation: the requester
/// uploads the documents the chapter reviews, books one of the published
/// blood-bank slots, and decides whether the request may also be posted to the
/// donor network. Chapter staff then verify or reject it before any donor is
/// asked to respond. Keeping the dialog in one place means the Blood Bank and
/// Requests surfaces cannot drift apart, and there is no separate appointment
/// flow — the booked slot is part of this request.

/// Plain-language meaning of each urgency level, shown under the selector.
String _urgencyBlurb(RequestUrgency urgency) {
  switch (urgency) {
    case RequestUrgency.critical:
      return 'Critical — the patient needs units now. The chapter releases '
          'stock or confirms a donor as soon as possible, usually within '
          'minutes to a few hours.';
    case RequestUrgency.urgent:
      return 'Urgent — needed within 24–48 hours. The chapter schedules the '
          'next available slot or drive for this patient.';
    case RequestUrgency.routine:
      return 'Routine — planned use, usually three or more days away, such as '
          'a scheduled surgery.';
  }
}

Future<void> showBloodRequestDialog(
  BuildContext context,
  AppUser user, {
  BloodRequest? editing,
  BloodComponent? initialComponent,
  BloodType? initialBloodType,
  // Only chapter staff may write the staff-visible patient name. A community
  // requester edits the token and the request details; a blank field there
  // must never clear a name staff already hold.
  bool? showPatientNameField,
}) async {
  final repo = TabangRepository.instance;
  final formKey = GlobalKey<FormState>();
  final canWritePatientName = showPatientNameField ?? user.role.isAdminSide;
  final patientController = TextEditingController(text: editing?.patientAlias);
  final patientNameController = TextEditingController(
    text: canWritePatientName ? editing?.patientName : null,
  );
  final unitsController = TextEditingController(
    text: editing?.unitsNeeded.toString() ?? '1',
  );
  final noteController = TextEditingController(text: editing?.note);

  var bloodType =
      editing?.bloodType ??
      initialBloodType ??
      user.bloodType ??
      BloodType.oPos;
  var component =
      editing?.component ?? initialComponent ?? BloodComponent.packedRbc;
  var urgency = editing?.urgency ?? RequestUrgency.urgent;
  var barangay =
      DigosBarangays.canonical(editing?.barangay ?? user.barangay) ??
      DigosBarangays.all.first;
  var hospital = DigosFacilities.names.contains(editing?.hospital)
      ? editing!.hospital
      : DigosFacilities.names.first;

  // Actual files attached by the requester, keyed by document kind. Nothing
  // is pre-ticked: a checkbox is not evidence, so every required document
  // starts empty and submission waits for the real upload.
  final documents = <String, RequestDocument>{
    if (editing != null)
      for (final d in editing.documents) d.kind: d,
  };
  var postToDonors = editing?.postToDonorNetwork ?? true;

  final slots = repo.bloodBankSlots(days: 14);
  DateTime? scheduledFor = slots.contains(editing?.scheduledFor)
      ? editing!.scheduledFor
      : slots.isEmpty
      ? null
      : slots.first;

  await showDialog<void>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) {
        final unitsNeeded = int.tryParse(unitsController.text.trim()) ?? 1;
        final availableUnits = repo
            .compatibleUnitsFor(recipientType: bloodType, component: component)
            .length;
        final hasStock = availableUnits > 0;

        final slotDays = <DateTime>[];
        for (final slot in slots) {
          final day = DateTime(slot.year, slot.month, slot.day);
          if (!slotDays.any(
            (existing) =>
                existing.year == day.year &&
                existing.month == day.month &&
                existing.day == day.day,
          )) {
            slotDays.add(day);
          }
        }
        final selectedDay = scheduledFor == null
            ? null
            : DateTime(
                scheduledFor!.year,
                scheduledFor!.month,
                scheduledFor!.day,
              );
        final hours = slots
            .where(
              (slot) =>
                  selectedDay != null &&
                  slot.year == selectedDay.year &&
                  slot.month == selectedDay.month &&
                  slot.day == selectedDay.day,
            )
            .map((slot) => slot.hour)
            .toList(growable: false);

        final hasRequiredDocuments = RequestDocuments.required.every(
          (kind) => documents[kind]?.hasFile ?? false,
        );
        final needsDonorNetwork = !hasStock;
        final canSubmit =
            hasRequiredDocuments &&
            scheduledFor != null &&
            (!needsDonorNetwork || postToDonors);

        /// Opens the platform file picker and stores the chosen file for
        /// [kind]. Kept inside the builder so it can call [setDialogState].
        Future<void> pickDocument(String kind) async {
          try {
            final file = await FilePicker.pickFile(
              type: FileType.custom,
              allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
            );
            if (file == null) return;
            final length = await file.length() ?? 0;
            if (length > 8 * 1024 * 1024) {
              if (!dialogContext.mounted) return;
              ScaffoldMessenger.of(dialogContext).showSnackBar(
                const TabangSnackBar(
                  content: Text('Attachments must be 8 MB or smaller.'),
                ),
              );
              return;
            }
            final bytes = await file.readAsBytes();
            if (!dialogContext.mounted) return;
            setDialogState(() {
              documents[kind] = RequestDocument(
                kind: kind,
                fileName: file.name,
                bytes: bytes,
                sizeBytes: bytes.length,
              );
            });
          } catch (_) {
            if (!dialogContext.mounted) return;
            ScaffoldMessenger.of(dialogContext).showSnackBar(
              const TabangSnackBar(
                content: Text(
                  'The file picker could not be opened on this device.',
                ),
              ),
            );
          }
        }

        void submit() {
          if (!formKey.currentState!.validate()) return;
          if (!canSubmit) return;
          final rawPatientName = patientNameController.text.trim();
          final created = repo.addRequest(
            editId: editing?.id,
            requesterId: user.id,
            patientAlias: patientController.text.trim(),
            patientName: canWritePatientName
                ? (rawPatientName.isEmpty ? null : rawPatientName)
                : null,
            bloodType: bloodType,
            component: component,
            unitsNeeded: int.parse(unitsController.text.trim()),
            hospital: hospital,
            barangay: barangay,
            urgency: urgency,
            source: hasStock
                ? RequestSource.bloodBank
                : RequestSource.donorNetwork,
            note: noteController.text.trim().isEmpty
                ? null
                : noteController.text.trim(),
            documents: documents.values.toList(growable: false),
            scheduledFor: scheduledFor,
            postToDonorNetwork: postToDonors,
          );
          if (created == null) {
            ScaffoldMessenger.of(context).showSnackBar(
              const TabangSnackBar(
                content: Text(
                  'That submission is incomplete. Check the documents and the '
                  'blood-bank slot.',
                ),
              ),
            );
            return;
          }
          Navigator.pop(dialogContext);
          ScaffoldMessenger.of(context).showSnackBar(
            TabangSnackBar(
              content: Text(
                'Request ${created.id} ${editing == null ? 'submitted' : 'updated'}. Chapter staff will verify '
                'the documents before it is posted.',
              ),
            ),
          );
        }

        // Requester copy of the form, mirroring the backend's draft PDF: it
        // is a working draft, clearly marked as not a confirmation of release,
        // and stays preview-only until the required details and attachments
        // are present.
        List<TabangPdfField> draftPdfFields() {
          final attachmentSummary = documents.values
              .map((entry) => '${entry.kind}: ${entry.fileName}')
              .join('\n');
          return [
            TabangPdfField('Requester', user.fullName),
            TabangPdfField('Contact number', user.phone),
            TabangPdfField('Patient reference', patientController.text),
            TabangPdfField('Participating facility', hospital),
            TabangPdfField('Barangay', barangay),
            TabangPdfField('Blood type', bloodType.label),
            TabangPdfField('Component', component.label),
            TabangPdfField('Units requested', unitsNeeded.toString()),
            TabangPdfField('Urgency', urgency.label),
            TabangPdfField(
              'Booked slot',
              scheduledFor == null ? '' : formatDateTime(scheduledFor!),
            ),
            TabangPdfField(
              'Post to donor network',
              postToDonors ? 'Yes' : 'No',
            ),
            TabangPdfField(
              'Compatible units seen at print time',
              availableUnits.toString(),
            ),
            TabangPdfField(
              'Clinical note',
              noteController.text.trim(),
              requiredForExport: false,
            ),
            TabangPdfField('Attached documents', attachmentSummary),
            for (final requiredDocument in RequestDocuments.required)
              TabangPdfField(
                requiredDocument,
                documents[requiredDocument]?.hasPreview == true
                    ? 'Attached: ${documents[requiredDocument]!.fileName}'
                    : '',
              ),
          ];
        }

        final missingDraftFields = missingRequiredTabangPdfFields(
          draftPdfFields(),
        );
        final canExportDraftPdf = missingDraftFields.isEmpty;

        // AlertDialog caps its width at the screen minus insets, so a fixed
        // 480 px box clipped long labels on phones. Size to whatever is left
        // after the dialog insets and inner padding instead.
        final screenWidth = MediaQuery.sizeOf(dialogContext).width;
        final contentWidth = (screenWidth - 32 - 40).clamp(240.0, 480.0);
        final accent = dialogContext.isDark
            ? const Color(0xFFFFB4A8)
            : TabangColors.crimson;
        final stockTone = hasStock
            ? TabangColors.success
            : TabangColors.warning;

        return AlertDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 24,
          ),
          titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
          contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          actionsPadding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          title: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: accent.withValues(
                    alpha: dialogContext.isDark ? 0.2 : 0.1,
                  ),
                  borderRadius: BorderRadius.circular(TabangRadius.sm),
                ),
                child: Icon(
                  editing == null
                      ? Icons.bloodtype_outlined
                      : Icons.edit_note_rounded,
                  size: 23,
                  color: accent,
                ),
              ),
              const SizedBox(width: TabangSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text(
                        editing == null
                            ? 'Post a blood request'
                            : 'Update request',
                        style: TextStyle(
                          fontSize: 19,
                          height: 1.25,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                          color: dialogContext.textColor,
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Chapter staff verify the documents before it is posted.',
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.4,
                        fontWeight: FontWeight.w500,
                        color: dialogContext.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: contentWidth,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _RequestFormSection(
                      icon: Icons.description_outlined,
                      title: 'Request details',
                      subtitle:
                          'Who the request is for and what the blood bank '
                          'should prepare.',
                    ),
                    const SizedBox(height: TabangSpace.md),
                    // Staff work from the patient's name; the tokenized
                    // reference is kept beside it as the extra look-up key
                    // for the public donor board, which never shows the name.
                    if (canWritePatientName) ...[
                      TextFormField(
                        controller: patientNameController,
                        textCapitalization: TextCapitalization.words,
                        maxLength: BloodRequest.maxPatientNameLength,
                        decoration: const InputDecoration(
                          labelText: 'Patient name',
                          helperText:
                              'Shown to chapter staff only. The public board '
                              'shows the reference, never this name.',
                          counterText: '',
                        ),
                      ),
                      const SizedBox(height: TabangSpace.md),
                    ],
                    TextFormField(
                      controller: patientController,
                      decoration: const InputDecoration(
                        labelText: 'Patient reference',
                        helperText:
                            'Extra look-up reference staff quote with the name',
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Enter a patient reference'
                          : null,
                    ),
                    const SizedBox(height: TabangSpace.md),
                    TabangDropdown<String>(
                      initialValue: hospital,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Participating facility',
                      ),
                      items: DigosFacilities.names
                          .map(
                            (h) => DropdownMenuItem(
                              value: h,
                              child: Text(h, overflow: TextOverflow.ellipsis),
                            ),
                          )
                          .toList(),
                      onChanged: (v) =>
                          setDialogState(() => hospital = v ?? hospital),
                    ),
                    const SizedBox(height: TabangSpace.md),
                    Row(
                      children: [
                        Expanded(
                          child: TabangDropdown<BloodType>(
                            initialValue: bloodType,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Blood type',
                            ),
                            items: BloodType.values
                                .map(
                                  (t) => DropdownMenuItem(
                                    value: t,
                                    child: Text(t.label),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) => setDialogState(
                              () => bloodType = v ?? bloodType,
                            ),
                          ),
                        ),
                        const SizedBox(width: TabangSpace.md),
                        Expanded(
                          child: TextFormField(
                            controller: unitsController,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Units',
                            ),
                            onChanged: (_) => setDialogState(() {}),
                            validator: (v) {
                              final n = int.tryParse(v ?? '');
                              if (n == null || n < 1) return 'Min 1';
                              if (n > 20) return 'Max 20';
                              return null;
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: TabangSpace.md),
                    // Component and urgency each take the full row: half a
                    // phone dialog was too narrow for labels like
                    // "Packed red blood cells".
                    TabangDropdown<BloodComponent>(
                      initialValue: component,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Component'),
                      items: BloodComponent.values
                          .map(
                            (c) => DropdownMenuItem(
                              value: c,
                              child: Text(
                                c.label,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) =>
                          setDialogState(() => component = v ?? component),
                    ),
                    const SizedBox(height: TabangSpace.md),
                    TabangDropdown<RequestUrgency>(
                      initialValue: urgency,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Urgency'),
                      items: RequestUrgency.values
                          .map(
                            (u) => DropdownMenuItem(
                              value: u,
                              child: Text(u.label),
                            ),
                          )
                          .toList(),
                      onChanged: (v) =>
                          setDialogState(() => urgency = v ?? urgency),
                    ),
                    const SizedBox(height: TabangSpace.sm),
                    Text(
                      _urgencyBlurb(urgency),
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.45,
                        fontWeight: FontWeight.w500,
                        color: dialogContext.textMuted,
                      ),
                    ),
                    const SizedBox(height: TabangSpace.md),
                    TabangDropdown<String>(
                      initialValue: barangay,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Barangay'),
                      items: DigosBarangays.all
                          .map(
                            (b) => DropdownMenuItem(value: b, child: Text(b)),
                          )
                          .toList(),
                      onChanged: (v) =>
                          setDialogState(() => barangay = v ?? barangay),
                    ),
                    const SizedBox(height: TabangSpace.xl),
                    const _RequestFormSection(
                      icon: Icons.attach_file_rounded,
                      title: 'Required documents',
                      subtitle:
                          'Attach the actual files — PDF or photo, up to 8 MB '
                          'each. Chapter staff check these before the request '
                          'reaches the blood bank or the donor network.',
                    ),
                    const SizedBox(height: TabangSpace.md),
                    for (final document in RequestDocuments.all)
                      _DocumentUploadTile(
                        kind: document,
                        required: document != RequestDocuments.typingResult,
                        document: documents[document],
                        onPick: () => pickDocument(document),
                        onRemove: () =>
                            setDialogState(() => documents.remove(document)),
                      ),
                    if (!hasRequiredDocuments)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Padding(
                              padding: EdgeInsets.only(top: 1),
                              child: Icon(
                                Icons.error_outline_rounded,
                                size: 16,
                                color: TabangColors.danger,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Attach all three required files before '
                                'submitting.',
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.4,
                                  fontWeight: FontWeight.w600,
                                  color: dialogContext.isDark
                                      ? const Color(0xFFFFB4AB)
                                      : TabangColors.danger,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: TabangSpace.xl),
                    const _RequestFormSection(
                      icon: Icons.event_available_outlined,
                      title: 'Blood-bank schedule',
                      subtitle:
                          'Slots follow the chapter schedule: Mon–Fri '
                          '8–11 AM and 1–3 PM, Sat 8–11 AM. Staff can adjust '
                          'the slot when they verify the request.',
                    ),
                    const SizedBox(height: TabangSpace.md),
                    if (slotDays.isEmpty)
                      const Text(
                        'No published slots are open right now.',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: TabangColors.danger,
                        ),
                      )
                    else
                      // Plain dropdowns, not form fields: both values derive
                      // from `scheduledFor`, so picking a new day must
                      // immediately rebuild the Time list for that day (a
                      // FormField keeps its old value and could offer an hour
                      // that day does not publish).
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Day',
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<DateTime>(
                                  value: selectedDay,
                                  isExpanded: true,
                                  isDense: true,
                                  items: slotDays
                                      .map(
                                        (day) => DropdownMenuItem(
                                          value: day,
                                          child: Text(
                                            _formatSlotDay(day),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: (day) => setDialogState(() {
                                    if (day == null) return;
                                    final firstHour = slots.firstWhere(
                                      (slot) =>
                                          slot.year == day.year &&
                                          slot.month == day.month &&
                                          slot.day == day.day,
                                    );
                                    scheduledFor = firstHour;
                                  }),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: TabangSpace.md),
                          Expanded(
                            flex: 2,
                            child: InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Time',
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<int>(
                                  value:
                                      scheduledFor != null &&
                                          hours.contains(scheduledFor!.hour)
                                      ? scheduledFor!.hour
                                      : null,
                                  isExpanded: true,
                                  isDense: true,
                                  items: hours
                                      .map(
                                        (hour) => DropdownMenuItem(
                                          value: hour,
                                          child: Text(_formatSlotHour(hour)),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: (hour) => setDialogState(() {
                                    if (hour == null || selectedDay == null) {
                                      return;
                                    }
                                    scheduledFor = DateTime(
                                      selectedDay.year,
                                      selectedDay.month,
                                      selectedDay.day,
                                      hour,
                                    );
                                  }),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: TabangSpace.lg),
                    Container(
                      padding: const EdgeInsets.all(TabangSpace.md),
                      decoration: BoxDecoration(
                        color: stockTone.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(TabangRadius.sm),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            hasStock
                                ? Icons.inventory_2_outlined
                                : Icons.people_outline,
                            size: 19,
                            color: stockTone,
                          ),
                          const SizedBox(width: TabangSpace.sm),
                          Expanded(
                            child: Text(
                              hasStock
                                  ? '$availableUnits compatible '
                                        '${component.label.toLowerCase()} unit'
                                        '${availableUnits == 1 ? '' : 's'} '
                                        'in stock. The blood bank can process '
                                        'this request after verification.'
                                  : 'No compatible '
                                        '${component.label.toLowerCase()} stock '
                                        'right now. The request must be posted '
                                        'to the donor network.',
                              style: TextStyle(
                                fontSize: 13.5,
                                height: 1.45,
                                fontWeight: FontWeight.w500,
                                color: dialogContext.textColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (hasStock && availableUnits < unitsNeeded) ...[
                      const SizedBox(height: TabangSpace.sm),
                      Text(
                        'Only $availableUnits of $unitsNeeded requested units '
                        'are in stock. Donors can help cover the rest.',
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: dialogContext.textMuted,
                        ),
                      ),
                    ],
                    const SizedBox(height: TabangSpace.sm),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: postToDonors,
                      onChanged: (value) =>
                          setDialogState(() => postToDonors = value ?? false),
                      title: const Text(
                        'Post to the donor network too',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        'If the blood bank cannot cover it, eligible donors '
                        'can offer to donate. Turn this off for a blood-bank '
                        'request only.',
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: dialogContext.textMuted,
                        ),
                      ),
                    ),
                    const SizedBox(height: TabangSpace.md),
                    TextFormField(
                      controller: noteController,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Clinical note (optional)',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            SizedBox(
              width: double.infinity,
              child: TabangDialogActions(
                leading: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('Cancel'),
                  ),
                ],
                trailing: [
                  Tooltip(
                    message: canExportDraftPdf
                        ? 'All required request details and attachments are present.'
                        : 'Missing information: ${missingDraftFields.join(', ')}. Preview only.',
                    child: TextButton.icon(
                      onPressed: () => printOrPreviewTabangForm(
                        dialogContext,
                        title: 'Blood request form',
                        subtitle: 'Requester copy · Draft only · Not a confirmation of release',
                        fields: draftPdfFields(),
                        fileName: 'tabang-blood-request-draft.pdf',
                        previewTitle: 'Blood request preview',
                      ),
                      icon: Icon(
                        canExportDraftPdf
                            ? Icons.picture_as_pdf_outlined
                            : Icons.visibility_outlined,
                        size: 18,
                      ),
                      label: Text(canExportDraftPdf ? 'Print' : 'Preview only'),
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: canSubmit ? submit : null,
                    icon: const Icon(Icons.fact_check_outlined, size: 18),
                    label: Text(
                      editing == null
                          ? 'Submit for verification'
                          : 'Save changes',
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
  patientController.dispose();
  patientNameController.dispose();
  unitsController.dispose();
  noteController.dispose();
}

/// One attachment row in the request dialog.
///
/// Shows the file actually chosen, not a checkbox: the requester can attach,
/// replace or remove each document before submitting.
class _DocumentUploadTile extends StatelessWidget {
  const _DocumentUploadTile({
    required this.kind,
    required this.required,
    required this.document,
    required this.onPick,
    required this.onRemove,
  });

  final String kind;
  final bool required;
  final RequestDocument? document;
  final VoidCallback onPick;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final document = this.document;
    final attached = document?.hasFile ?? false;
    final isImage = attached && _isImageName(document!.fileName);

    final dark = context.isDark;
    final success = dark ? const Color(0xFF6FCF97) : TabangColors.success;
    return Container(
      margin: const EdgeInsets.only(bottom: TabangSpace.sm),
      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
      decoration: BoxDecoration(
        color: attached
            ? success.withValues(alpha: dark ? 0.14 : 0.08)
            : context.surfaceAlt.withValues(alpha: dark ? 0.7 : 0.6),
        border: Border.all(
          color: attached ? success.withValues(alpha: 0.55) : context.border,
        ),
        borderRadius: BorderRadius.circular(TabangRadius.sm),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: attached
                  ? success.withValues(alpha: 0.16)
                  : context.surface,
              borderRadius: BorderRadius.circular(TabangRadius.xs),
            ),
            clipBehavior: Clip.antiAlias,
            child: isImage
                ? Image.memory(
                    document.bytes!,
                    width: 36,
                    height: 36,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Icon(
                      Icons.broken_image_outlined,
                      size: 19,
                      color: context.textMuted,
                    ),
                  )
                : Icon(
                    attached
                        ? Icons.description_outlined
                        : Icons.upload_file_outlined,
                    size: 19,
                    color: attached ? success : context.textMuted,
                  ),
          ),
          const SizedBox(width: TabangSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  kind,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  attached
                      ? '${document!.fileName}'
                            '${document.sizeLabel.isEmpty ? '' : ' · ${document.sizeLabel}'}'
                      : required
                      ? 'Required — attach a PDF or photo'
                      : 'Optional — only when the hospital asks for it',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.3,
                    fontWeight: FontWeight.w500,
                    color: attached ? success : context.textMuted,
                  ),
                ),
              ],
            ),
          ),
          if (attached)
            IconButton(
              tooltip: 'Remove attachment',
              visualDensity: VisualDensity.compact,
              onPressed: onRemove,
              icon: const Icon(Icons.close, size: 18),
            ),
          const SizedBox(width: 2),
          TextButton(
            onPressed: onPick,
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 38),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              visualDensity: VisualDensity.compact,
            ),
            child: Text(
              attached ? 'Replace' : 'Attach',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}

/// Small heading that opens a group inside the blood request form.
class _RequestFormSection extends StatelessWidget {
  const _RequestFormSection({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final accent = context.isDark
        ? const Color(0xFFFFB4A8)
        : TabangColors.crimson;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: context.isDark ? 0.2 : 0.1),
            borderRadius: BorderRadius.circular(TabangRadius.xs),
          ),
          child: Icon(icon, size: 18, color: accent),
        ),
        const SizedBox(width: TabangSpace.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 15.5,
                  height: 1.3,
                  fontWeight: FontWeight.w800,
                  color: context.textColor,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.45,
                  fontWeight: FontWeight.w500,
                  color: context.textMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

bool _isImageName(String fileName) {
  final lower = fileName.toLowerCase();
  return lower.endsWith('.jpg') ||
      lower.endsWith('.jpeg') ||
      lower.endsWith('.png');
}

String _formatSlotDay(DateTime day) {
  const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${weekdays[day.weekday - 1]}, ${months[day.month - 1]} ${day.day}';
}

String _formatSlotHour(int hour) {
  final period = hour >= 12 ? 'PM' : 'AM';
  final display = hour > 12 ? hour - 12 : hour;
  return '$display:00 $period';
}
