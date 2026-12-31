import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import 'models.dart' show PrintPaper;
export 'models.dart' show PrintPaper;

typedef PdfBuilder = Future<Uint8List> Function(PdfPageFormat paper);

extension PrintPaperDimensions on PrintPaper {
  PdfPageFormat get _size => switch (this) {
    PrintPaper.a4 => PdfPageFormat.a4,
    PrintPaper.letter => PdfPageFormat.letter,
    PrintPaper.long => const PdfPageFormat(612, 936),
    PrintPaper.legal => PdfPageFormat.legal,
    PrintPaper.tabloid => const PdfPageFormat(792, 1224),
    PrintPaper.a3 => PdfPageFormat.a3,
    PrintPaper.a5 => PdfPageFormat.a5,
  };

  // Preset margins are suggestions, not printer hardware constraints. Let
  // each document apply its own minimum margins to the actual sheet.
  PdfPageFormat format(bool landscape) => landscape
      ? PdfPageFormat(_size.height, _size.width)
      : PdfPageFormat(_size.width, _size.height);
}

/// Web asks once, before opening the dialog. Native print services may call
/// again with new dimensions or printable margins. Never reflow an original.
class PrintLayout {
  PrintLayout(this.format, this.build, {this.original = false})
    : bytes = Future.sync(() => build(format));

  final PdfPageFormat format;
  final PdfBuilder build;
  final bool original;
  final Future<Uint8List> bytes;

  Future<Uint8List> forPrinter(PdfPageFormat paper) =>
      original || paper == format ? bytes : build(paper);

  Future<bool> printPdf(String name) async {
    await bytes;
    return Printing.layoutPdf(
      name: name,
      format: format,
      dynamicLayout: !original,
      onLayout: forPrinter,
    );
  }
}
