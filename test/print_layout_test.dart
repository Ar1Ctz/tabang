import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:tabang/core/donor_register_export.dart';
import 'package:tabang/core/pdf_export.dart';
import 'package:tabang/core/print_layout.dart';
import 'package:tabang/core/repository.dart';
import 'package:tabang/theme.dart';
import 'package:tabang/widgets/print_report.dart';
import 'package:tabang/widgets/tabang_pdf_preview_page.dart';

int checkSheets(Uint8List bytes, PdfPageFormat paper) {
  final boxes = RegExp(r'/MediaBox\s*\[0 0 ([\d.]+) ([\d.]+)\]')
      .allMatches(latin1.decode(bytes));
  expect(boxes, isNotEmpty);
  for (final box in boxes) {
    expect(double.parse(box[1]!), closeTo(paper.width, .01));
    expect(double.parse(box[2]!), closeTo(paper.height, .01));
  }
  return boxes.length;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final repo = TabangRepository.instance;
  setUp(repo.resetForTesting);

  test('all sheets follow selected paper in both orientations', () async {
    final rows = List.filled(36, repo.donationRegister.first);
    for (final size in PrintPaper.values) {
      for (final landscape in [true, false]) {
        final paper = size.format(landscape);
        expect(paper.width > paper.height, landscape);
        final bytes = await buildDonorRegisterPdfBytes(
          rows,
          paper: paper,
          columns: RegisterColumn.values,
        );
        expect(checkSheets(bytes, paper), greaterThan(1));
      }
    }
    checkSheets(
      await buildDonorRegisterPdfBytes(rows.take(1).toList()),
      PdfPageFormat.a4.landscape,
    );
  });

  test(
    'forms, reports and image attachments fit, uploaded PDFs stay intact',
    () async {
      final paper = PrintPaper.tabloid.format(true);
      expect(paper.width, 17 * PdfPageFormat.inch);
      expect(paper.height, 11 * PdfPageFormat.inch);
      final form = await buildTabangFormPdfBytes(
        title: 'Sample',
        fields: List.filled(80, const TabangPdfField('Label', 'Value')),
        paper: paper,
      );
      expect(checkSheets(form, paper), greaterThan(1));
      for (final report in StudyReport.values) {
        checkSheets(await buildReport(report, paper, repo), paper);
      }
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
      );
      checkSheets(
        await buildRequestDocumentPdfBytes(
          bytes: png,
          fileName: 'sample.png',
          paper: paper,
        ),
        paper,
      );
      expect(
        await buildRequestDocumentPdfBytes(
          bytes: form,
          fileName: 'sample.PDF',
          paper: PdfPageFormat.a5,
        ),
        form,
      );
    },
  );

  test('printer reuses preview unless printable dimensions change', () async {
    final calls = <PdfPageFormat>[];
    Future<Uint8List> build(PdfPageFormat f) async {
      calls.add(f);
      return Uint8List.fromList([calls.length]);
    }

    final a4 = PrintPaper.a4.format(false);
    final layout = PrintLayout(a4, build);
    expect(await layout.forPrinter(a4), same(await layout.bytes));
    final margined = a4.copyWith(marginLeft: 60);
    await layout.forPrinter(margined);
    await layout.forPrinter(PdfPageFormat.legal.landscape);
    expect(calls, [a4, margined, PdfPageFormat.legal.landscape]);
    final fixed = PrintLayout(a4, build, original: true);
    expect(
      await fixed.forPrinter(PdfPageFormat.letter),
      same(await fixed.bytes),
    );
    expect(calls.length, 4);
  });

  testWidgets(
    'paper menu retains orientation and rebuilds once per selection',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      addTearDown(tester.view.reset);
      final calls = <PdfPageFormat>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: TabangPdfPreviewPage(
            title: 'Sample',
            initialLandscape: true,
            buildBytes: (paper) async {
              calls.add(paper);
              return Uint8List(0);
            },
          ),
        ),
      );
      await tester.pump();
      Future<void> choose(String menu, String choice) async {
        await tester.tap(find.byKey(ValueKey(menu)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        await tester.tap(find.text(choice).last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
      }

      await choose('pdfPaper', 'Tabloid');
      await choose('pdfOrientation', 'Portrait');
      await choose('pdfOrientation', 'Portrait');
      expect(calls, [
        PrintPaper.a4.format(true),
        PrintPaper.tabloid.format(true),
        PrintPaper.tabloid.format(false),
      ]);
      expect(tester.takeException(), isNull);
    },
  );
}
