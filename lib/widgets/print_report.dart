import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/models.dart';
import '../core/print_layout.dart';
import '../core/repository.dart';
import '../theme.dart';
import 'common.dart';
import 'tabang_pdf_preview_page.dart';

enum StudyReport {
  summary(
    'Stock summary',
    'Available units by blood type and component.',
    Icons.donut_large_outlined,
  ),
  inventory(
    'Inventory ledger',
    'Every unit on the ledger with expiry and status.',
    Icons.inventory_2_outlined,
  ),
  requests(
    'Request queue',
    'Staff request queue with priority and visit date.',
    Icons.assignment_outlined,
  );

  const StudyReport(this.title, this.description, this.icon);
  final String title;
  final String description;
  final IconData icon;
}

String _date(DateTime value) => value.toIso8601String().split('T').first;

/// A purpose-built report excludes account details, patient aliases, free
/// text and all uploaded documents. Headers repeat when the table spans pages.
Future<Uint8List> buildReport(
  StudyReport report,
  PdfPageFormat paper,
  TabangRepository repo,
) => _reportBuilder(report, _captureReport(report, repo))(paper);

// Freeze permitted report rows when the preview opens: a polling refresh
// must not change the underlying records when the user changes paper.
ReportSnapshot _captureReport(StudyReport report, TabangRepository repo) {
  final now = DateTime.now();
  final units = repo.units;
  final rows = switch (report) {
    StudyReport.summary => [
      for (final t in BloodType.values)
        [
          t.label,
          for (final c in BloodComponent.values)
            units
                .where(
                  (u) =>
                      u.bloodType == t && u.component == c && u.isUsableAt(now),
                )
                .length
                .toString(),
          repo.unitsOfType(t).toString(),
        ],
    ],
    StudyReport.inventory => [
      for (final u in units)
        [
          u.barcode,
          u.bloodType.label,
          u.component.code,
          u.storageBay,
          _date(u.expiresOn),
          u.effectiveStatus(now).label,
        ],
    ],
    StudyReport.requests => [
      for (final r in repo.staffRequestQueue)
        [
          r.id,
          r.bloodType.label,
          r.component.code,
          r.unitsNeeded.toString(),
          r.urgency.label,
          r.status.label,
          r.scheduledFor == null ? '-' : _date(r.scheduledFor!),
        ],
    ],
  };
  return ReportSnapshot(now, rows);
}

PdfBuilder _reportBuilder(StudyReport report, ReportSnapshot snapshot) {
  final now = snapshot.generatedAt;
  final rows = snapshot.rows;
  final columns = switch (report) {
    StudyReport.summary => [
      'Blood type',
      for (final c in BloodComponent.values) c.code,
      'Total',
    ],
    StudyReport.inventory => [
      'Unit ID',
      'Type',
      'Component',
      'Bay',
      'Expires',
      'Status',
    ],
    StudyReport.requests => [
      'Request ID',
      'Type',
      'Component',
      'Units',
      'Priority',
      'Status',
      'Visit',
    ],
  };
  const crimson = PdfColor.fromInt(0xffb3261e);
  return (paper) async {
    final pdf = pw.Document();
    pdf.addPage(
      pw.MultiPage(
        pageFormat: paper.applyMargin(left: 32, top: 32, right: 32, bottom: 32),
        maxPages: 200,
        header: (context) => pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 18),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'TABANG    /    DIGOS CITY',
                style: const pw.TextStyle(
                  color: crimson,
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 12,
                ),
              ),
              pw.SizedBox(height: 8),
              pw.Text(
                report.title,
                style: const pw.TextStyle(
                  fontSize: 22,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                'Simulated data   |   ${now.toString().substring(0, 16)}   |   ${rows.length} ${rows.length == 1 ? 'row' : 'rows'}',
              ),
            ],
          ),
        ),
        footer: (context) => pw.Padding(
          padding: const pw.EdgeInsets.only(top: 10),
          child: pw.Text(
            'Research use only     /     Page ${context.pageNumber} of ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 9),
          ),
        ),
        build: (context) => [
          if (rows.isEmpty)
            pw.Text('No records in this queue.')
          else
            pw.TableHelper.fromTextArray(
              headers: columns,
              data: rows,
              border: null,
              headerDecoration: const pw.BoxDecoration(color: crimson),
              oddRowDecoration: const pw.BoxDecoration(
                color: PdfColors.grey100,
              ),
              cellStyle: const pw.TextStyle(fontSize: 9),
              headerStyle: const pw.TextStyle(
                color: PdfColors.white,
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
              ),
              cellPadding: const pw.EdgeInsets.symmetric(
                horizontal: 5,
                vertical: 7,
              ),
            ),
        ],
      ),
    );
    return pdf.save();
  };
}

Future<void> showPrintReport(BuildContext context) async {
  final repo = TabangRepository.instance;
  if (repo.currentUser?.role.isAdminSide != true) return;
  final choice = await showDialog<StudyReport>(
    context: context,
    builder: (_) => const _PrintReportDialog(),
  );
  if (choice == null ||
      !context.mounted ||
      repo.currentUser?.role.isAdminSide != true) {
    return;
  }
  await _openReport(context, choice);
}

StudyReport? reportForExport(ExportSource source) => switch (source) {
  ExportSource.stock => StudyReport.summary,
  ExportSource.inventory => StudyReport.inventory,
  ExportSource.queue => StudyReport.requests,
  _ => null,
};

Future<void> previewHistoryReport(
  BuildContext context,
  RegisterExportRecord record,
) async {
  final report = reportForExport(record.source);
  if (report != null) await _openReport(context, report, record: record);
}

Future<void> _openReport(
  BuildContext context,
  StudyReport choice, {
  RegisterExportRecord? record,
}) async {
  final repo = TabangRepository.instance;
  if (repo.currentUser?.role.isAdminSide != true) return;
  final saved = record?.reportSnapshot;
  final snapshot = saved ?? _captureReport(choice, repo);
  final source = switch (choice) {
    StudyReport.summary => ExportSource.stock,
    StudyReport.inventory => ExportSource.inventory,
    StudyReport.requests => ExportSource.queue,
  };
  final name = saved == null
      ? tabangExportFileName(source.label, snapshot.generatedAt)
      : record!.fileName;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => TabangPdfPreviewPage(
        title: record != null && saved == null
            ? '${choice.title} · Current data'
            : choice.title,
        source: source,
        reportSnapshot: snapshot,
        fileName: name,
        initialPaper: record?.paper ?? PrintPaper.a4,
        initialLandscape: record?.landscape ?? false,
        buildBytes: _reportBuilder(choice, snapshot),
      ),
    ),
  );
}

/// Print report chooser.
///
/// Replaces the crowded list of plain text options and its misplaced Cancel
/// button: each report is a selectable card with an icon and a one-line
/// description, and the footer holds two clearly separated actions — `Exit`
/// on the left to leave without printing, and the primary `Print` on the
/// right for the highlighted report.
class _PrintReportDialog extends StatefulWidget {
  const _PrintReportDialog();

  @override
  State<_PrintReportDialog> createState() => _PrintReportDialogState();
}

class _PrintReportDialogState extends State<_PrintReportDialog> {
  StudyReport _selected = StudyReport.summary;

  @override
  Widget build(BuildContext context) {
    final crimson = context.isDark
        ? TabangColors.brandOnDark
        : TabangColors.crimson;
    return Dialog(
      backgroundColor: context.surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TabangRadius.lg),
        side: BorderSide(color: context.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 8, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: context.dangerBg,
                      borderRadius: BorderRadius.circular(TabangRadius.sm),
                    ),
                    child: Icon(Icons.print_outlined, size: 22, color: crimson),
                  ),
                  const SizedBox(width: TabangSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Print report',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.2,
                            color: context.textColor,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Pick one report, then print or save it as a PDF.',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            color: context.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('printReportClose'),
                    tooltip: 'Exit',
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close_rounded, color: context.textMuted),
                  ),
                ],
              ),
            ),
            // Options scroll on short screens while the header and the
            // Exit / Print footer stay pinned, so the actions are never cut
            // off or crowded by the list.
            Flexible(
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionLabel('Report type'),
                      const SizedBox(height: TabangSpace.xs),
                      for (final report in StudyReport.values)
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: TabangSpace.sm,
                          ),
                          child: _ReportOption(
                            report: report,
                            selected: report == _selected,
                            onTap: () => setState(() => _selected = report),
                          ),
                        ),
                      const SizedBox(height: 2),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.info_outline,
                            size: 15,
                            color: context.textMuted,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Simulated data only. Choose paper and orientation in the preview.',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.4,
                                color: context.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Divider(height: 1, color: context.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
              child: Row(
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('printReportExit'),
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.logout_rounded, size: 17),
                    label: const Text('Exit'),
                  ),
                  const Spacer(),
                  FilledButton.icon(
                    key: const ValueKey('printReportConfirm'),
                    onPressed: () => Navigator.pop(context, _selected),
                    icon: const Icon(Icons.print_outlined, size: 18),
                    label: const Text('Print'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReportOption extends StatelessWidget {
  const _ReportOption({
    required this.report,
    required this.selected,
    required this.onTap,
  });

  final StudyReport report;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final crimson = context.isDark
        ? TabangColors.brandOnDark
        : TabangColors.crimson;
    final radius = BorderRadius.circular(TabangRadius.md);
    return Material(
      color: selected
          ? Color.alphaBlend(
              crimson.withValues(alpha: context.isDark ? 0.18 : 0.08),
              context.surface,
            )
          : context.surfaceAlt,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(
          color: selected ? crimson : context.border,
          width: selected ? 1.6 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('printReportOption-${report.name}'),
        onTap: onTap,
        borderRadius: radius,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: TabangSpace.md,
            vertical: 12,
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: selected ? context.dangerBg : context.surface,
                  borderRadius: BorderRadius.circular(TabangRadius.sm),
                ),
                child: Icon(report.icon, size: 19, color: crimson),
              ),
              const SizedBox(width: TabangSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      report.title,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      report.description,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        color: context.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: TabangSpace.sm),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 22,
                color: selected ? crimson : context.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
